// 固定翼 RC 飛機物理模型 v2（六自由度剛體＋分段氣動力）
//
// 舊版是「搖桿 → 目標角速度」；這一版只算力與力矩，飛機怎麼轉完全由氣流決定。
// 做法參考兩個開源專案的原理，程式為重新撰寫，未複製其原始碼：
//   FlightGear／YASim：把機翼、尾翼切成許多小段，每段用自己的攻角、空速算升阻力
//   JSBSim：無刷馬達三常數模型、螺旋槳反扭力／P 因子／陀螺力矩、Dryden 亂流、彈簧阻尼起落架
//
// 機身座標：前方 = -Z，上方 = +Y，右方 = +X；角速度 w：x=俯仰（抬頭+）、y=偏航（左+）、z=滾轉（左+）
// pos 是模型原點（不是重心），重心在 spec.cg；vel 是重心速度
import { Vector3, Quaternion, Euler } from 'three';
import { DESIGNS, TUNED } from './designs.js';

const RHO = 1.225, G = 9.81, D2R = Math.PI / 180, NU = 1.48e-5, SUB = 4;
const clamp = (v, a, b) => v < a ? a : v > b ? b : v;
const smooth = (x, a, b) => { const t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); };

// 單位：m、kg、s；角度為度。wing.x / tail.x 等 z 座標為前緣位置
export const PLANES = {
  // 尺寸依 FMS Ranger 1220 公開規格：翼展 1220、長 947、翼面積 25.4 dm²、10x5 槳、3136-1200KV、3S、重心距前緣 50–60 mm
  // 轉動慣量、翼型係數、舵面角度為估計值，可用實飛資料校正
  trainer: {
    name: '練習機', mass: 1.1, span: 1.22, length: 0.95, detail: 'trainer', wingY: 0.12,
    vref: 14, dihedral: 3.0, color: 0xffc41f, accent: 0xd32f2f, highWing: true,
    cg: [0, 0.0, -0.095], inertia: [0.030, 0.049, 0.026],
    wing: { z: -0.15, y: 0.125, chord: 0.208, tip: 0.208, dih: 4.5, inc: 2.0, wash: 1.0, a0: -3.4, cm0: -0.06, stall: 12.5, cd0: 0.016 },
    ail: { from: 0.49, to: 0.86, tau: 0.40, max: 18, diff: 0.75 },
    tail: { z: 0.36, y: 0.052, span: 0.46, chord: 0.15, inc: 0, tau: 0.56, max: 23 },
    fin: { z: 0.355, y: 0.07, h: 0.165, chord: 0.165, tau: 0.50, max: 24 },
    fus: { cda: 0.0062, vol: 0.0062, side: [[-0.33, 0, 0.026], [-0.12, 0.02, 0.034], [0.09, 0.03, 0.024], [0.28, 0.045, 0.014]] },
    motor: { kv: 1200, R: 0.25, I0: 1.2, volt: 11.4, J: 7.5e-5 },
    prop: { D: 0.254, pitch: 0.127, z: -0.452, y: -0.006, down: 3, right: 1.5 },
    gear: { x: 0.135, z: -0.035, nz: -0.39, k: 800, c: 15 },
  },
  // 3D 特技機：全翼展大副翼、50° 舵角、推重比 2 以上。cf＝舵面佔弦長比例，有 cf 的舵面改用大舵角氣動力（jsb_builder.gd）
  sport: {
    name: '3D 特技機', mass: 1.1, span: 1.2, length: 1.15, aero3d: true, servo: 850, swirl: 0.35, ctl: [0.45, 0.4, 0.45],
    vref: 13, dihedral: 0.2, color: 0xf5f5f5, accent: 0x1565c0, highWing: false, wingY: -0.04,
    cg: [0, -0.005, -0.133], inertia: [0.040, 0.057, 0.022],
    wing: { z: -0.2255, y: -0.04, chord: 0.30, tip: 0.20, dih: 0.5, inc: 0, wash: 0, a0: 0, cm0: 0, stall: 14.5, cd0: 0.018 },
    ail: { from: 0.06, to: 1.0, tau: 0.70, cf: 0.36, max: 45, diff: 1 },
    tail: { z: 0.394, y: 0.02, span: 0.52, chord: 0.18, inc: 0, tau: 0.84, cf: 0.58, max: 50 },
    fin: { z: 0.374, y: -0.035, h: 0.30, chord: 0.215, tau: 0.90, cf: 0.68, max: 50 },
    fus: { cda: 0.0070, vol: 0.0075, side: [[-0.44, 0, 0.080], [-0.20, 0.01, 0.135], [0.06, 0.01, 0.070], [0.32, 0.01, 0.025]] },
    motor: { kv: 650, R: 0.065, I0: 1.2, volt: 14.8, J: 2.2e-4 },
    prop: { D: 0.330, pitch: 0.127, z: -0.595, y: 0, down: 0.5, right: 1.5 },
    gear: { x: 0.12, z: -0.1, nz: -0.46, k: 800, c: 15 },
  },
  glider: {
    name: '滑翔機', mass: 1.1, span: 2.0, length: 1.2,
    vref: 12, dihedral: 4.5, color: 0xffffff, accent: 0xff6d00, highWing: true, glider: true, wingY: 0.06,
    cg: [0, 0.0, -0.137], inertia: [0.040, 0.095, 0.070],
    wing: { z: -0.195, y: 0.08, chord: 0.18, tip: 0.145, dih: 4.5, inc: 2.0, wash: 1.5, a0: -3.6, cm0: -0.07, stall: 12.5, cd0: 0.012 },
    ail: { from: 0.40, to: 0.84, tau: 0.38, max: 18, diff: 0.6 },
    tail: { z: 0.432, y: 0.26, span: 0.38, chord: 0.15, inc: 0, tau: 0.56, max: 24 },
    fin: { z: 0.412, y: 0.036, h: 0.27, chord: 0.17, tau: 0.50, max: 24 },
    fus: { cda: 0.0020, vol: 0.0045, side: [[-0.42, 0, 0.024], [-0.16, 0, 0.030], [0.10, 0, 0.014], [0.34, 0, 0.010]] },
    motor: { kv: 1150, R: 0.27, I0: 1.0, volt: 11.4, J: 4.5e-5 },
    prop: { D: 0.229, pitch: 0.127, z: -0.6, y: 0, down: 3, right: 1.5, fold: true },
    gear: { x: 0.12, z: -0.05, nz: -0.48, k: 800, c: 15, skid: true },
  },
};
// C-119 飛行車廂 1/16.65（翼展 2 m）。外型比例依實機：翼展 33.3 m、長 26.4 m、翼面積 134.4 m²
// 重量、馬達、慣量為設計假設值，實機做好後可直接改這裡
PLANES.c119 = {
  name: 'C-119 運輸機', mass: 4.2, span: 2.0, length: 1.584, detail: 'c119', wingY: 0.05,
  vref: 16, dihedral: 3, color: 0xc9ced4, accent: 0xff7a1a, highWing: true, gearH: 0.22, noseZ: -0.655, tailZ: 0.92, eye: [0, 0.07, -0.66],
  cg: [0, -0.01, -0.172], inertia: [0.30, 0.52, 0.27],
  // sta：翼站 [x, y, 前緣 z, 弦長]，中翼下反、外翼上反＝倒海鷗翼
  wing: { z: -0.26, y: 0.06, chord: 0.30, tip: 0.15, dih: 3, inc: 2.0, wash: 2.0, a0: -2.8, cm0: -0.05, stall: 12.5, cd0: 0.014, sta: [[0, 0.065, -0.26, 0.30], [0.264, 0.025, -0.26, 0.30], [1.0, 0.085, -0.205, 0.15]] },
  ail: { from: 0.58, to: 0.95, tau: 0.42, max: 20, diff: 0.7 },
  tail: { z: 0.72, y: 0.055, span: 0.528, chord: 0.16, inc: 0, tau: 0.56, max: 24 },
  fin: { z: 0.70, y: -0.06, h: 0.31, chord: 0.19, tau: 0.50, max: 25, xs: [-0.264, 0.264] },
  fus: { cda: 0.0165, vol: 0.030, side: [[-0.52, -0.03, 0.060], [-0.22, -0.03, 0.075], [0.10, -0.03, 0.085], [0.45, 0.01, 0.045]] },
  motor: { kv: 750, R: 0.22, I0: 1.4, volt: 14.4, J: 2.4e-4 },
  prop: { D: 0.279, pitch: 0.178, z: -0.425, y: 0, down: 1, right: 0, k: 1.25, xs: [-0.264, 0.264] },
  gear: { x: 0.264, z: -0.085, nz: -0.53, k: 2600, c: 48 },
};
// 縮尺機：實機公尺 → 模型公尺，並由剖面估算機身阻力、側面積、慣量
export function deriveSpec(key, tuned = TUNED[key] || {}) {
  const d = DESIGNS[key], k = 1 / d.k, jet = d.cat === 'jet', zc = d.wing[0][2] + d.wing[0][3] * 0.5; // 模型原點
  const X = v => v * k, Z = v => (v - zc) * k, sta = a => a.map(([x, y, z, c, t]) => [X(x), X(y), Z(z), X(c), t]);
  const w = sta(d.wing), sw = d.swing, span = 2 * X(sw ? sw.sta.at(-1)[0] : d.wing.at(-1)[0]), len = X(d.len);
  const all = sw ? [...w, ...sta(sw.sta).slice(1)] : w;
  const S = 2 * all.slice(1).reduce((a, b, i) => a + (b[0] - all[i][0]) * (b[3] + all[i][3]) / 2, 0);
  // 機身：側面積分四段、體積、濕面積
  const side = []; let vol = 0, wet = 0;
  const chunk = [0, 1, 2, 3].map(() => [0, 0, 0]), z0 = d.fus[0][0], z1 = d.fus.at(-1)[0];
  for (let i = 0; i < d.fus.length - 1; i++) {
    const a = d.fus[i], b = d.fus[i + 1], L = X(b[0] - a[0]), ww = X((a[1] + b[1]) / 2), h = X((a[2] + b[2]) / 2), zm = (a[0] + b[0]) / 2;
    vol += L * ww * h * 0.82; wet += L * (ww + h) * 1.65;
    const c = chunk[Math.min(3, Math.floor((zm - z0) / (z1 - z0) * 4))]; c[0] += L * h; c[1] += L * h * Z(zm); c[2] += L * h * X((a[3] + b[3]) / 2);
  }
  for (const c of chunk) if (c[0]) side.push([c[1] / c[0], c[2] / c[0], c[0] * 0.8]);
  for (const p of d.pods || []) wet += p.x.length * X(p.sec.at(-1)[0] - p.sec[0][0]) * X(p.sec[1][1] + p.sec[1][2]) * 1.0;
  const m = d.mass, g = d.gear, cgz = tuned.cg ?? Z(d.wing[0][2] + d.wing[0][3] * 0.45);
  const vref = Math.round(Math.sqrt(2 * m * G / (RHO * S * (jet ? 0.36 : d.cat === 'cargo' ? 0.55 : 0.42))) * 2) / 2;
  const prop = d.eng && { D: X(d.eng.D), pitch: X(d.eng.D) * (d.eng.pd || 0.62), z: Z(d.eng.z), y: X(d.eng.y), down: 1, right: 1, k: d.eng.k, xs: (d.eng.xs || [0]).map(X) };
  const n = prop ? prop.xs.length : 1, T1 = m * G * (d.cat === 'cargo' ? 0.75 : 1.0) / n;
  let motor; // 依需要的靜推力反推馬達（3S／4S 典型內阻）
  if (prop) {
    const rps = Math.sqrt(T1 / (prop.k * 0.105 * RHO * prop.D ** 4)), Q = prop.k * 0.043 * RHO * prop.D ** 5 / 6.2832 * rps * rps, volt = 14.4, kv = rps * 60 / (volt * 0.74);
    const I = Q / (9.549 / kv) + 1.2; motor = { kv, R: (volt - rps * 60 / kv) / I, I0: 1.2, volt, J: 0.0035 * prop.D ** 2 * (0.6 + 12 * prop.D ** 2) };
  }
  const tl = d.tail && sta(d.tail), cn = d.canard && sta(d.canard), tz = tl ? tl[0][2] : Z(d.len);
  return {
    key, name: d.name, design: d, detail: 'scale', cat: d.cat, mass: m, span, length: len, S, vref, highWing: false, wingY: all.at(-1)[1],
    gearH: -X(g.y), noseZ: Z(0.05), tailZ: Z(d.len - 0.2), eye: [0, X(d.canopy ? d.canopy[2][3] + d.canopy[2][2] * 0.62 : 1.9), Z(d.canopy ? d.canopy[1][0] : 0.2) - 0.02], zc,
    cg: [0, 0, cgz], inertia: [m * (0.40 * len / 2) ** 2, m * ((0.40 * len / 2) ** 2 + (0.27 * span / 2) ** 2), m * (0.27 * span / 2) ** 2 + m * 0.0007],
    wing: { sta: w, z: w[0][2], y: w[0][1], chord: w[0][3], tip: all.at(-1)[3], dih: 0, inc: jet ? 0.5 : 1.5, wash: jet ? 0.5 : 2, a0: jet ? -0.6 : -2.2, cm0: jet ? -0.008 : -0.04, stall: jet ? 12 : 12.5, cd0: jet ? 0.011 : 0.013, dihEff: jet ? 3 : 0 },
    swing: sw && { px: X(sw.px), pz: Z(sw.pz), sta: sta(sw.sta), max: sw.max * D2R, v0: sw.v0, v1: sw.v1 },
    ail: { from: d.ail[0], to: d.ail[1], tau: 0.42, max: d.ailMax, diff: 0.85, em: d.elevon || 0 },
    tail: tl ? { sta: tl, z: tz, max: d.tailMax, tau: d.elev || 1, mov: !d.elev, ail: d.taileron || 0 } : { none: true, z: tz, max: d.elevon },
    canard: cn && { sta: cn, max: d.canardMax },
    fin: { sets: [...d.fins.map(f => ({ ...f, tau: 0.5 })), ...(d.strakes || []).map(f => ({ ...f, x: [f.x], tau: 0 }))].map(f => ({ x: f.x.map(X), cant: f.cant * D2R, y: X(f.y), tau: f.tau, sta: f.sta.map(([h, z, c]) => [X(h), Z(z), X(c)]) })), max: 25 },
    fus: { cda: 0.0062 * wet + (jet ? 0.0006 : 0.0015), vol, side },
    motor, prop: prop || { D: 0.07, z: Z(d.noz ? d.noz.z : 0), y: X(d.noz ? d.noz.y : 0), down: 0, right: 0, xs: (d.noz ? d.noz.x : [0]).map(X) },
    edf: jet && { T0: d.thrust / d.noz.x.length, Ve: d.ve || 62 }, retract: d.cat !== 'cargo',
    gear: { x: X(g.x), z: g.tw ? cgz - 0.085 * len : cgz + (d.cat === 'cargo' ? 0.045 : 0.05) * len, nz: Z(g.nz), ty: g.tw ? X(g.ty) : null, k: 700 * m, c: 13.5 * m },
    ctl: tuned.ctl,
  };
}
const station = (st, x) => { let i = 0; while (i < st.length - 2 && x > st[i + 1][0]) i++; const a = st[i], b = st[i + 1], t = (x - a[0]) / (b[0] - a[0]), m = k => a[k] + (b[k] - a[k]) * t; return { y: m(1), z: m(2), c: m(3), dih: Math.atan((b[1] - a[1]) / (b[0] - a[0])) }; };
for (const s of Object.values(PLANES)) if (!s.S) {
  const st = s.wing.sta;
  s.S = st ? 2 * st.slice(1).reduce((a, b, i) => a + (b[0] - st[i][0]) * (b[3] + st[i][3]) / 2, 0) : s.span * (s.wing.chord + s.wing.tip) / 2;
}

for (const k of Object.keys(DESIGNS)) PLANES[k] = deriveSpec(k);

// ---------- 建立氣動力分段 ----------
function buildStrips(s) {
  const out = [];
  const [gx, gy, gz] = s.cg;
  // n=法線、c=前向弦線、r=四分之一弦點相對重心
  const add = (o) => { o.r = [o.r[0] - gx, o.r[1] - gy, o.r[2] - gz]; o.sep = 1; o.al = 0; out.push(o); };
  const w = s.wing, N = w.sta ? 12 : 8, half = w.sta ? w.sta.at(-1)[0] : s.span / 2, AR = s.span * s.span / s.S;
  for (const side of [1, -1]) for (let i = 0; i < N; i++) {
    const eta = (i + 0.5) / N, x = eta * half, at = w.sta && station(w.sta, x), ch = at ? at.c : w.chord + (w.tip - w.chord) * eta;
    const G1 = (at ? at.dih + (w.dihEff || 0) * D2R : w.dih * D2R) * side, inc = (w.inc - w.wash * eta) * D2R;
    // 副翼涵蓋此段的比例
    const a = i / N, b = (i + 1) / N, cov = s.swing ? 0 : Math.max(0, Math.min(b, s.ail.to) - Math.max(a, s.ail.from)) / (b - a);
    const c = [0, Math.sin(inc), -Math.cos(inc)];
    const n = [-Math.sin(G1) * Math.cos(inc), Math.cos(G1) * Math.cos(inc), Math.sin(inc)];
    add({
      kind: 0, side, S: ch * half / N, ch, c, n, AR, kInd: 0.75 + 0.8 * eta ** 3,
      r: at ? [side * x, at.y, at.z + ch * 0.25] : [side * x, w.y + x * Math.tan(Math.abs(G1)), w.z + w.chord * 0.25],
      a0: w.a0 * D2R, cm0: w.cm0, stall: w.stall * D2R, cd0: w.cd0, tau: s.ail.tau * cov, em: s.ail.em || 0,
    });
  }
  // 通用翼面（水平尾、前翼、F-14 外翼）：依翼站切段
  const surf = (sta, nS, o, side, ar) => {
    const L = sta.at(-1)[0] - sta[0][0];
    for (let i = 0; i < nS; i++) {
      const eta = (i + 0.5) / nS, a = station(sta, sta[0][0] + eta * L), G1 = a.dih * side;
      add({ side, S: a.c * L / nS, ch: a.c, c: [0, 0, -1], n: [-Math.sin(G1), Math.cos(G1), 0], AR: ar, kInd: 1, a0: 0, cm0: 0, cd0: 0.012, stall: 12 * D2R, tau: 0, ...o(eta), r: [side * (sta[0][0] + eta * L), a.y, a.z + a.c * 0.25] });
    }
  };
  const arOf = sta => { let A = 0; for (let i = 1; i < sta.length; i++) A += (sta[i][0] - sta[i - 1][0]) * (sta[i][3] + sta[i - 1][3]); return 4 * sta.at(-1)[0] ** 2 / (A + 2 * sta[0][0] * sta[0][3]); };
  if (s.swing) for (const side of [1, -1]) surf(s.swing.sta, 7, eta => ({ kind: 0, a0: w.a0 * D2R, cm0: w.cm0, stall: w.stall * D2R, kInd: 0.8 + 0.5 * eta ** 3, swing: true, tau: eta > s.ail.from && eta < s.ail.to ? s.ail.tau : 0, em: 0 }), side, AR);
  for (const o of out) if (o.swing) o.r0 = o.r.slice();
  if (s.canard) for (const side of [1, -1]) surf(s.canard.sta, 3, () => ({ kind: 3, mov: true, tau: 1, stall: 13 * D2R }), side, arOf(s.canard.sta));
  const t = s.tail;
  if (t.sta) { for (const side of [1, -1]) surf(t.sta, 3, () => ({ kind: 1, mov: t.mov, tau: t.tau }), side, arOf(t.sta) * 1.1); }
  else if (!t.none) {
    const art = t.span / t.chord * 1.1;
    for (const side of [1, -1]) for (let i = 0; i < 2; i++) {
      const inc = t.inc * D2R;
      add({
        kind: 1, side, S: t.chord * t.span / 4, ch: t.chord, c: [0, Math.sin(inc), -Math.cos(inc)], n: [0, Math.cos(inc), Math.sin(inc)], AR: art, kInd: 1,
        r: [side * t.span / 2 * (i + 0.5) / 2, t.y, t.z + t.chord * 0.28], a0: 0, cm0: 0, stall: 12 * D2R, cd0: 0.018, tau: t.tau,
      });
    }
  }
  const f = s.fin;
  if (f.sets) for (const q of f.sets) for (const x0 of q.x) for (const sd of (x0 ? [1, -1] : [1])) {
    const H = q.sta.at(-1)[0], st = q.sta.map(a => [a[0], 0, a[1], a[2]]), cs = Math.cos(q.cant), sn = Math.sin(q.cant);
    const ar = H / (st.slice(1).reduce((a, b, i) => a + (b[0] - st[i][0]) * (b[3] + st[i][3]) / 2, 0) / H) * 1.6;
    for (let i = 0; i < 3; i++) { const a = station(st, H * (i + 0.5) / 3), u = H * (i + 0.5) / 3; add({ kind: 2, side: 0, S: a.c * H / 3, ch: a.c, c: [0, 0, -1], n: [cs * Math.sign(cs || 1), -sn * sd * Math.sign(cs || 1), 0], AR: ar, kInd: 1, r: [sd * (x0 + u * sn), q.y + u * cs, a.z + a.c * 0.28], a0: 0, cm0: 0, stall: 15 * D2R, cd0: 0.012, tau: q.tau }); }
  }
  else {
    const arf = f.h / f.chord * 1.6;
    for (const fx of f.xs || [0]) for (let i = 0; i < 2; i++) add({
      kind: 2, side: 0, S: f.chord * f.h / 2, ch: f.chord, c: [0, 0, -1], n: [1, 0, 0], AR: arf, kInd: 1,
      r: [fx, f.y + f.h * (i + 0.5) / 2, f.z + f.chord * 0.3], a0: 0, cm0: 0, stall: 15 * D2R, cd0: 0.018, tau: f.tau,
    });
  }
  for (const o of out) o.s = [o.c[1] * o.n[2] - o.c[2] * o.n[1], o.c[2] * o.n[0] - o.c[0] * o.n[2], o.c[0] * o.n[1] - o.c[1] * o.n[0]];
  return out;
}

const _q = new Quaternion(), _e = new Euler(), _v = new Vector3();

export class FlightModel {
  constructor(spec, terrainHeight) {
    this.spec = spec;
    this.h = terrainHeight;
    this.pos = new Vector3();
    this.vel = new Vector3();
    this.q = new Quaternion();
    this.w = new Vector3();
    this.wind = new Vector3();   // 10 m 高處的平均風
    this.gust = 0;               // 亂流強度 0~1
    this.gearH = spec.gearH ?? 0.14;
    this.rng = Math.random;
    this.strips = buildStrips(spec);
    this.sweep = 0; this.ar0 = spec.span * spec.span / spec.S; this.gearK = 1;
    const p = spec.prop, dn = p.down * D2R, rt = p.right * D2R;
    this.pAxis = [Math.sin(rt), -Math.sin(dn), -Math.cos(dn) * Math.cos(rt)];
    // 每具動力一組狀態（單發或多發共用同一套算法）
    this.eng = (p.xs || [0]).map(x => ({ r: [x - spec.cg[0], p.y - spec.cg[1], p.z - spec.cg[2]], om: 0, ok: true, vi: 0, Vf: 0, sw: 0 }));
    this.pA = Math.PI * p.D * p.D / 4;
    this.J0 = 1.22 * p.pitch / p.D;  // 零推力前進比
    this.F = [0, 0, 0]; this.M = [0, 0, 0];
    this.turb = { u: 0, v: 0, w: 0, p: 0 };
    this.trim = { ail: 0, ele: 0, rud: 0, pitch: 2 * D2R, thr: 0.5 };
    this.setupGear();
    this.surf = { ail: 0, ele: 0, rud: 0 };
    this.reset();
    this.solveTrim();
    this.reset();
  }

  // 平均轉速（畫面、聲音用）；設定時套用到所有動力
  get omega() { return this.eng.reduce((a, e) => a + e.om, 0) / this.eng.length; }
  set omega(v) { for (const e of this.eng) e.om = v; }

  setupGear() {
    const g = this.spec.gear, cg = this.spec.cg, W = this.spec.mass * G;
    const L = g.z - g.nz, nose = W * (g.z - cg[2]) / L, main = (W - nose) / 2;
    const mk = (x, z, load, steer) => ({ x: x - cg[0], z: z - cg[2], y: (steer && g.ty != null ? g.ty : -this.gearH) - load / g.k - cg[1], steer: steer * (g.ty != null ? -1 : 1), d: 0 });
    this.restPitch = g.ty != null ? Math.atan2(g.ty + this.gearH, g.nz - g.z) : 0;   // 後三點停放時機頭上仰
    this.restY = this.gearH * Math.cos(this.restPitch) - g.z * Math.sin(this.restPitch);
    this.wheels = [mk(g.x, g.z, main, 0), mk(-g.x, g.z, main, 0), mk(0, g.nz, nose, 1)];
    const s = this.spec;
    const wy = s.design ? s.wingY : s.wing.sta ? s.wing.sta.at(-1)[1] : (s.wing.y ?? 0) + Math.tan(Math.abs(s.wing.dih) * D2R) * s.span / 2 * 0.6;
    this.hard = [
      [s.span / 2, wy, s.design ? 0 : s.wing.z + 0.1, '翼尖觸地', 7], [-s.span / 2, wy, s.design ? 0 : s.wing.z + 0.1, '翼尖觸地', 7],
      [0, 0, s.noseZ ?? -s.length * 0.5, '機頭撞地', 2.5], [0, 0.02, s.tailZ ?? s.length * 0.5, '機尾撞地', 25], [0, s.design ? s.eye[1] : s.highWing ? 0.16 : 0.1, -0.05, '機背觸地', 0],
    ].map(p => ({ x: p[0] - cg[0], y: p[1] - cg[1], z: p[2] - cg[2], why: p[3], vmax: p[4] }));
  }

  reset(x = 0, z = 40, heading = 0) {
    this.pos.set(x, this.h(x, z) + this.restY, z);
    this.vel.set(0, 0, 0);
    this.q.setFromEuler(new Euler(this.restPitch, heading, 0, 'YXZ'));
    this.w.set(0, 0, 0);
    this.onGround = true;
    this.crashed = false;
    this.crashInfo = '';
    this.airTime = 0;
    this.event = null;
    this.alpha = 0; this.beta = 0; this.airspeed = 0; this.stalled = false; this.sepW = 0;
    this.sweep = 0; this.gearK = 1;
    this.omega = 0;             // 螺旋槳轉速 rad/s
    this.esc = 0; this.amps = 0; this.thrust = 0;
    this.epsCL = 0;             // 主翼升力係數（延遲後傳到尾翼的下洗）
    this.iP = this.iR = 0; this.stabActive = false;
    this.surf.ail = this.trim.ail; this.surf.ele = this.trim.ele; this.surf.rud = this.trim.rud;
    for (const s of this.strips) { s.sep = 1; s.al = 0; }
    this.turb.u = this.turb.v = this.turb.w = this.turb.p = 0;
  }

  // ---------- 風：地表風剪＋Dryden 低空亂流 ----------
  updateWind(dt, hgt, V) {
    const W = Math.hypot(this.wind.x, this.wind.z);
    const z0 = 0.03, shear = Math.log((clamp(hgt, 0, 120) + z0) / z0) / Math.log((10 + z0) / z0);
    const t = this.turb;
    if (W > 0.01 && this.gust > 0) {
      const ft = clamp(hgt, 1.5, 300) * 3.281, k = 0.177 + 0.000823 * ft;
      const sw = 0.22 * W * this.gust * Math.min(1, 0.35 + hgt / 8), su = sw / k ** 0.4;
      const Lw = clamp(hgt, 1.5, 300), Lu = Lw / k ** 1.2, Va = Math.max(V, W, 2);
      const rn = () => { let a = 0; for (let i = 0; i < 4; i++) a += this.rng(); return (a - 2) * 1.732; };
      const ou = (x, s, L) => { const a = Math.exp(-Va * dt / L); return x * a + s * Math.sqrt(1 - a * a) * rn(); };
      t.u = ou(t.u, su, Lu); t.v = ou(t.v, su, Lu); t.w = ou(t.w, sw, Lw);
      const b = this.spec.span;
      t.p = ou(t.p, 0.95 * sw / Math.cbrt(2 * Lw * b * b), 4 * b / Math.PI * 1.5);
    } else { t.u *= 0.98; t.v *= 0.98; t.w *= 0.98; t.p *= 0.98; }
    const ux = W > 0.01 ? this.wind.x / W : 0, uz = W > 0.01 ? this.wind.z / W : 1;
    const a = W * shear + t.u;
    this.air = [ux * a - uz * t.v, t.w, uz * a + ux * t.v];
  }

  // ---------- 動力 ----------
  // 螺旋槳氣動力：n=轉/秒、Va=軸向空速；回傳 [推力, 吸收扭力]
  propAero(n, Va) {
    const p = this.spec.prop, D = p.D, v = Math.max(0, Va) / (this.J0 * D);
    if (p.fold && n < 12) return [0, 0];
    const k = p.k ?? 1;                     // 葉片數修正
    let T = k * 0.105 * RHO * D ** 4 * (n * n - 0.35 * n * v - 0.65 * v * v);
    let Q = k * 0.043 * RHO * D ** 5 / (2 * Math.PI) * (n * n + 0.2 * n * v - 0.95 * v * v);
    if (T < 0) T *= 0.18;
    if (Q < 0) Q *= 0.3;
    return [T, Q];
  }
  motorTorque(thr, e) {
    const m = this.spec.motor, Kt = 60 / (2 * Math.PI * m.kv);
    let I = ((e.ok ? thr : 0) * m.volt - e.om * Kt) / m.R;
    if (I < 0) I = 0;                       // 電調無煞車、不回充
    e.I = thr > 0.01 ? I : 0;
    const fr = e.om > 1 ? m.I0 * Kt : 0;
    return I * Kt - fr;
  }

  // ---------- 所有氣動力＋動力（機身座標，對重心）----------
  // steady：分離、下洗、轉速取穩態值（配平用）
  aero(dt, thr, steady) {
    const F = this.F, M = this.M, w = this.w, sp = this.spec;
    F[0] = F[1] = F[2] = M[0] = M[1] = M[2] = 0;
    _q.copy(this.q).invert();
    _v.set(this.vel.x - this.air[0], this.vel.y - this.air[1], this.vel.z - this.air[2]).applyQuaternion(_q);
    const vx = _v.x, vy = _v.y, vz = _v.z, V = Math.hypot(vx, vy, vz);
    this.airspeed = V;
    this.alpha = V > 0.5 ? Math.atan2(-vy, -vz) : 0;
    this.beta = V > 0.5 ? Math.atan2(vx, Math.hypot(vy, vz)) : 0;
    const add = (fx, fy, fz, r) => {
      F[0] += fx; F[1] += fy; F[2] += fz;
      M[0] += r[1] * fz - r[2] * fy; M[1] += r[2] * fx - r[0] * fz; M[2] += r[0] * fy - r[1] * fx;
    };

    // --- 螺旋槳 ---
    const ax = this.pAxis, D = sp.prop.D, Va = vx * ax[0] + vy * ax[1] + vz * ax[2];
    const Vf = Math.max(0, Va), R = D / 2, Jp = sp.motor ? sp.motor.J : 0;
    this.thrust = this.amps = 0;
    const jet = sp.edf;
    for (const e of this.eng) {
      if (jet) { // 涵道風扇：推力 = 質量流率 ×（噴流速度 − 空速），轉速有慣性，沒有滑流吹到舵面
        if (steady) e.om = thr * 1500; else e.om += ((e.ok ? thr : 0) * 1500 - e.om) * Math.min(1, dt / 0.45);
        const n = e.om / 1500; let T = jet.T0 * (n * n - n * Vf / jet.Ve); if (T < 0) T *= 0.3;
        this.thrust += T; add(0, 0, -T, e.r);
        const hz = -2.2e-5 * e.om * 3; M[0] -= w.y * hz; M[1] += w.x * hz;
        continue;
      }
      if (steady) {
        let lo = 0, hi = 1500;
        for (let i = 0; i < 30; i++) { e.om = (lo + hi) / 2; if (this.motorTorque(thr, e) > this.propAero(e.om / 6.2832, Va)[1]) lo = e.om; else hi = e.om; }
      }
      const [T, Qa] = this.propAero(e.om / 6.2832, Va), Qm = this.motorTorque(thr, e);
      if (!steady) e.om = Math.max(0, e.om + (Qm - Qa) / Jp * dt);
      this.thrust += T; this.amps += e.I;
      add(T * ax[0], T * ax[1], T * ax[2], e.r);
      // 反扭力（機身往螺旋槳反方向滾＝左滾）
      M[0] -= Qm * ax[0]; M[1] -= Qm * ax[1]; M[2] -= Qm * ax[2];
      // 陀螺力矩 -w×h
      const hx = Jp * e.om * ax[0], hy = Jp * e.om * ax[1], hz = Jp * e.om * ax[2];
      M[0] -= w.y * hz - w.z * hy; M[1] -= w.z * hx - w.x * hz; M[2] -= w.x * hy - w.y * hx;
      // P 因子：正攻角時右側槳葉推力較大 → 機頭偏左
      if (T > 0 && V > 1) { const k = 0.35 * T * D / 2; M[1] += k * clamp(this.alpha, -0.6, 0.6); M[0] += k * clamp(this.beta, -0.6, 0.6); }
      // 滑流（動量理論）與旋流
      e.vi = T > 0 ? 0.5 * (-Vf + Math.sqrt(Vf * Vf + 2 * T / (RHO * this.pA))) : 0;
      e.sw = T > 0 ? 0.3 * 2 * Math.max(0, Qa) / (RHO * this.pA * Math.max(2, Vf + e.vi) * R * R) : 0;
    }

    // --- 地面效應 ---
    const hb = Math.max(0.05, (this.agl ?? 50) + sp.wing.y) / sp.span, g16 = (16 * hb) ** 2, ge = g16 / (1 + g16);
    const ARw = sp.span * sp.span / sp.S;
    const eps = 1.75 * this.epsCL / (Math.PI * ARw) * ge;   // 主翼下洗角
    const tp = this.turb.p;

    if (sp.swing) this.setSweep(steady ? 0 : dt, V);
    // --- 各翼段 ---
    let clSum = 0, sSum = 0, sepSum = 0;
    for (const s of this.strips) {
      const r = s.r;
      let ux = vx + w.y * r[2] - w.z * r[1], uy = vy + w.z * r[0] - w.x * r[2], uz = vz + w.x * r[1] - w.y * r[0];
      if (s.kind === 0) uy += tp * r[0];
      else if (s.kind === 1) uy += eps * Math.max(0, -vz);
      // 滑流
      for (const e of this.eng) if (e.vi > 0.05) {
        const vi = e.vi, dz = r[2] - e.r[2], dy = r[1] - e.r[1], dx = r[0] - e.r[0];
        const rad = Math.hypot(dx, dy), k = 1 + dz / Math.sqrt(dz * dz + R * R), Rs = R * Math.sqrt((Vf + vi) / (Vf + k * vi)) + 0.06 * dz;
        const wt = 1 - smooth(rad, Rs * 0.75, Rs * 1.3);
        if (wt > 0) {
          uz -= k * vi * wt * 0.9;
          const sw = e.sw * wt;         // 氣流隨槳旋轉（從後看順時針）
          ux -= sw * dy; uy += sw * dx;
        }
      }
      const c = s.c, n = s.n;
      const vc = ux * c[0] + uy * c[1] + uz * c[2], vn = ux * n[0] + uy * n[1] + uz * n[2];
      const V2 = vc * vc + vn * vn;
      if (V2 < 0.01) continue;
      const Vs = Math.sqrt(V2), af = Math.atan2(-vn, vc);
      let al = af;
      let de = 0;
      if (s.kind === 0) { const a = -s.side * this.surf.ail; de = (a * (a > 0 ? sp.ail.diff : 1) * sp.ail.max - s.em * this.surf.ele) * D2R; }
      else if (s.kind === 1) de = (-this.surf.ele * sp.tail.max - s.side * this.surf.ail * (sp.tail.ail || 0)) * D2R;
      else if (s.kind === 2) de = -this.surf.rud * sp.fin.max * D2R;
      else de = this.surf.ele * sp.canard.max * D2R;
      if (s.mov) { al += de; de = 0; }                 // 全動翼面：整片轉動
      const Re = Vs * s.ch / NU, reK = clamp(Math.log(Re / 130000), -1.2, 0.8);
      const ind = s.kInd / (Math.PI * 0.9 * s.AR) * (s.kind === 0 ? ge : 1);
      const a2 = 5.7, sl = a2 / (1 + a2 * ind);
      const aa = al - s.a0 + s.tau * de;               // 距零升力角
      const CLa = sl * aa, ae = al - CLa * ind;        // 有效攻角
      // 流場分離（Kirchhoff 模型，含時間延遲 → 動態失速與遲滯）
      const st = s.stall + 2.2 * D2R * reK - 0.25 * s.tau * de * Math.sign(al), sn = s.stall + s.a0 + s.a0 * 0.2;
      const tc = s.ch / Math.max(3, Vs);
      const aD = steady ? ae : ae - 2.5 * tc * clamp((al - s.al) / Math.max(dt, 1e-4), -15, 15);
      const x0 = 1 / (1 + Math.exp(((aD >= 0 ? aD - st : -aD - sn)) / (1.5 * D2R)));
      if (steady) s.sep = x0; else s.sep += (x0 - s.sep) * Math.min(1, dt / (4 * tc));
      s.al = al;
      const x = s.sep, kf = (1 + Math.sqrt(x)) / 2;
      const pl = smooth(Math.abs(ae), st + 2 * D2R, st + 14 * D2R), sa = Math.sin(al), ca = Math.cos(al), sf = Math.sin(af), cf = Math.cos(af);
      const eff = Math.max(0.3, x);
      const CL = CLa * kf * kf * (1 - pl) + (1.05 * Math.sin(2 * al) + 0.5 * s.tau * de * eff) * pl;
      const CD = s.cd0 * Math.exp(-0.35 * reK) + 0.008 * CL * CL + CL * CL * ind * (1 - pl) + 0.012 * Math.abs(de) + (1 - x) * (0.03 + 1.8 * sa * sa);
      const CN = CL * ca + CD * sa;
      const Cm = (s.cm0 - 0.55 * s.tau * de) * x * (1 - pl) - (1 - x) * 0.2 * CN;
      const q = 0.5 * RHO * V2 * s.S, L = q * CL, Dg = q * CD;
      // 升力方向 = n cosα + c sinα；阻力方向 = -(c cosα - n sinα)
      const fn = L * cf + Dg * sf, fc = L * sf - Dg * cf;
      add(n[0] * fn + c[0] * fc, n[1] * fn + c[1] * fc, n[2] * fn + c[2] * fc, r);
      const m = q * s.ch * Cm;
      M[0] += m * s.s[0]; M[1] += m * s.s[1]; M[2] += m * s.s[2];
      if (s.kind === 0) { clSum += CL * s.S; sSum += s.S; sepSum += (1 - x) * s.S; }
    }
    const CLw = clSum / (sSum || 1);
    this.CL = CLw; this.sepW = sepSum / (sSum || 1);
    if (steady) this.epsCL = CLw;
    else this.epsCL += (CLw - this.epsCL) * Math.min(1, dt * Math.max(2, V) / Math.max(0.2, sp.tail.z - sp.wing.z));

    // --- 機身：正面阻力、側向橫流、Munk 不穩定力矩 ---
    const qb = 0.5 * RHO * V;
    const cda = sp.fus.cda + (sp.retract ? 0.0022 * this.gearK : 0);
    add(-qb * cda * vx, -qb * cda * vy, -qb * cda * vz, [0, 0.0, 0]);
    for (const [z, y, A] of sp.fus.side) {
      const r = [0, y - sp.cg[1], z - sp.cg[2]];
      const ux = vx + w.y * r[2] - w.z * r[1], uy = vy - w.x * r[2];
      const k = 0.5 * RHO * A;
      add(-k * ux * (0.9 * Math.abs(ux) + 0.25 * V), -k * 0.8 * uy * (0.9 * Math.abs(uy) + 0.2 * V), 0, r);
    }
    const mk = RHO * sp.fus.vol * 0.7 * -vz;
    M[1] -= mk * vx; M[0] -= mk * vy;
  }

  // F-14：依空速自動收放外翼（20° → 66°），壓力中心跟著後移
  setSweep(dt, V) {
    const w = this.spec.swing, want = smooth(V / this.spec.vref, w.v0, w.v1) * w.max;
    this.sweep = dt ? this.sweep + clamp(want - this.sweep, -0.5 * dt, 0.5 * dt) : 0;
    const c = Math.cos(this.sweep), s = Math.sin(this.sweep), px = w.px, pz = w.pz - this.spec.cg[2];
    for (const o of this.strips) if (o.swing) { const x = Math.abs(o.r0[0]) - px, z = o.r0[2] - pz; o.r[0] = o.side * (px + x * c - z * s); o.r[2] = pz + (x * s + z * c) * 1; o.AR = this.ar0 * (0.45 + 0.55 * c); }
  }

  // ---------- 配平：求平飛時的攻角、油門與三舵微調 ----------
  solveTrim() {
    const V = this.spec.vref, sp = this.spec, W = sp.mass * G;
    this.air = [0, 0, 0]; this.agl = 50; this.w.set(0, 0, 0);
    const x = [4 * D2R, 0.5, 0, 0, 0, 0]; // 攻角、油門、升降、副翼、方向舵、坡度
    const ev = y => {
      this.q.setFromEuler(_e.set(y[0], 0, y[5], 'YXZ'));
      this.vel.set(0, 0, -V);
      this.surf.ele = y[2]; this.surf.ail = y[3]; this.surf.rud = y[4];
      for (let i = 0; i < 6; i++) this.aero(0, y[1], true);
      const f = _v.set(...this.F).applyQuaternion(this.q);
      return [f.x / W, (f.y - W) / W, f.z / W, this.M[0] * 5, this.M[1] * 5, this.M[2] * 5];
    };
    let f = ev(x);
    for (let it = 0; it < 40; it++) {
      const A = f.map(v => [0, 0, 0, 0, 0, 0, -v]);
      for (let j = 0; j < 6; j++) { const y = x.slice(); y[j] += 1e-3; const g = ev(y); for (let i = 0; i < 6; i++) A[i][j] = (g[i] - f[i]) / 1e-3; }
      for (let i = 0; i < 6; i++) { // 高斯消去
        let p = i; for (let k = i + 1; k < 6; k++) if (Math.abs(A[k][i]) > Math.abs(A[p][i])) p = k;
        [A[i], A[p]] = [A[p], A[i]]; if (Math.abs(A[i][i]) < 1e-9) A[i][i] = 1e-9;
        for (let k = 0; k < 6; k++) if (k !== i) { const m = A[k][i] / A[i][i]; for (let l = i; l < 7; l++) A[k][l] -= m * A[i][l]; }
      }
      for (let i = 0; i < 6; i++) x[i] += clamp(A[i][6] / A[i][i], -0.1, 0.1) * 0.8;
      x[1] = clamp(x[1], 0, 1);
      f = ev(x);
    }
    this.trimErr = Math.max(...f.map(Math.abs));
    this.trim = { pitch: x[0], thr: x[1], ele: x[2], ail: x[3], rud: x[4] };
  }

  // ---------- 自穩／輔助 → 舵面指令（-1..1，含微調）----------
  control(dt, ctrl) {
    const s = this.spec, lvl = ctrl.assistLvl ?? 1;
    let ail = ctrl.ail, ele = ctrl.ele, rud = ctrl.rud;
    const on = !!ctrl.stab && !this.onGround, K = s.ctl || [1, 1, 1];
    if (on && !this.stabActive) this.iP = this.iR = 0;
    this.stabActive = on;
    if (on) {
      // 水平自穩：像飛控一樣由姿態誤差 → 目標角速度 → 打舵，舵面力量仍受空速限制
      const e = _e.setFromQuaternion(this.q, 'YXZ'), rt = Math.max(0.3, ctrl.rate || 1);
      const desB = clamp(-ctrl.ail / rt, -1, 1) * 50 * D2R, desP = this.trim.pitch + clamp(ctrl.ele / rt, -1, 1) * 28 * D2R;
      const V = Math.max(6, this.airspeed), sc = clamp((s.vref / V) ** 2, 0.4, 2.2);
      const psi = G * Math.tan(clamp(e.z, -1, 1)) / V;   // 協調轉彎所需偏航率
      const wz = clamp((desB - e.z) * 4.5, -2.4, 2.4), wx = clamp((desP - e.x) * 3, -1.4, 1.4) + psi * Math.sin(e.z);
      const ez = wz - this.w.z, ex = wx - this.w.x;
      this.iR = clamp(this.iR + ez * dt * 0.5, -0.25, 0.25); this.iP = clamp(this.iP + ex * dt * 1.2, -0.6, 0.6);
      ail = clamp(-(ez * 0.28 + this.iR) * sc * K[2], -1, 1);
      ele = clamp((ex * 0.38 + this.iP) * sc * K[0], -1, 1);
      rud = clamp(ctrl.rud + (this.w.y - psi * Math.cos(e.z)) * 0.18 * sc * K[1] + this.beta * 0.8 * K[1], -1, 1);
    }
    if (ctrl.assistStall && !this.onGround) {
      const m = this.alpha - 0.78 * (s.wing.stall + 2 + (s.edf ? 5 : 0)) * D2R;
      if (m > 0) ele -= clamp(m * 9, 0, 1.4) * lvl;
    }
    if (ctrl.assistCoord && !this.onGround) rud += clamp(this.beta * 2.2, -0.6, 0.6) * lvl;
    const t = this.trim;
    // 伺服機：60°/0.13 s，行程有限
    const mv = (k, cmd, max) => { const st = 460 / max * dt, d = clamp(cmd, -1.15, 1.15) - this.surf[k]; this.surf[k] += clamp(d, -st, st); };
    mv('ail', ail + t.ail, s.ail.max); mv('ele', ele + t.ele, s.tail.max); mv('rud', rud + t.rud, s.fin.max);
  }

  // ctrl: {thr 0..1, ail -1..1 (右=+), ele -1..1 (拉=+ 抬頭), rud -1..1 (右=+)}
  step(dt, ctrl) {
    if (this.crashed) return;
    const cg = this.spec.cg;
    // 模型原點 → 重心
    _v.set(cg[0], cg[1], cg[2]).applyQuaternion(this.q);
    this.cgp = this.cgp || new Vector3();
    this.cgp.copy(this.pos).add(_v);
    this.agl = this.pos.y - this.h(this.pos.x, this.pos.z);
    this.updateWind(dt, this.agl, this.airspeed);
    this.touch = false;
    if (this.spec.retract) { const dn = this.agl < (this.vel.y > 0.5 ? 4 : 12) || this.onGround; this.gearK = clamp(this.gearK + (dn ? 1 : -1) * dt / 1.2, 0, 1); }
    const wasAir = !this.onGround, air0 = this.airTime;
    const sub = dt / SUB;
    for (let i = 0; i < SUB && !this.crashed; i++) this.sub(sub, ctrl);
    _v.set(cg[0], cg[1], cg[2]).applyQuaternion(this.q);
    this.pos.copy(this.cgp).sub(_v);
    if (this.crashed) return;
    if (this.touch) {
      if (wasAir && air0 > 3) {
        const vy = this.tdVy;
        this.event = { type: 'landing', text: vy < 1.5 ? '完美降落！' : '安全降落', score: Math.hypot(this.vel.x, this.vel.z), vy };
      }
      this.airTime = 0;
    } else this.airTime += dt;
    this.onGround = this.touch;
    this.stalled = this.sepW > 0.28 && this.airspeed > 2 && !this.onGround;
  }

  sub(dt, ctrl) {
    const s = this.spec, w = this.w, I = s.inertia;
    this.control(dt, ctrl);
    this.esc += (ctrl.thr - this.esc) * Math.min(1, dt / 0.06);   // 電調緩啟動
    this.aero(dt, this.esc, false);
    const f = _v.set(this.F[0], this.F[1], this.F[2]).applyQuaternion(this.q);
    let fx = f.x, fy = f.y - s.mass * G, fz = f.z;
    const m = this.M;
    let mx = m[0], my = m[1], mz = m[2];

    // ---- 接地：三輪避震＋輪胎摩擦，其餘硬點 ----
    const low = this.cgp.y - this.h(this.cgp.x, this.cgp.z) < s.span;
    if (low) {
      const R = (x, y, z) => new Vector3(x, y, z).applyQuaternion(this.q);
      const iq = this.q.clone().invert();
      const ww = new Vector3().copy(w).applyQuaternion(this.q);
      const push = (r, Fx, Fy, Fz) => {
        fx += Fx; fy += Fy; fz += Fz;
        const t = new Vector3(r.y * Fz - r.z * Fy, r.z * Fx - r.x * Fz, r.x * Fy - r.y * Fx).applyQuaternion(iq);
        mx += t.x; my += t.y; mz += t.z;
      };
      const g = s.gear, spd = Math.hypot(this.vel.x, this.vel.z);
      for (const h of this.wheels) {
        const r = R(h.x, h.y, h.z), px = this.cgp.x + r.x, pz = this.cgp.z + r.z;
        const d = this.h(px, pz) - (this.cgp.y + r.y);
        if (d <= 0) continue;
        const ux = this.vel.x + ww.y * r.z - ww.z * r.y, uy = this.vel.y + ww.z * r.x - ww.x * r.z, uz = this.vel.z + ww.x * r.y - ww.y * r.x;
        if (!this.touch && !this.onGround) this.tdVy = Math.max(0, -uy);
        this.touch = true;
        if (uy < -5) return this.crash('落地太重 (' + (-uy).toFixed(1) + ' m/s)');
        const N = clamp(g.k * d * (1 + d * 12) - g.c * uy, 0, 145 * s.mass);
        // 輪子方向（鼻輪隨方向舵轉，速度越快有效轉向越小）
        const st = h.steer ? -h.steer * (this.surf.rud - this.trim.rud) * 26 * D2R / (1 + (spd / 4) ** 2) : 0;
        const a = R(-Math.sin(st), 0, -Math.cos(st)); a.y = 0; a.normalize();
        const vf = ux * a.x + uz * a.z, sx = -a.z, sz = a.x, vs = ux * sx + uz * sz;
        const Fs = -0.7 * N * Math.tanh(vs / 0.25), cr = g.skid ? 0.09 : s.edf && ctrl.thr < 0.03 ? 0.2 : 0.065; // 噴射機收油門自動煞車
        const Ff = -cr * N * Math.tanh(vf / 0.08);
        push(r, Fs * sx + Ff * a.x, N, Fs * sz + Ff * a.z);
      }
      for (const h of this.hard) {
        const r = R(h.x, h.y, h.z), d = this.h(this.cgp.x + r.x, this.cgp.z + r.z) - (this.cgp.y + r.y);
        if (d <= 0) continue;
        const ux = this.vel.x + ww.y * r.z - ww.z * r.y, uy = this.vel.y + ww.z * r.x - ww.x * r.z, uz = this.vel.z + ww.x * r.y - ww.y * r.x;
        const vh = Math.hypot(ux, uz);
        if (uy < -2.5 || vh > h.vmax) return this.crash(h.why);
        this.touch = true;
        const mk = s.mass / 1.1, N = clamp((900 * d - 14 * uy) * mk, 0, 80 * mk), k = -0.45 * N / Math.max(vh, 0.3);
        push(r, k * ux, N, k * uz);
      }
    }

    // ---- 六自由度積分（含慣性耦合）----
    w.x += (mx - (I[2] - I[1]) * w.y * w.z) / I[0] * dt;
    w.y += (my - (I[0] - I[2]) * w.z * w.x) / I[1] * dt;
    w.z += (mz - (I[1] - I[0]) * w.x * w.y) / I[2] * dt;
    w.x = clamp(w.x, -25, 25); w.y = clamp(w.y, -25, 25); w.z = clamp(w.z, -25, 25);
    this.vel.x += fx / s.mass * dt; this.vel.y += fy / s.mass * dt; this.vel.z += fz / s.mass * dt;
    this.cgp.addScaledVector(this.vel, dt);
    const wl = w.length();
    if (wl > 1e-6) this.q.multiply(_q.setFromAxisAngle(_v.copy(w).divideScalar(wl), wl * dt)).normalize();
  }

  crash(why) {
    this.crashed = true;
    this.crashInfo = why;
    this.event = { type: 'crash', text: why };
    this.vel.set(0, 0, 0);
    this.w.set(0, 0, 0);
    this.airspeed = 0; this.stalled = false; this.omega = 0;
  }

  euler() { return new Euler().setFromQuaternion(this.q, 'YXZ'); }
}
