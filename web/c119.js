// C-119 飛行車廂：1/16.65，翼展 2 m。方盒機身＋蛤殼尾門、倒海鷗中翼、雙尾桁雙垂尾、雙星型引擎四葉槳
// 原點在主輪底面上方 0.22 m；前方 -Z、上方 +Y、右方 +X。塗裝為原創（裸金屬＋高視度橘）
import * as THREE from 'three';
import { loft, smooth, rod, textTex, decal, bladeGeo } from './trainer.js';

const BX = 0.264;                       // 發動機／尾桁中心距機身
const V3 = (x, y, z) => new THREE.Vector3(x, y, z);

// 翼型片段：沿翼站放樣，只取弦向 u0~u1（把舵面切開用）；站位 = [x, y, 前緣 z, 弦長, 厚度比]
export function foil(st, u0, u1) {
  const N = 16, pos = [], idx = [], ring = [];
  const prof = [];
  for (let i = 0; i <= N; i++) prof.push([u0 + (u1 - u0) * (1 - Math.cos(Math.PI * i / N)) / 2, 1]);
  for (let i = N; i >= 0; i--) prof.push([prof[i][0], -1]);
  for (const [x, y, z, c, t] of st) for (const [u, s] of prof) {
    const yt = 5 * t * c * (0.2969 * Math.sqrt(u) - 0.126 * u - 0.3516 * u * u + 0.2843 * u ** 3 - 0.1036 * u ** 4);
    const cam = 0.06 * c * u * (1 - u);
    pos.push(x, y + cam + s * yt, z + u * c);
  }
  const R = prof.length;
  for (let i = 0; i < st.length - 1; i++) for (let j = 0; j < R; j++) {
    const a = i * R + j, b = i * R + (j + 1) % R, c = a + R, d = b + R;
    idx.push(a, c, b, b, c, d);
  }
  for (const [k, f] of [[0, 1], [st.length - 1, 0]]) for (let j = 1; j < R - 1; j++) { const a = k * R; f ? idx.push(a, a + j, a + j + 1) : idx.push(a, a + j + 1, a + j); }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3)); g.setIndex(idx);
  g.computeVertexNormals();
  return g;
}
export const lerpSt = (st, x) => { let i = 0; while (i < st.length - 2 && x > st[i + 1][0]) i++; const a = st[i], b = st[i + 1], t = (x - a[0]) / (b[0] - a[0]); return a.map((v, k) => v + (b[k] - v) * t); };
export const cut = (st, x0, x1) => [lerpSt(st, x0), ...st.filter(s => s[0] > x0 + 1e-6 && s[0] < x1 - 1e-6), lerpSt(st, x1)];

// 可動舵面：把幾何搬到鉸鏈座標，轉動時繞鉸鏈線
function hinged(st, hingeU, mat) {
  const a = st[0], b = st[st.length - 1];
  const A = V3(a[0], a[1], a[2] + a[3] * hingeU), B = V3(b[0], b[1], b[2] + b[3] * hingeU);
  const X = B.clone().sub(A).normalize(), Z = V3(0, 0, 1).addScaledVector(X, -X.z).normalize(), Y = Z.clone().cross(X);
  const base = new THREE.Group(); base.matrix.makeBasis(X, Y, Z).setPosition(A); base.matrix.decompose(base.position, base.quaternion, base.scale);
  const g = foil(st, hingeU + 0.008, 1); g.applyMatrix4(base.matrix.clone().invert());
  const rot = new THREE.Group(); rot.add(new THREE.Mesh(g, mat)); base.add(rot);
  return { base, rot };
}

// 裸金屬蒙皮：面板拼接與鉚釘線
function skinTex() {
  const W = 1024, c = document.createElement('canvas'); c.width = c.height = W;
  const g = c.getContext('2d'); let s = 7; const R = () => (s = (s * 16807) % 2147483647) / 2147483647;
  g.fillStyle = '#d3d7db'; g.fillRect(0, 0, W, W);
  for (let y = 0; y < 8; y++) for (let x = 0; x < 10; x++) { const v = 198 + R() * 30 | 0; g.fillStyle = `rgb(${v},${v + 2},${v + 5})`; g.fillRect(x * 102.4 + (y % 2) * 40, y * 128, 102, 128); }
  g.strokeStyle = 'rgba(40,46,54,.5)'; g.lineWidth = 2;
  for (let y = 0; y < 8; y++) { g.beginPath(); g.moveTo(0, y * 128); g.lineTo(W, y * 128); g.stroke(); for (let x = 0; x < 10; x++) { g.beginPath(); g.moveTo(x * 102.4 + (y % 2) * 40, y * 128); g.lineTo(x * 102.4 + (y % 2) * 40, y * 128 + 128); g.stroke(); } }
  g.fillStyle = 'rgba(40,46,54,.35)'; for (let y = 0; y < 8; y++) for (let x = 0; x < W; x += 12) g.fillRect(x, y * 128 + 6, 2, 2);
  const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.wrapS = t.wrapT = THREE.RepeatWrapping; t.anisotropy = 8; return t;
}
// 依位置產生貼圖座標（機身用側面投影、機翼用平面投影）
function uvProject(g, a, b, scale) {
  const p = g.attributes.position, uv = []; const get = { x: i => p.getX(i), y: i => p.getY(i), z: i => p.getZ(i) };
  for (let i = 0; i < p.count; i++) uv.push(get[a](i) / scale, get[b](i) / scale);
  g.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2)); return g;
}

export function buildC119() {
  const g = new THREE.Group();
  const map = skinTex();
  const metal = new THREE.MeshStandardMaterial({ map, color: 0xe2e6ea, roughness: 0.38, metalness: 0.55, envMapIntensity: 1.8 });
  const trim = new THREE.MeshPhysicalMaterial({ color: 0xff6a13, roughness: 0.42, clearcoat: 0.6 });
  const black = new THREE.MeshStandardMaterial({ color: 0x17191c, roughness: 0.75 });
  const dark = new THREE.MeshStandardMaterial({ color: 0x2a2d31, roughness: 0.55, metalness: 0.4 });
  const steel = new THREE.MeshStandardMaterial({ color: 0xaab0b6, roughness: 0.3, metalness: 0.85 });
  const glass = new THREE.MeshStandardMaterial({ color: 0x0d1b28, roughness: 0.06, metalness: 0.9, envMapIntensity: 1.9, side: THREE.DoubleSide });
  const rubber = new THREE.MeshStandardMaterial({ color: 0x191919, roughness: 0.9 });
  const add = (geo, m, p = g) => { const k = new THREE.Mesh(geo, m); p.add(k); return k; };

  // ---- 機身：[z, 寬, 高, 中心 y, 方正度] ----
  const S = [
    [-0.655, 0.036, 0.040, -0.066, 2.0], [-0.645, 0.090, 0.092, -0.064, 2.1], [-0.615, 0.142, 0.146, -0.056, 2.3], [-0.570, 0.178, 0.196, -0.040, 2.7],
    [-0.510, 0.196, 0.228, -0.030, 3.3], [-0.430, 0.204, 0.236, -0.030, 4.0], [-0.200, 0.206, 0.238, -0.030, 4.4], [0.080, 0.206, 0.238, -0.030, 4.4],
    [0.190, 0.200, 0.234, -0.028, 4.0], [0.270, 0.168, 0.222, -0.022, 3.4], [0.340, 0.112, 0.200, -0.012, 2.9], [0.390, 0.052, 0.168, 0.000, 2.5], [0.408, 0.012, 0.130, 0.006, 2.2],
  ];
  const SS = smooth(S, 5);
  add(uvProject(loft(SS, 56), 'z', 'y', 0.62), metal);
  const band = (a, b, t0, t1, m, grow = 1.006) => add(loft(SS.filter(s => s[0] >= a - 1e-6 && s[0] <= b + 1e-6), 24, Math.PI * t0, Math.PI * t1, grow, false), m);
  // 抗眩光黑鼻頭上緣、駕駛艙玻璃（前風擋＋側窗＋下方觀察窗）
  band(-0.652, -0.604, 0.18, 0.82, black);
  { const n = add(new THREE.SphereGeometry(0.021, 20, 12), black); n.scale.z = 0.45; n.position.set(0, -0.0655, -0.6535); }
  band(-0.606, -0.545, 0.14, 0.86, glass, 1.012);
  band(-0.545, -0.500, 0.02, 0.24, glass, 1.008); band(-0.545, -0.500, 0.76, 0.98, glass, 1.008);
  band(-0.640, -0.612, 1.12, 1.34, glass, 1.01); band(-0.640, -0.612, 1.66, 1.88, glass, 1.01);
  // 玻璃框
  const ringAt = (z, t0, t1, gr) => { let i = 0; while (SS[i][0] < z) i++; const a = SS[i]; return [a, a.map((v, k) => k ? v : v + 0.004)].map(s => s) && add(loft([a, a.map((v, k) => k ? v : v + 0.0045)], 24, Math.PI * t0, Math.PI * t1, gr, false), metal); };
  ringAt(-0.606, 0.12, 0.88, 1.02); ringAt(-0.578, 0.12, 0.88, 1.018); ringAt(-0.548, 0, 1, 1.014); ringAt(-0.522, 0, 0.26, 1.012); ringAt(-0.522, 0.74, 1, 1.012);
  for (const t of [0.3, 0.42, 0.58, 0.7]) band(-0.606, -0.545, t - 0.008, t + 0.008, metal, 1.022);
  // 側面：圓窗、前登機門、貨艙門線、蛤殼門中縫
  const win = new THREE.CircleGeometry(0.0115, 20), rim = new THREE.RingGeometry(0.0115, 0.0145, 24);
  const lineM = new THREE.MeshBasicMaterial({ color: 0x33383e });
  for (const s of [-1, 1]) {
    for (let i = 0; i < 6; i++) { const z = -0.39 + i * 0.095; for (const [geo, m, o] of [[win, glass, 0.1042], [rim, steel, 0.1045]]) { const k = add(geo, m); k.position.set(s * o, 0.012, z); k.rotation.y = s * Math.PI / 2; } }
    const ln = (y0, z0, y1, z1) => g.add(rod([s * 0.1032, y0, z0], [s * 0.1032, y1, z1], 0.0009, lineM));
    ln(-0.12, -0.45, 0.04, -0.45); ln(-0.12, -0.405, 0.04, -0.405); ln(0.04, -0.45, 0.04, -0.405); ln(-0.12, -0.45, -0.12, -0.405);
    const dz = 0.185; g.add(rod([s * 0.1008, -0.135, dz], [s * 0.1008, 0.078, dz], 0.0011, lineM));
  }
  g.add(rod([0, -0.052, 0.4105], [0, 0.064, 0.4105], 0.0014, lineM));
  // 橘色識別帶（後機身）
  band(0.085, 0.125, 0, 2, trim, 1.004);

  // ---- 主翼 ----
  const W = [[0, 0.062, -0.26, 0.30, 0.17], [BX, 0.022, -0.26, 0.30, 0.17], [0.93, 0.0755, -0.2105, 0.165, 0.13], [0.975, 0.0795, -0.2, 0.135, 0.115], [0.993, 0.081, -0.178, 0.09, 0.09], [1.0, 0.0815, -0.155, 0.045, 0.06]];
  const H = 0.75, ail = {};
  for (const side of [1, -1]) {
    const w = new THREE.Group(); w.scale.x = side; g.add(w);
    const mk = (a, b, u0, u1, m) => add(uvProject(foil(cut(W, a, b), u0, u1), 'x', 'z', 0.55), m, w);
    mk(0, 0.93, 0, H, metal);
    mk(0.93, 1.0, 0, 1, trim);
    for (const [a, b] of [[0.105, 0.225], [0.303, 0.572]]) mk(a, b, H + 0.008, 1, metal); // 襟翼（固定）
    const A = hinged(cut(W, 0.58, 0.925), H, metal); w.add(A.base); ail[side > 0 ? 'R' : 'L'] = A.rot;
    // 除冰帶
    add(foil(cut(W, 0.33, 0.925).map(s => [s[0], s[1], s[2] - 0.0008, s[3], s[4] * 1.03]), 0, 0.035), black, w);
    const nl = add(new THREE.SphereGeometry(0.008, 12, 8), new THREE.MeshStandardMaterial({ color: side > 0 ? 0x22ff66 : 0xff2a2a, emissive: side > 0 ? 0x22ff66 : 0xff2a2a, emissiveIntensity: 1.6 }), w); nl.position.set(1.0, 0.083, -0.135);
  }

  // ---- 發動機艙＋尾桁 ----
  const N = [[-0.372, 0.104, 0.104, 0, 2], [-0.352, 0.122, 0.122, 0, 2], [-0.300, 0.128, 0.130, 0, 2], [-0.262, 0.124, 0.128, 0, 2], [-0.255, 0.114, 0.120, 0, 2.1], [-0.16, 0.112, 0.132, -0.004, 2.3], [-0.02, 0.102, 0.126, -0.002, 2.3], [0.14, 0.078, 0.096, 0.010, 2.2],
    [0.34, 0.060, 0.076, 0.022, 2.1], [0.60, 0.050, 0.066, 0.034, 2.1], [0.80, 0.040, 0.056, 0.042, 2.1], [0.905, 0.018, 0.030, 0.046, 2]];
  const props = [], discs = [], bladeSets = [], cooling = new THREE.CylinderGeometry(0.0085, 0.0085, 0.03, 8);
  const bg = bladeGeo(0.014, 0.1395, 0.178);
  const bladeM = new THREE.MeshPhysicalMaterial({ color: 0x1a1a1a, roughness: 0.4, clearcoat: 0.5 }), tipM = new THREE.MeshStandardMaterial({ color: 0xffc41f, roughness: 0.5 });
  for (const s of [-1, 1]) {
    const n = new THREE.Group(); n.position.x = s * BX; g.add(n);
    add(uvProject(loft(smooth(N, 4), 40), 'z', 'y', 0.5), metal, n);
    add(loft([[-0.374, 0.107, 0.107, 0, 2], [-0.35, 0.1255, 0.1255, 0, 2]], 40, 0, Math.PI * 2, 1, false), trim, n);
    // 進氣口內：雙排星型氣缸
    const face = add(new THREE.CircleGeometry(0.0525, 36), black, n); face.position.z = -0.3735; face.rotation.y = Math.PI;
    for (let i = 0; i < 9; i++) { const a = i / 9 * Math.PI * 2, c = add(cooling, dark, n); c.position.set(Math.cos(a) * 0.034, Math.sin(a) * 0.034, -0.376); c.rotation.z = a - Math.PI / 2; }
    const crank = add(new THREE.CylinderGeometry(0.014, 0.021, 0.05, 24), steel, n); crank.rotation.x = -Math.PI / 2; crank.position.z = -0.396;
    // 上方化油器進氣、下方滑油散熱器、排氣管、散熱魚鱗片縫
    const scoop = add(loft([[-0.335, 0.034, 0.014, 0.068, 3], [-0.30, 0.040, 0.024, 0.066, 3], [-0.16, 0.030, 0.012, 0.060, 3]], 20), metal, n);
    add(loft([[-0.330, 0.046, 0.016, -0.066, 3], [-0.29, 0.054, 0.032, -0.064, 3], [-0.14, 0.036, 0.012, -0.066, 3]], 20), metal, n);
    const lip = add(new THREE.PlaneGeometry(0.030, 0.010), black, n); lip.position.set(0, 0.068, -0.3355); lip.rotation.y = Math.PI;
    const lip2 = add(new THREE.PlaneGeometry(0.040, 0.011), black, n); lip2.position.set(0, -0.066, -0.3305); lip2.rotation.y = Math.PI;
    for (const k of [-1, 1]) n.add(rod([k * 0.052, -0.026, -0.252], [k * 0.060, -0.032, -0.205], 0.007, dark));
    // 螺旋槳
    const prop = new THREE.Group(); prop.position.set(0, 0, -0.425); n.add(prop); props.push(prop);
    const sp = add(new THREE.SphereGeometry(0.017, 20, 12, 0, Math.PI * 2, 0, Math.PI / 2), steel, prop); sp.scale.y = 1.5; sp.rotation.x = -Math.PI / 2;
    const blades = new THREE.Group(); prop.add(blades); bladeSets.push(blades);
    for (let i = 0; i < 4; i++) { const b = new THREE.Group(); b.rotation.z = i * Math.PI / 2; add(bg, bladeM, b).scale.y = 1; const t = add(new THREE.BoxGeometry(0.011, 0.013, 0.003), tipM, b); t.position.x = 0.133; blades.add(b); }
    const disc = add(new THREE.CircleGeometry(0.1395, 44), new THREE.MeshBasicMaterial({ color: 0x222222, transparent: true, opacity: 0, side: THREE.DoubleSide, depthWrite: false }), n); disc.position.z = -0.425; discs.push(disc);

    // ---- 主起落架（雙輪）----
    const wz = -0.085, wr = 0.037, wy = -0.22 + wr;
    n.add(rod([0, -0.05, wz - 0.01], [0, wy, wz], 0.0062, steel), rod([0, -0.05, wz + 0.075], [0, wy + 0.04, wz], 0.0035, steel), rod([-0.024, wy, wz], [0.024, wy, wz], 0.004, steel));
    for (const k of [-1, 1]) wheel(n, k * 0.0235, wy, wz, wr, 0.46);
    for (const k of [-1, 1]) { const d = add(new THREE.BoxGeometry(0.002, 0.052, 0.12), metal, n); d.position.set(k * 0.043, -0.083, wz + 0.02); d.rotation.z = k * 0.16; }
  }
  function wheel(p, x, y, z, r, wide) {
    const t = add(new THREE.TorusGeometry(r * 0.70, r * 0.30, 12, 30), rubber, p); t.rotation.y = Math.PI / 2; t.position.set(x, y, z); t.scale.z = wide * 2;
    const h = add(new THREE.CylinderGeometry(r * 0.56, r * 0.56, r * 0.46, 20), steel, p); h.rotation.z = Math.PI / 2; h.position.set(x, y, z);
  }
  // 鼻輪（雙輪）
  { const r = 0.026, y = -0.22 + r, z = -0.53; g.add(rod([0, -0.13, z - 0.012], [0, y, z], 0.0052, steel), rod([0, -0.13, z + 0.05], [0, y + 0.03, z], 0.003, steel), rod([-0.016, y, z], [0.016, y, z], 0.0035, steel)); for (const k of [-1, 1]) wheel(g, k * 0.0155, y, z, r, 0.46);
    for (const k of [-1, 1]) { const d = add(new THREE.BoxGeometry(0.002, 0.04, 0.09), metal); d.position.set(k * 0.032, -0.158, z + 0.012); d.rotation.z = k * 0.12; } }

  // ---- 垂直尾翼 ×2（含背鰭、腹鰭）----  以「翼站」畫後立起來
  const F = [[-0.085, 0, 0.735, 0.10, 0.10], [-0.055, 0, 0.700, 0.195, 0.11], [0.0, 0, 0.690, 0.225, 0.11], [0.12, 0, 0.722, 0.188, 0.11], [0.195, 0, 0.750, 0.150, 0.10], [0.218, 0, 0.768, 0.118, 0.09], [0.226, 0, 0.792, 0.07, 0.07]];
  const rud = [];
  for (const s of [-1, 1]) {
    const f = new THREE.Group(); f.position.set(s * BX, 0.042, 0); f.rotation.z = Math.PI / 2; g.add(f); // 局部 +X → 上
    const flat = a => a.map(r => [r[0], r[1], r[2], r[3], r[4]]);
    add(uvProject(foil(flat(cut(F, -0.085, 0.165)), 0, 0.66), 'x', 'z', 0.45), metal, f);
    add(foil(flat(cut(F, 0.165, 0.226)), 0, 0.66), trim, f);
    const R = hinged(cut(F, -0.052, 0.163), 0.66, metal); f.add(R.base); rud.push(R.rot);
    const Rt = hinged(cut(F, 0.165, 0.224), 0.66, trim); f.add(Rt.base); rud.push(Rt.rot);
    // 背鰭
    const dz = new THREE.Shape(); dz.moveTo(0, 0); dz.lineTo(0.22, 0.062); dz.lineTo(0.24, 0); dz.closePath();
    const dg = new THREE.ExtrudeGeometry(dz, { depth: 0.006, bevelEnabled: true, bevelThickness: 0.002, bevelSize: 0.002, bevelSegments: 1 }); dg.translate(0, 0, -0.003); dg.rotateY(-Math.PI / 2);
    const d = add(uvProject(dg, 'z', 'y', 0.45), metal); d.position.set(s * BX, 0.058, 0.49);
  }
  // ---- 水平尾翼（只在兩片垂尾之間）＋升降舵 ----
  const T = [[-BX + 0.008, 0.066, 0.715, 0.168, 0.11], [BX - 0.008, 0.066, 0.715, 0.168, 0.11]];
  add(uvProject(foil(T, 0, 0.66), 'x', 'z', 0.45), metal);
  add(foil(T.map(s => [s[0], s[1], s[2] - 0.0008, s[3], s[4] * 1.03]), 0, 0.04), black);
  const E = hinged(T.map((s, i) => [s[0] + (i ? -0.006 : 0.006), ...s.slice(1)]), 0.66, metal); g.add(E.base);

  // ---- 標誌、天線、燈 ----
  const reg = textTex('FLYING BOXCAR', '#1b2733', 1024, 128), name = textTex('ynfly_fpv', '#1b2733'), num = textTex('YN-119', '#ffffff', 512, 160);
  for (const s of [-1, 1]) {
    g.add(decal(reg, 0.30, 0.0375, new THREE.Matrix4().makeRotationY(s * Math.PI / 2).setPosition(s * 0.1046, 0.052, -0.20)));
    g.add(decal(name, 0.13, 0.0325, new THREE.Matrix4().makeRotationY(s * Math.PI / 2).setPosition(s * 0.1046, -0.052, -0.10)));
    for (const o of [-1, 1]) g.add(decal(textTex('119', '#1b2733', 256, 128), 0.085, 0.0425, new THREE.Matrix4().makeRotationY(o * Math.PI / 2).setPosition(s * BX + o * 0.0135, 0.128, 0.80)));
  }
  const wm = new THREE.Matrix4().makeRotationX(-Math.PI / 2).setPosition(0.60, 0.076, -0.12);
  const wr2 = decal(textTex('YN-119', '#1b2733', 512, 128), 0.26, 0.065, wm); wr2.rotation.z += 0; g.add(wr2);
  g.add(rod([0, 0.088, -0.36], [0, 0.125, -0.345], 0.0016, dark), rod([0, 0.12, -0.345], [-BX, 0.262, 0.83], 0.0006, dark), rod([0, 0.12, -0.345], [BX, 0.262, 0.83], 0.0006, dark));
  const dome = add(new THREE.SphereGeometry(0.014, 16, 10, 0, Math.PI * 2, 0, Math.PI / 2), glass); dome.position.set(0, 0.088, -0.43);
  const beacon = add(new THREE.SphereGeometry(0.007, 12, 8), new THREE.MeshStandardMaterial({ color: 0xff2020, emissive: 0xff2020, emissiveIntensity: 0 })); beacon.position.set(0, 0.092, -0.02);

  g.traverse(o => { if (o.isMesh && !o.material.transparent) { o.castShadow = true; o.receiveShadow = true; } });
  return {
    group: g, prop: props[0], disc: discs[0],
    update(ctrl, rpm, dt) {
      const k = 0.42;
      ail.R.rotation.x = -ctrl.ail * k; ail.L.rotation.x = ctrl.ail * k;
      E.rot.rotation.x = -ctrl.ele * k;
      for (const r of rud) r.rotation.x = ctrl.rud * k;
      for (const p of props) p.rotation.z -= rpm * dt;
      this.t = (this.t || 0) + dt; beacon.material.emissiveIntensity = (this.t % 1.2) < 0.12 ? 3 : 0;
      for (const d of discs) d.material.opacity = Math.min(0.26, Math.max(0, (rpm - 20) / 60));
      for (const b of bladeSets) b.visible = rpm < 45;
    },
  };
}
