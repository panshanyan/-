// 縮尺機外型產生器：讀 designs.js 的實機尺寸，生出機身、翼面、可動舵面、噴嘴／螺旋槳、可收放起落架
import * as THREE from 'three';
import { loft, smooth, rod, textTex, decal, bladeGeo } from './trainer.js';
import { foil, lerpSt, cut } from './c119.js';

// 蒙皮：依「機身座標（實機公尺）」上迷彩、機腹色、雷達罩與面板線
function skin(c) {
  const m = new THREE.MeshStandardMaterial({ color: 0xffffff, roughness: c.metal ? 0.34 : 0.5, metalness: c.metal || 0.12, envMapIntensity: c.metal ? 1.7 : 1.1 });
  const col = h => ({ value: new THREE.Color(h) });
  m.onBeforeCompile = s => {
    Object.assign(s.uniforms, { uT: col(c.top), uC: col(c.camo), uB: col(c.belly), uN: col(c.nose), uZ: { value: c.nz }, uK: { value: c.k ? 0.42 : 0.2 } });
    s.vertexShader = s.vertexShader.replace('#include <common>', '#include <common>\nattribute vec3 aP; attribute vec3 aN; varying vec3 vP; varying vec3 vQ;').replace('#include <begin_vertex>', '#include <begin_vertex>\nvP = aP; vQ = aN;');
    s.fragmentShader = s.fragmentShader.replace('#include <common>', `#include <common>
varying vec3 vP; varying vec3 vQ; uniform vec3 uT, uC, uB, uN; uniform float uZ, uK;
float h21(vec2 p){ p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p){ vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f); return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y); }
float pl(float v){ float d = abs(fract(v) - .5), w = fwidth(v); return 1. - smoothstep(.0, 1.3 * w, .5 - d); }`)
      .replace('#include <color_fragment>', `#include <color_fragment>
{ vec2 g = vec2(vP.x + vP.y * .8, vP.z); float n = vn(g * uK + 3.7) * .7 + vn(g * uK * 2.3) * .3;
  vec3 c = mix(uT, uC, smoothstep(.49, .515, n)); vec3 q = normalize(vQ);
  c = mix(uB, c, smoothstep(-.42, -.26, q.y));
  c = mix(uN, c, smoothstep(uZ - .02, uZ + .02, vP.z));
  float dist = fwidth(vP.z) + fwidth(vP.x), fade = 1. - smoothstep(.05, .22, dist);
  float ln = max(pl(vP.z / 1.3), abs(q.y) > .6 ? pl(vP.x / 1.1 + .27) : pl(vP.y / .9 + .31));
  c *= 1. - .30 * ln * fade; c *= .96 + .08 * vn(g * 1.7);
  diffuseColor.rgb = c; }`);
  };
  return m;
}

export function buildScale(spec) {
  const d = spec.design, k = 1 / d.k, zc = spec.zc, g = new THREE.Group(), I = new THREE.Matrix4();
  const Z = z => (z - zc) * k, sec = a => a.map(([z, w, h, y, n]) => [Z(z), w * k, h * k, y * k, n]), sta = a => a.map(([x, y, z, c, t]) => [x * k, y * k, Z(z), c * k, t]);
  const body = skin(d.col), std = (c, o = {}) => new THREE.MeshStandardMaterial({ color: c, roughness: 0.5, ...o });
  const black = std(0x15171a, { roughness: 0.8 }), dark = std(0x34383c, { roughness: 0.45, metalness: 0.6 }), steel = std(0xb4b9be, { roughness: 0.3, metalness: 0.85 }), rubber = std(0x18191a, { roughness: 0.9 }), white = std(0xe8eaeb);
  const glass = std(d.gold ? 0x5a4312 : 0x0c1620, { roughness: 0.05, metalness: 0.92, envMapIntensity: 2 });
  const add = (geo, m, p = g) => { const o = new THREE.Mesh(geo, m); p.add(o); return o; };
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
  add(tag(loft(FS, 44)), body);
  const at = z => { let i = 0; while (i < FS.length - 2 && FS[i + 1][0] < z) i++; return FS[i]; };
  if (d.cat === 'jet') { const a = FS[0]; add(new THREE.ConeGeometry(0.0016, 0.05, 8), steel).position.set(0, a[3], a[0] - 0.018); g.children.at(-1).rotation.x = -Math.PI / 2; }
  for (const p of d.pods || []) for (const x of p.x) {
    const n = new THREE.Group(); n.position.x = x * k; g.add(n); const s = sec(p.sec), M = mat4(n);
    add(tag(loft(smooth(s, 4), 32), M), body, n);
    if (p.mouth) { const f = s[0]; add(loft([[f[0] - 0.0006, f[1] * 0.86, f[2] * 0.86, f[3], f[4]], [f[0] + 0.001, f[1] * 0.86, f[2] * 0.86, f[3], f[4]]], 32), black, n); }
  }
  if (d.canopy) {
    const C = smooth(sec(d.canopy), 5); add(loft(C, 32, -0.12, Math.PI + 0.12), glass);
    for (const z of d.frames) { let i = 0; while (C[i][0] < Z(z)) i++; const a = C[i]; add(loft([a, a.map((v, j) => j ? v : v + 0.0035)], 28, 0, Math.PI, 1.03, false), body.clone ? std(d.col.top) : body); }
    const b = C.filter(s => s[0] > Z(d.canopy[1][0]) && s[0] < Z(d.canopy.at(-2)[0])); if (b.length > 2) for (const t of [[-0.1, 0.02], [Math.PI - 0.02, Math.PI + 0.1]]) add(loft(b, 4, t[0], t[1], 1.025, false), std(d.col.top));
  }
  for (const [a, b, t0, t1] of d.glaze || []) {
    const r = FS.filter(s => s[0] >= Z(a) && s[0] <= Z(b)); add(loft(r, 30, t0 * Math.PI, t1 * Math.PI, 1.012, false), glass);
    for (let i = 0; i <= 7; i++) { const t = t0 + (t1 - t0) * i / 7; add(loft(r, 2, (t - 0.006) * Math.PI, (t + 0.006) * Math.PI, 1.022, false), std(d.col.camo)); }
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
    tx.material.side = THREE.DoubleSide;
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
    for (const s of [1, -1]) g.add(decal(t, h * 4, h, new THREE.Matrix4().makeRotationY(s * Math.PI / 2).setPosition(s * (a[1] / 2 + .0018), a[3] + a[2] * (d.cat === 'cargo' ? .02 : .0), z))); }

  g.traverse(o => { if (o.isMesh && !o.material.transparent) { o.castShadow = true; o.receiveShadow = true; } });
  const D = Math.PI / 180;
  return {
    group: g,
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
