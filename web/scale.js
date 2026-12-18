// 縮尺機外型產生器：讀 designs.js 的實機尺寸，生出機身、翼面、可動舵面、噴嘴／螺旋槳、可收放起落架
import * as THREE from 'three';
import { loft, smooth, rod, textTex, decal, bladeGeo } from './trainer.js';
import { foil, lerpSt, cut } from './c119.js';

// 蒙皮：依「機身座標（實機公尺）」上迷彩、機腹色、雷達罩與面板線
function skin(c, o = {}) {
  const m = new THREE.MeshStandardMaterial({ color: 0xffffff, roughness: c.metal ? 0.34 : 0.5, metalness: c.metal || 0.12, envMapIntensity: c.metal ? 1.7 : 1.1 });
  const col = h => ({ value: new THREE.Color(h) });
  m.onBeforeCompile = s => {
    Object.assign(s.uniforms, { uT: col(c.top), uC: col(c.camo), uB: col(c.belly), uN: col(c.nose), uZ: { value: c.nz }, uK: { value: c.k ? 0.42 : 0.2 }, uA: { value: new THREE.Vector2(...(o.glare || [-99, -99])) }, uS: { value: o.soot ?? 99 }, uF: { value: new THREE.Vector2(o.band ?? 99, o.bandZ ?? 0) }, uX: col(c.acc ?? c.top), uW: { value: c.metal ? .5 : 1 } });
    s.vertexShader = s.vertexShader.replace('#include <common>', '#include <common>\nattribute vec3 aP; attribute vec3 aN; varying vec3 vP; varying vec3 vQ;').replace('#include <begin_vertex>', '#include <begin_vertex>\nvP = aP; vQ = aN;');
    s.fragmentShader = s.fragmentShader.replace('#include <common>', `#include <common>
varying vec3 vP; varying vec3 vQ; uniform vec3 uT, uC, uB, uN, uX; uniform float uZ, uK, uS, uW; uniform vec2 uA, uF;
float h21(vec2 p){ p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p){ vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f); return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y); }
float pl(float v){ float d = abs(fract(v) - .5), w = fwidth(v); return 1. - smoothstep(.0, 1.3 * w, .5 - d); }`)
      .replace('#include <roughnessmap_fragment>', '#include <roughnessmap_fragment>\nroughnessFactor = clamp(roughnessFactor + gR, .05, 1.);')
      .replace('#include <color_fragment>', `#include <color_fragment>
float gR = 0.;
{ vec2 g = vec2(vP.x + vP.y * .8, vP.z); float n = vn(g * uK + 3.7) * .7 + vn(g * uK * 2.3) * .3;
  vec3 c = mix(uT, uC, smoothstep(.49, .515, n)); vec3 q = normalize(vQ);
  c = mix(uB, c, smoothstep(-.42, -.26, q.y));
  c = mix(uN, c, smoothstep(uZ - .02, uZ + .02, vP.z));
  float dist = fwidth(vP.z) + fwidth(vP.x), fade = 1. - smoothstep(.05, .22, dist);
  float ln = max(pl(vP.z / 1.3), abs(q.y) > .6 ? pl(vP.x / 1.1 + .27) : pl(vP.y / .9 + .31));
  // 檢修口：部分站位多一圈短框
  float band = floor(vP.z / 1.3), sub = h21(vec2(band, 7.)) > .55 ? pl(vP.z / .43) * step(.5, vn(vec2(vP.x * .9 + band, vP.y * .9))) : 0.;
  ln = max(ln, sub * .8);
  // 鉚釘：沿面板線的小點，只在近看時出現
  float rv = (1. - smoothstep(.0, .05, abs(fract(vP.z / 1.3) - .5) - .47)) * step(.62, fract((vP.x + vP.y) / .11));
  float near = 1. - smoothstep(.015, .06, dist);
  c *= 1. - .30 * ln * fade - .12 * rv * near; c *= .96 + .08 * vn(g * 1.7);
  // 尾翼頂端色帶
  c = mix(c, uX, step(uF.x, vP.y) * step(uF.y, vP.z) * step(.5, abs(q.x) + abs(q.z)));
  // 防眩漆：座艙前方上方
  float ag = step(uA.x, vP.z) * step(vP.z, uA.y) * smoothstep(.25, .45, q.y) * (1. - smoothstep(.35, .5, abs(vP.x) / max(.5, uA.y - uA.x) * 2.5));
  c = mix(c, vec3(.10, .11, .12), ag * .85);
  // 髒污：順氣流方向拉長的雜訊，機腹較髒；噴嘴前方燻黑
  float gr = vn(vec2(vP.x * 2.2 + vP.y * 1.7, vP.z * .22)) * vn(vec2(vP.x * 5., vP.z * .6));
  c *= 1. - uW * (.10 * gr + .07 * (1. - smoothstep(-.6, -.1, q.y)) * vn(vec2(vP.x * 3., vP.z * .4)));
  float st = smoothstep(uS - 3.5, uS, vP.z) * (.55 + .45 * vn(vec2(vP.x * 4. + vP.y * 4., vP.z * .7)));
  c = mix(c, vec3(.12, .10, .08), st * .55);
  gR = .10 * gr + .18 * ag + .1 * st - .06 * rv * near;
  diffuseColor.rgb = c; }`);
  };
  return m;
}

// 機身放樣：剖面 [z, 寬, 高, 中心 y, 上半方正度, 下半方正度]，上下不同就能做出平底與側稜線
function loftX(S, M = 40, t0 = 0, t1 = Math.PI * 2, grow = 1, caps = true) {
  const pos = [], idx = [], R = M + 1;
  for (const [z, w, h, y, n, nb = n] of S) for (let j = 0; j <= M; j++) {
    const t = t0 + (t1 - t0) * j / M, c = Math.cos(t), s = Math.sin(t), e = s < 0 ? nb : n;
    pos.push(Math.sign(c) * Math.abs(c) ** (2 / e) * w / 2 * grow, y + Math.sign(s) * Math.abs(s) ** (2 / e) * h / 2 * grow, z);
  }
  for (let i = 0; i < S.length - 1; i++) for (let j = 0; j < M; j++) { const a = i * R + j; idx.push(a, a + 1, a + R, a + 1, a + R + 1, a + R); }
  if (caps) for (const [i, f] of [[0, 1], [S.length - 1, 0]]) { const ci = pos.length / 3; pos.push(0, S[i][3], S[i][0]); for (let j = 0; j < M; j++) { const a = i * R + j; f ? idx.push(ci, a, a + 1) : idx.push(ci, a + 1, a); } }
  const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3)); g.setIndex(idx); g.computeVertexNormals(); return g;
}

export function buildScale(spec) {
  const d = spec.design, k = 1 / d.k, zc = spec.zc, g = new THREE.Group(), I = new THREE.Matrix4();
  const Z = z => (z - zc) * k, sec = a => a.map(([z, w, h, y, n, nb]) => [Z(z), w * k, h * k, y * k, n, nb ?? n]), sta = a => a.map(([x, y, z, c, t]) => [x * k, y * k, Z(z), c * k, t]);
  const C0 = d.canopy, nozZ = d.noz ? d.noz.z : 99, finTop = Math.max(...d.fins.map(f => f.y + f.sta.at(-1)[0] * Math.cos(f.cant * Math.PI / 180)));
  const body = skin(d.col, { glare: C0 && d.cat !== 'cargo' ? [C0[0][0] - (d.cat === 'jet' ? 2.4 : 1.6), C0[0][0] + .2] : null, soot: d.noz ? nozZ - .2 : 99, band: finTop - (d.cat === 'cargo' ? 1.1 : .55), bandZ: d.len * .62 }), std = (c, o = {}) => new THREE.MeshStandardMaterial({ color: c, roughness: 0.5, ...o });
  const black = std(0x15171a, { roughness: 0.8 }), dark = std(0x34383c, { roughness: 0.45, metalness: 0.6 }), steel = std(0xb4b9be, { roughness: 0.3, metalness: 0.85 }), rubber = std(0x18191a, { roughness: 0.9 }), white = std(0xe8eaeb);
  const glass = std(d.gold ? 0x5a4312 : 0x0c1620, { roughness: 0.05, metalness: 0.92, envMapIntensity: 2 });
  // 透明座艙罩：看得到裡面的座椅與飛行員；匿蹤機是金色鍍膜
  const clear = new THREE.MeshPhysicalMaterial({ color: d.gold ? 0xb08a3c : 0xbfd8e8, metalness: d.gold ? .35 : 0, roughness: .03, transparent: true, opacity: d.gold ? .42 : .22, envMapIntensity: 2.4, clearcoat: 1, depthWrite: false });
  const add = (geo, m, p = g) => { const o = new THREE.Mesh(geo, m); p.add(o); return o; };
  const ck = new THREE.Group(); g.add(ck); // 座艙內部（高擬真模型也借用）
  // 寫入機身座標，讓迷彩在各零件間連續
  const tag = (geo, M = I) => {
    const p = geo.attributes.position, n = geo.attributes.normal, a = new Float32Array(p.count * 3), b = new Float32Array(p.count * 3), v = new THREE.Vector3(), N = new THREE.Matrix3().getNormalMatrix(M);
    for (let i = 0; i < p.count; i++) { v.fromBufferAttribute(p, i).applyMatrix4(M); a.set([v.x / k, v.y / k, v.z / k + zc], i * 3); v.fromBufferAttribute(n, i).applyMatrix3(N); b.set([v.x, v.y, v.z], i * 3); }
    geo.setAttribute('aP', new THREE.BufferAttribute(a, 3)); geo.setAttribute('aN', new THREE.BufferAttribute(b, 3)); return geo;
  };
  const mat4 = o => { o.updateMatrix(); return o.parent && o.parent !== g ? mat4(o.parent).clone().multiply(o.matrix) : o.matrix.clone(); };
  // 繞鉸鏈線轉的舵面（hu＝鉸鏈弦位；whole＝全動）
  const hinge = (st, hu, p, mat = body, u0 = hu + 0.01) => {
    const a = st[0], b = st.at(-1), A = new THREE.Vector3(a[0], a[1], a[2] + a[3] * hu), B = new THREE.Vector3(b[0], b[1], b[2] + b[3] * hu);
    if (u0 === 0) B.z = A.z; // 全動翼面：轉軸垂直機身
    const X = B.sub(A).normalize(), Zz = new THREE.Vector3(0, 0, 1).addScaledVector(X, -X.z).normalize(), Y = Zz.clone().cross(X), base = new THREE.Group(), rot = new THREE.Group();
    new THREE.Matrix4().makeBasis(X, Y, Zz).setPosition(A).decompose(base.position, base.quaternion, base.scale); p.add(base); base.add(rot); base.updateMatrix();
    const geo = tag(foil(st, u0, 1), p === g ? I : mat4(p)); geo.applyMatrix4(base.matrix.clone().invert()); add(geo, mat, rot); return rot;
  };

  // ---- 機身、進氣道、座艙 ----
  const F = sec(d.fus), FS = smooth(F, 5);
  add(tag(loftX(FS, 48)), body);
  const at = z => { let i = 0; while (i < FS.length - 2 && FS[i + 1][0] < z) i++; return FS[i]; };
  if (d.cat === 'jet') { const a = FS[0]; add(new THREE.ConeGeometry(0.0016, 0.05, 8), steel).position.set(0, a[3], a[0] - 0.018); g.children.at(-1).rotation.x = -Math.PI / 2; }
  for (const p of d.pods || []) for (const x of p.x) {
    const n = new THREE.Group(); n.position.x = x * k; g.add(n); const s = sec(p.sec), M = mat4(n);
    add(tag(loftX(smooth(s, 4), 32), M), body, n);
    if (p.mouth) { const f = s[0]; add(loft([[f[0] - 0.0006, f[1] * 0.86, f[2] * 0.86, f[3], f[4]], [f[0] + 0.001, f[1] * 0.86, f[2] * 0.86, f[3], f[4]]], 32), black, n); }
  }
  if (d.canopy) {
    const C = smooth(sec(d.canopy), 5); add(loft(C, 32, -0.12, Math.PI + 0.12), clear).renderOrder = 2;
    cockpit(C);
    for (const z of d.frames) { let i = 0; while (C[i][0] < Z(z)) i++; const a = C[i]; add(loft([a, a.map((v, j) => j ? v : v + 0.0035)], 28, 0, Math.PI, 1.03, false), body.clone ? std(d.col.top) : body); }
    const b = C.filter(s => s[0] > Z(d.canopy[1][0]) && s[0] < Z(d.canopy.at(-2)[0])); if (b.length > 2) for (const t of [[-0.1, 0.02], [Math.PI - 0.02, Math.PI + 0.1]]) add(loft(b, 4, t[0], t[1], 1.025, false), std(d.col.top));
  }
  for (const [a, b, t0, t1] of d.glaze || []) {
    const r = FS.filter(s => s[0] >= Z(a) && s[0] <= Z(b)); add(loft(r, 30, t0 * Math.PI, t1 * Math.PI, 1.012, false), glass);
    for (let i = 0; i <= 7; i++) { const t = t0 + (t1 - t0) * i / 7; add(loft(r, 2, (t - 0.006) * Math.PI, (t + 0.006) * Math.PI, 1.022, false), std(d.col.camo)); }
  }

  // ---- 座艙：開口、儀表板、抬頭顯示器、彈射椅、飛行員 ----
  function cockpit(C) {
    const addC = (geo, m) => add(geo, m, ck);
    const top = z => { const a = at(z); return a[3] + a[2] / 2; }, cap = z => { let i = 0; while (i < C.length - 2 && C[i + 1][0] < z) i++; return C[i]; };
    const z0 = C[0][0], z1 = C.at(-1)[0], L = z1 - z0, m = k;
    const tub = std(0x1b1e21, { roughness: .85 }), seatM = std(0x2b2f2a, { roughness: .8 }), suit = std(d.cat === 'prop' ? 0x6b5a3e : 0x5b6347, { roughness: .9 }), helm = std(d.cat === 'prop' ? 0x4a3a2a : 0xd9dcdc, { roughness: .45 });
    // 開口：沿座艙罩下緣的深色底
    const fl = C.filter(a => a[0] > z0 + L * .06 && a[0] < z1 - L * .08).map(a => [a[0], a[1] * .9, .0008, top(a[0]) + .0006, 2]);
    if (fl.length > 1) add(loft(fl, 24, 0, Math.PI * 2, 1, true), tub);
    const seats = d.seats || [d.canopy[0][0] + (d.canopy.at(-1)[0] - d.canopy[0][0]) * .55];
    // 儀表板遮罩與抬頭顯示器
    { const zp = Math.max(Z(seats[0]) - .8 * m, z0 + L * .3), a = cap(zp), y = top(zp), w = a[1] * .62, hc = Math.max(.002, Math.min(.26 * m, (a[3] + a[2] / 2 - y) * .6));
      const b = addC(new THREE.BoxGeometry(w, hc, .25 * m), std(0x2a2e32, { roughness: .9 })); b.position.set(0, y + hc / 2, zp); b.userData.panel = 1;
      const scr = document.createElement('canvas'); scr.width = 128; scr.height = 32; const x = scr.getContext('2d'); x.fillStyle = '#111'; x.fillRect(0, 0, 128, 32);
      for (const [px, c] of [[8, '#3c8'], [50, '#2a7'], [92, '#6ad']]) { x.fillStyle = c; x.fillRect(px, 6, 28, 20); }
      const t = new THREE.CanvasTexture(scr); const p = addC(new THREE.PlaneGeometry(w * .9, hc * .8), new THREE.MeshBasicMaterial({ map: t })); p.position.set(0, y + hc * .45, zp + .126 * m); p.userData.panel = 1;
      if (d.cat === 'jet') { const h = addC(new THREE.PlaneGeometry(w * .45, .2 * m), new THREE.MeshPhysicalMaterial({ color: 0x9fffbf, transparent: true, opacity: .25, roughness: .05, depthWrite: false, side: THREE.DoubleSide })); h.position.set(0, y + hc + .09 * m, zp + .05 * m); h.rotation.x = -.35; h.userData.panel = 1; } }
    for (const zs of seats) {
      const z = Z(zs), a = cap(z), y = top(z), ceil = a[3] + a[2] / 2 - .002;
      const hr = .145 * m, hy = Math.min(y + .32 * m, ceil - hr - .01 * m);
      const back = addC(new THREE.BoxGeometry(.5 * m, (hy - y) + .5 * m, .16 * m), seatM); back.position.set(0, y + (hy - y + .5 * m) / 2 - .4 * m, z + .28 * m); back.rotation.x = -.18;
      const hd = addC(new THREE.BoxGeometry(.34 * m, .3 * m, .14 * m), seatM); hd.position.set(0, Math.min(hy + .05 * m, ceil - .15 * m), z + .36 * m);
      if (d.cat === 'jet') for (const sx of [-1, 1]) { const st = addC(new THREE.BoxGeometry(.04 * m, .1 * m, .03 * m), std(0xf1c40f)); st.position.set(sx * .1 * m, hd.position.y + .1 * m, z + .3 * m); }
      const body = addC(new THREE.BoxGeometry(.46 * m, .5 * m, .3 * m), suit); body.position.set(0, hy - .3 * m, z + .08 * m); body.rotation.x = -.18;
      const h = addC(new THREE.SphereGeometry(hr, 18, 14), helm); h.position.set(0, hy, z);
      const v = addC(new THREE.SphereGeometry(hr * 1.02, 18, 10, -Math.PI * .45, Math.PI * .9, Math.PI * .28, Math.PI * .32), std(d.cat === 'prop' ? 0x2a2a2a : 0x1a2430, { roughness: .1, metalness: .8 })); v.position.copy(h.position); v.rotation.y = Math.PI;
      if (d.cat === 'jet') { const mk = addC(new THREE.BoxGeometry(.11 * m, .1 * m, .1 * m), std(0x3d4246)); mk.position.set(0, hy - .12 * m, z - .12 * m); }
    }
  }

  // ---- 外掛物：副油箱、飛彈、掛架（只有外觀）----
  const W0 = sta(d.wing), tankSkin = skin({ ...d.col, nz: -99 }, { band: 99 });
  const store = (x, z, type, side) => {
    const S = { tank: [4.6, .37], ctank: [7.2, .72], msl: [2.9, .064], amr: [3.66, .088], phx: [3.96, .19], bomb: [2.3, .14] }[type], L = S[0] * k, r = S[1] * k;
    const xs = x * k, wy = x === 0 ? at(Z(z))[3] - at(Z(z))[2] / 2 : lerpSt(W0, xs)[1] - lerpSt(W0, xs)[3] * lerpSt(W0, xs)[4] * .3, yc = wy - (type === 'ctank' ? .25 : .32) * k - r;
    const n = new THREE.Group(); n.position.set(side * xs, yc, Z(z)); g.add(n);
    const mat = type === 'tank' || type === 'ctank' ? tankSkin : white;
    if (type === 'tank' || type === 'ctank' || type === 'bomb') add(loftX(smooth([[-L / 2, r * .15, r * .15, 0, 2], [-L * .3, r * 1.7, r * 1.7, 0, 2], [0, r * 2, r * 2, 0, 2], [L * .25, r * 1.9, r * 1.9, 0, 2], [L / 2, r * .3, r * .3, 0, 2]], 4), 20), type === 'bomb' ? std(0x4c5a3a) : mat, n);
    else { const c = add(new THREE.CylinderGeometry(r, r, L * .9, 12), white, n); c.rotation.x = Math.PI / 2; const h = add(new THREE.SphereGeometry(r, 12, 8), type === 'msl' ? black : white, n); h.scale.z = 2.2; h.position.z = -L * .45;
      for (const zz of [-.3, .42]) for (const a of [.785, 2.356]) { const f = add(new THREE.BoxGeometry(r * (zz < 0 ? 4 : 5.5), .0007, L * (zz < 0 ? .08 : .1)), std(0xd5d8da), n); f.position.z = zz * L; f.rotation.z = a; }
      const band = add(new THREE.CylinderGeometry(r * 1.02, r * 1.02, L * .03, 12), std(0xf1c40f), n); band.rotation.x = Math.PI / 2; band.position.z = -L * .15; }
    const py = add(new THREE.BoxGeometry(.06 * k, Math.max(.002, wy - yc - r * .6), Math.min(L * .5, 1.6 * k)), tankSkin, n); py.position.y = r * .6 + (wy - yc - r * .6) / 2;
    if (type === 'tank' || type === 'ctank') for (const a of [-1, 1]) { const f = add(new THREE.BoxGeometry(.0006, r * 1.2, L * .1), tankSkin, n); f.position.set(0, -r * .9, L * .4); f.rotation.z = a * .6; }
  };
  for (const [x, z, t] of d.stores || []) for (const s of x ? [1, -1] : [1]) store(x, z, t, s);

  // ---- 小零件：天線、燈、空速管、尾鉤、排氣管、機槍口 ----
  { const zm = C0 ? Z(C0.at(-1)[0]) + 1.2 * k : Z(d.len * .45), a = at(zm), ab = at(Z(d.len * .55));
    const blade = (z, y, up) => { const b = add(new THREE.BoxGeometry(.03 * k, .32 * k, .38 * k), d.cat === 'cargo' ? white : body); b.position.set(0, y + (up ? .16 : -.16) * k, z); b.rotation.x = up ? -.35 : .35; };
    blade(zm, a[3] + a[2] / 2, 1); blade(Z(d.len * .55), ab[3] - ab[2] / 2, 0);
    const lamp = (x, y, z, c, r = .07) => { const l = add(new THREE.SphereGeometry(r * k, 10, 8), std(c, { emissive: c, emissiveIntensity: 1.6 })); l.position.set(x, y, z); return l; };
    lamp(0, ab[3] - ab[2] / 2 - .02 * k, Z(d.len * .5), 0xff2020, .09); const tl = FS.at(-1); lamp(0, tl[3] + tl[2] * .4, tl[0] - .003, 0xffffff, .06);
    if (d.cat === 'jet') for (const s of [1, -1]) for (const zz of [C0[0][0] - 1.6, d.wing[0][2] + d.wing[0][3] * .75]) { const a2 = at(Z(zz)), f = add(new THREE.BoxGeometry(.004 * k, .09 * k, .9 * k), std(0x9fe8a0, { emissive: 0x9fe8a0, emissiveIntensity: .7, roughness: .4 })); f.position.set(s * (a2[1] / 2 + .002 * k), a2[3] + a2[2] * .12, Z(zz)); f.rotation.x = .02; }
    if (d.hook) { const zh = Z(d.len * .86), a3 = at(zh); g.add(rod([0, a3[3] - a3[2] * .45, zh - .5 * k], [0, a3[3] - a3[2] * .62, zh + 1.1 * k], .045 * k, std(0x2b2d2f))); }
    if (d.cat === 'prop') {
      const pt = lerpSt(W0, W0.at(-1)[0] * .7); g.add(rod([-pt[0], pt[1] - .05 * k, pt[2] - .2 * k], [-pt[0], pt[1] - .05 * k, pt[2] - .95 * k], .022 * k, steel));
      for (const [x0, x1] of d.guns ? [d.guns] : []) for (const s of [1, -1]) for (let i = 0; i < 3; i++) { const x = (x0 + (x1 - x0) * i / 2) * k, p = lerpSt(W0, x), c = add(new THREE.CylinderGeometry(.025 * k, .025 * k, .5 * k, 8), black); c.rotation.x = Math.PI / 2; c.position.set(s * x, p[1], p[2] - .15 * k); }
      if (d.stacks) for (const s of [1, -1]) for (let i = 0; i < d.stacks[2]; i++) { const z = Z(d.stacks[0] + i * d.stacks[1]), a4 = at(z), e = add(new THREE.CylinderGeometry(.05 * k, .065 * k, .22 * k, 8), std(0x3a2a20, { roughness: .9, metalness: .4 })); e.position.set(s * (a4[1] / 2 + .05 * k), a4[3] + d.stacks[3] * k, z); e.rotation.z = s * Math.PI / 2; }
      if (d.mast) { const zm2 = Z(d.mast), a5 = at(zm2), mm = add(new THREE.BoxGeometry(.03 * k, .7 * k, .3 * k), body); mm.position.set(0, a5[3] + a5[2] / 2 + .3 * k, zm2); mm.rotation.x = -.4; }
      if (d.rootIntake) for (const s of [1, -1]) { const [x0, x1] = d.rootIntake, p = lerpSt(W0, (x0 + x1) / 2 * k), sl = add(new THREE.BoxGeometry((x1 - x0) * k, .1 * k, .02 * k), black); sl.position.set(s * (x0 + x1) / 2 * k, p[1] + .02 * k, p[2] + .01 * k); }
    }
  }

  // ---- 主翼（含 F-14 可變後掠）----
  const ail = [], elv = [], rud = [], swing = [], tipL = [];
  const W = sta(d.wing), half = W.at(-1)[0], H = 0.75;
  const wingOn = (st, p, x0, x1, M) => {
    const a = st[0][0], b = st.at(-1)[0], put = (u, v, c0, c1) => v - u > 1e-4 && add(tag(foil(cut(st, u, v), c0, c1), M), body, p);
    put(a, x0, 0, 1); put(x0, x1, 0, H); put(x1, b, 0, 1); return hinge(cut(st, x0, x1), H, p);
  };
  for (const s of [1, -1]) {
    const w = new THREE.Group(); w.scale.x = s; g.add(w); const M = mat4(w);
    if (d.swing) {
      add(tag(foil(W, 0, 1), M), body, w);
      const q = spec.swing, piv = new THREE.Group(); piv.position.set(q.px, 0, q.pz); w.add(piv);
      const st = q.sta.map(a => [a[0] - q.px, a[1], a[2] - q.pz, a[3], a[4]]), L = st.at(-1)[0] - st[0][0];
      ail.push([wingOn(st, piv, st[0][0] + L * d.ail[0], st[0][0] + L * d.ail[1], mat4(piv)), s]); swing.push(piv);
    } else { ail.push([wingOn(W, w, half * d.ail[0], half * d.ail[1], M), s]); }
    const T = d.swing ? null : W.at(-1);
    if (T) { const l = add(new THREE.SphereGeometry(0.006, 10, 8), std(s > 0 ? 0x22ff66 : 0xff2a2a, { emissive: s > 0 ? 0x22ff66 : 0xff2a2a, emissiveIntensity: 1.5 }), w); l.position.set(T[0], T[1], T[2] + T[3] * 0.3); }
    // 水平尾、前翼
    if (d.tail) { const t = sta(d.tail); if (d.elev) { add(tag(foil(t, 0, 0.66), M), body, w); elv.push([hinge(t, 0.66, w), 1, s]); } else elv.push([hinge(t, 0.5, w, body, 0), 1, s]); }
    if (d.canard) elv.push([hinge(sta(d.canard), 0.5, w, body, 0), -1, s]);
    // 翼尖飛彈／油箱
    const R = d.rails, P = d.tips;
    if (R) { const m = new THREE.Group(); m.position.set(R.x * k, R.y * k, Z(R.z)); w.add(m); const r = 0.0635 * k, l = R.l * k; const c = add(new THREE.CylinderGeometry(r, r, l * 0.94, 12), white, m); c.rotation.x = Math.PI / 2; c.position.z = l / 2; const h = add(new THREE.SphereGeometry(r, 12, 8), black, m); h.scale.z = 2; for (const z of [0.12, 0.92]) for (const a of [0.785, 2.356]) { const f = add(new THREE.BoxGeometry(0.5 * k, 0.006 * k + 0.0006, 0.22 * k), white, m); f.position.z = l * z; f.rotation.z = a; } }
    if (P) { const m = add(tag(loft(smooth([[Z(P.z), .04 * k, .04 * k, P.y * k, 2], [Z(P.z + P.l * .18), P.r * 1.5 * k, P.r * 1.5 * k, P.y * k, 2], [Z(P.z + P.l * .4), P.r * 2 * k, P.r * 2 * k, P.y * k, 2], [Z(P.z + P.l * .7), P.r * 1.8 * k, P.r * 1.8 * k, P.y * k, 2], [Z(P.z + P.l), .05 * k, .05 * k, P.y * k, 2]], 4), 24)), body, w); m.position.x = P.x * k; }
  }
  // ---- 垂尾、腹鰭 ----
  const fins = [...d.fins.map(f => [f, 1]), ...(d.strakes || []).map(f => [{ ...f, x: [f.x] }, 0])];
  for (const [f, mov] of fins) for (const x of f.x) for (const s of x ? [1, -1] : [1]) {
    const p = new THREE.Group(), q = new THREE.Group(); p.scale.x = s; g.add(p); q.position.set(x * k, f.y * k, 0); q.rotation.z = Math.PI / 2 - f.cant * Math.PI / 180; p.add(q);
    const t0 = d.cat === 'jet' ? 0.05 : 0.1, st = f.sta.map(([h, z, c], i) => [h * k, 0, Z(z), c * k, t0 * (i === f.sta.length - 1 ? 0.8 : 1)]), M = mat4(q), h = st.at(-1)[0], put = (a, b, u, v) => add(tag(foil(cut(st, a, b), u, v), M), body, q);
    if (!mov) { add(tag(foil(st, 0, 1), M), body, q); continue; }
    const a = h * 0.1, b = h * 0.86; put(0, a, 0, 1); put(a, b, 0, 0.7); put(b, h, 0, 1); rud.push([hinge(cut(st, a, b), 0.7, q), s]);
    const m = lerpSt(st, h * 0.62), tx = decal(textTex(d.cat === 'prop' ? 'YN' : 'ynfly', d.col.metal ? '#20262c' : '#e9edf0', 256, 96), m[3] * 0.5, m[3] * 0.19, I);
    for (const o of [1, -1]) { const e = new THREE.Mesh(tx.geometry, tx.material); e.matrixAutoUpdate = false; e.matrix.makeBasis(new THREE.Vector3(0, 0, o * s), new THREE.Vector3(1, 0, 0), new THREE.Vector3(0, o, 0)).setPosition(m[0], o * (m[3] * m[4] * 0.5 + 0.0014), m[2] + m[3] * 0.40); q.add(e); }
  }

  // ---- 噴嘴與尾焰 ----
  const flames = [];
  if (d.noz) for (const x of d.noz.x) {
    const N = d.noz, n = new THREE.Group(); n.position.set(x * k, N.y * k, Z(N.z)); g.add(n); const r = N.r * k, l = N.l * k;
    if (N.flat) { add(loft([[0, r * 2, r * 1.7, 0, 6], [l * .6, r * 1.9, r * 1.2, 0, 8], [l, r * 1.8, r * .75, 0, 8]], 32), dark, n); add(loft([[l, r * 1.6, r * .55, 0, 8], [l + .0008, r * 1.6, r * .55, 0, 8]], 24), black, n); }
    else {
      const prof = [[r, 0], [r * 1.02, l * .25], [r * .95, l * .6], [r * .8, l], [r * .72, l], [r * .68, l * .5], [0, l * .45]].map(p => new THREE.Vector2(...p)), ge = new THREE.LatheGeometry(prof, 28); ge.rotateX(Math.PI / 2); add(ge, dark, n).material.side = THREE.DoubleSide;
      for (let i = 0; i < 14; i++) { const a = i / 14 * 6.283; n.add(rod([Math.cos(a) * r * 1.02, Math.sin(a) * r * 1.02, l * .2], [Math.cos(a) * r * .82, Math.sin(a) * r * .82, l], 0.0007, black)); }
    }
    const fl = new THREE.Group(); fl.position.z = l * (N.flat ? 1 : .55); n.add(fl);
    for (const [rr, ll, c, o] of [[.66, 5.5, 0xff7a2a, .35], [.45, 3.4, 0xffd28a, .6], [.25, 2.0, 0xbfdcff, .8]]) { const c1 = new THREE.ConeGeometry(r * rr, r * ll, 18, 1, true); c1.rotateX(Math.PI / 2); c1.translate(0, 0, r * ll / 2); const m = add(c1, new THREE.MeshBasicMaterial({ color: c, transparent: true, opacity: o, blending: THREE.AdditiveBlending, depthWrite: false, side: THREE.DoubleSide }), fl); if (N.flat) m.scale.set(1.3, .5, 1); }
    fl.visible = false; flames.push(fl);
  }
  // ---- 螺旋槳 ----
  const props = [], discs = [], sets = [];
  if (d.eng) for (const x of d.eng.xs || [0]) {
    const E = d.eng, n = new THREE.Group(); n.position.set(x * k, E.y * k, Z(E.z)); g.add(n); const R = E.D / 2 * k;
    if (E.radial) { // 星型發動機：黑色進氣面＋氣缸
      const z = (d.fus[0][0] - E.z) * k, r = d.fus[0][1] / 2 * k; const f = add(new THREE.CircleGeometry(r * .9, 36), black, n); f.position.z = z - .001; f.rotation.y = Math.PI;
      for (let i = 0; i < 18; i++) { const a = i / 18 * 6.283, c = add(new THREE.CylinderGeometry(r * .13, r * .13, r * .4, 8), dark, n); c.position.set(Math.cos(a) * r * .62, Math.sin(a) * r * .62, z - .003); c.rotation.z = a - 1.5708; }
      const c = add(new THREE.CylinderGeometry(r * .2, r * .32, Math.abs(z) + .004, 24), steel, n); c.rotation.x = -Math.PI / 2; c.position.z = z / 2;
    }
    const p = new THREE.Group(); n.add(p); props.push(p);
    const sr = (E.spin || .13) * k, sp = add(new THREE.SphereGeometry(sr, 24, 14, 0, 6.2832, 0, Math.PI / 2), E.spin ? std(d.col.nose, { roughness: .35 }) : steel, p); sp.scale.y = E.spin ? 1.9 : 1.3; sp.rotation.x = -Math.PI / 2;
    if (E.spin) { const b = add(new THREE.CylinderGeometry(sr, sr, (d.fus[0][0] > E.z ? d.fus[0][0] - E.z : .1) * k, 24), std(d.col.nose, { roughness: .35 }), p); b.rotation.x = Math.PI / 2; b.position.z = (d.fus[0][0] > E.z ? d.fus[0][0] - E.z : .1) * k / 2; }
    const bl = new THREE.Group(); p.add(bl); sets.push(bl); const bg = bladeGeo(sr * .8, R, R * 1.24), yel = std(0xf2b51d);
    for (let i = 0; i < E.blades; i++) { const b = new THREE.Group(); b.rotation.z = i / E.blades * 6.2832; add(bg, black, b); const t = add(new THREE.BoxGeometry(R * .07, .0105, .003), yel, b); t.position.x = R * .965; bl.add(b); }
    const ds = add(new THREE.CircleGeometry(R, 44), new THREE.MeshBasicMaterial({ color: 0x222222, transparent: true, opacity: 0, side: THREE.DoubleSide, depthWrite: false }), n); discs.push(ds);
  }

  // ---- 起落架 ----
  const G = d.gear, legs = [], gy = -spec.gearH;
  const wheel = (p, x, y, z, r, wd = .32) => { const t = add(new THREE.TorusGeometry(r * .7, r * .3, 10, 24), rubber, p); t.rotation.y = Math.PI / 2; t.position.set(x, y, z); t.scale.z = wd * 2.6; const h = add(new THREE.CylinderGeometry(r * .55, r * .55, r * .5, 18), white, p); h.rotation.z = Math.PI / 2; h.position.set(x, y, z); };
  const leg = (x, z, r, dual, ybot, top, tandem) => {
    const p = new THREE.Group(); p.position.set(x, top, z); g.add(p); const y = ybot + r - top, o = dual ? r * .5 : 0;
    for (const dz of tandem ? [-tandem / 2, tandem / 2] : [0]) { for (const q of dual && !tandem ? [-1, 1] : [x && !tandem ? Math.sign(x) * .7 : 0]) wheel(p, q * (o || r * .55), y, dz, r); p.add(rod([0, 0, dz], [0, y, dz], Math.max(.0022, r * .14), steel)); }
    if (!tandem) p.add(rod([0, 0, r * 1.3], [0, y * .55, 0], Math.max(.0015, r * .09), steel)); if (spec.retract && !G.tw) { const dr = add(new THREE.BoxGeometry(.0016, Math.abs(y) * .5, r * 2), white, p); dr.position.set((x ? Math.sign(x) : 1) * r * .75, y * .28, r * .2); }
    legs.push(p); return p;
  };
  const top = (G.top ?? -.35) * k;
  for (const s of [1, -1]) leg(s * spec.gear.x, spec.gear.z, G.r * k, G.dual && !G.tandem, gy, top, G.tandem && G.tandem * k);
  if (G.tw) { const p = leg(0, spec.gear.nz, G.nr * k, 0, spec.gear.ty, G.ty * k + 0.045); legs.pop(); p.userData.tail = 1; }
  else leg(0, spec.gear.nz, G.nr * k, 1, gy, top);

  // ---- 機身編號 ----
  { const z = Z(d.cat === 'cargo' ? 8 : d.canopy[1][0] + (d.cat === 'prop' ? 3.1 : -.1)), a = at(z), h = a[2] * (d.cat === 'cargo' ? .16 : .3), t = textTex(d.name.replace(/[^\x00-\x7f]/g, '').trim().split(' ')[0] || (spec.key === 'j20' ? 'J-20' : 'J-10'), d.col.metal ? '#20262c' : '#e9edf0', 512, 128);
    for (const s of [1, -1]) g.add(decal(t, h * 4, h, new THREE.Matrix4().makeRotationY(s * Math.PI / 2).setPosition(s * (a[1] / 2 + .0018), a[3] + a[2] * (d.cat === 'cargo' ? .02 : .0), z)));
    // 機鼻編號（原創，非真實部隊塗裝）
    if (d.cat !== 'cargo') { const zn = Z(C0[0][0] - (d.cat === 'jet' ? 1.6 : -2.2)), an = at(zn), hn = an[2] * .22, num = textTex(String(d.num || 101), d.col.metal ? '#20262c' : '#eef1f3', 256, 128);
      for (const s of [1, -1]) g.add(decal(num, hn * 1.6, hn, new THREE.Matrix4().makeRotationY(s * Math.PI / 2).setPosition(s * (an[1] / 2 + .0018), an[3] - an[2] * .05, zn))); } }

  // 沒有塗裝座標的機身色小零件（天線、桅杆等）在這裡補上
  g.updateMatrixWorld(true);
  g.traverse(o => { if (o.isMesh && (o.material === body || o.material === tankSkin) && !o.geometry.attributes.aP) tag(o.geometry, o.matrixWorld); });
  g.traverse(o => { if (o.isMesh && !o.material.transparent) { o.castShadow = true; o.receiveShadow = true; } });
  const D = Math.PI / 180;
  return {
    group: g, cockpit: ck,
    update(c, rpm, dt) {
      for (const [r, s] of ail) r.rotation.x = (-s * c.ail * d.ailMax - (d.elevon || 0) * c.ele) * D;
      for (const [r, q, s] of elv) r.rotation.x = q > 0 ? (-c.ele * d.tailMax - s * c.ail * (d.taileron || 0)) * D : c.ele * d.canardMax * D;
      for (const [r, s] of rud) r.rotation.x = s * c.rud * 25 * D;
      for (const p of swing) p.rotation.y = -(c.sweep || 0);
      const G1 = c.gear ?? 1; if (spec.retract) for (const p of legs) { p.rotation.x = (1 - G1) * 1.5; p.visible = G1 > .04; }
      for (const p of props) p.rotation.z -= rpm * dt;
      for (const x of discs) x.material.opacity = Math.min(.26, Math.max(0, (rpm - 20) / 60));
      for (const b of sets) b.visible = rpm < 45;
      const f = flames.length ? Math.max(0, (rpm / 1500 - .78) / .22) : 0;
      for (const x of flames) { x.visible = f > .02; x.scale.set(1, 1, f * (.85 + Math.random() * .3)); }
    },
  };
}
