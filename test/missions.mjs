// 用自動駕駛飛完考照科目與新手教學，確認新物理下都能完成：node test/missions.mjs
import * as THREE from 'three';
import { FlightModel, PLANES } from '../web/physics.js';
import { Examiner, ITEMS, PAT, C8, LINES } from '../web/exam.js';
import { Tutor, LESSONS } from '../web/tutorial.js';
import { terrainHeight } from '../web/terrain.js';
import { routeAssistCore } from '../web/assist.js';
const D = 180 / Math.PI, dt = 1 / 120, cl = (v, a, b) => Math.max(a, Math.min(b, v)), wrap = a => Math.atan2(Math.sin(a), Math.cos(a));
const sample = p => { const c = new THREE.CatmullRomCurve3(p.map(([x, z]) => new THREE.Vector3(x, 30, z)), true, 'centripetal'); return { pts: c.getSpacedPoints(600).slice(0, -1).map(v => [v.x, v.z]), len: c.getLength() }; };
const rc = 30, X = PAT.xFar, N = PAT.zN, Sz = PAT.zS;
const pattern = sample([[0, Sz - rc], [0, 0], [0, N + rc], [-rc * 0.3, N + rc * 0.3], [-rc, N], [X + rc, N], [X + rc * 0.3, N + rc * 0.3], [X, N + rc], [X, Sz - rc], [X + rc * 0.3, Sz - rc * 0.3], [X + rc, Sz], [-rc, Sz], [-rc * 0.3, Sz - rc * 0.3]]);
const e8 = [];
for (let i = 0; i < 24; i++) { const a = i / 24 * Math.PI * 2; e8.push([C8.x - C8.r * Math.sin(a), C8.z + C8.r - C8.r * Math.cos(a)]); }
for (let i = 0; i < 24; i++) { const a = i / 24 * Math.PI * 2; e8.push([C8.x - C8.r * Math.sin(a), C8.z - C8.r + C8.r * Math.cos(a)]); }
const eight = sample(e8);
let seed = 1; const rng = () => (seed = (seed * 16807) % 2147483647) / 2147483647;

function place(fm, o) {
  fm.reset(o.x ?? 0, o.z ?? 50, o.heading || 0);
  if (o.air) { fm.pos.set(o.x ?? 0, o.y ?? 45, o.z ?? 60); fm.vel.set(0, 0, -1).applyQuaternion(fm.q).multiplyScalar(fm.spec.vref * 1.05); fm.q.multiply(new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(1, 0, 0), fm.trim.pitch)); fm.onGround = false; fm.airTime = 5; fm.omega = 600; }
}
// 沿目標方向滑行／滑跑
const steer = (fm, want) => cl(wrap(fm.euler().y - want) * 2.5 + fm.w.y * 0.3, -1, 1);
const line = fm => cl(fm.pos.x * 0.06, -0.3, 0.3); // 朝北時修正回中線
// 模擬「人」的飛法：轉彎全靠航線輔助，高度與油門自己顧
function flyRoute(fm, inp, g, alt, o, RA) {
  inp.ail = inp.ele = inp.rud = 0;
  const climb = cl((alt - fm.pos.y) * 0.25, -3, 3) - fm.vel.y;
  inp.thr = cl(fm.trim.thr + (alt - fm.pos.y) * 0.04 + (fm.spec.vref - fm.airspeed) * 0.05, 0, 1);
  const e = fm.euler();
  routeAssistCore(fm, inp, g.pts, g.len, o, RA);
  if (!inp.stab) inp.ele += cl(climb * 0.06 + (fm.trim.pitch - e.x) * 0.5, -0.4, 0.4); else inp.ele += cl(climb * 0.09, -0.4, 0.4);
  inp.ele = cl(inp.ele, -1, 1);
}
function glideIn(fm, inp, ST, idle) {
  // 五邊進場：先沿航線，對正後下滑、拉平
  const e = fm.euler(), p = fm.pos;
  const aligned = p.x > -32 && p.z > 5 && Math.abs(wrap(e.y)) < 1.2;
  if (aligned) ST.final = true;
  const want = wrap(cl(p.x * 0.035, -0.5, 0.5) + fm.vel.x * 0.03);
  const des = cl(wrap(want - e.y) * 1.3, -0.6, 0.6);
  const bank = d => inp.stab ? -d / (50 / D) : cl((e.z - d) * 1.5 + -fm.w.z * -0.15, -1, 1);
  inp.ail = bank(des); inp.rud = fm.onGround ? steer(fm, line(fm)) : 0;
  const path = cl((p.z - 22) * 0.12, 0, 40);
  const vy = p.y < 2.2 ? -0.35 - p.y * 0.35 : cl((path - p.y) * 0.5 - 1.5, -3.6, 0);
  const er = vy - fm.vel.y;
  inp.ele = cl(er * 0.16 + (inp.stab ? 0 : (0.02 - e.x) * 0.5), -0.5, 0.75);
  inp.thr = idle || p.y < 1.2 ? 0 : cl(0.35 + (11.5 - fm.airspeed) * 0.15 + (path - p.y) * 0.03, 0, 0.8);
  if (fm.onGround) { inp.ele = 0.1; inp.thr = 0; if (ST.uturn) { const v = Math.hypot(fm.vel.x, fm.vel.z); if (v < 2.2) ST.slow = true; if (ST.slow) { inp.rud = -1; inp.thr = cl(0.28 + (1.6 - v) * 0.25, 0, 0.6); } } }
}
export function exam(stab, wind, gust, sd, log = true) {
  seed = sd; const fm = new FlightModel(PLANES.trainer, terrainHeight); fm.rng = rng; fm.wind.set(0, 0, wind); fm.gust = gust;
  const inp = { thr: 0, ail: 0, ele: 0, rud: 0, stab, rate: 1, assistStall: true, assistCoord: true, assistLvl: 1 };
  Math.random = rng; // 迫降指示時間也固定下來，結果可重現
  let rep = null, ST = {}, RA = {};
  const ui = { setup: (it, i, so) => { if (so) place(fm, so); ST = {}; RA = {}; }, phase() { }, hint() { }, toast() { }, itemDone() { }, report: r => { rep = r; } };
  const ex = new Examiner(ui); ex.start();
  for (let i = 0; i < 120 * 1500 && !rep; i++) {
    const it = ITEMS[ex.item], ph = ex.phase, e = fm.euler(), gs = Math.hypot(fm.vel.x, fm.vel.z); ST.t = (ST.t || 0) + dt;
    inp.ail = inp.ele = inp.rud = 0;
    const tax = v => cl(0.28 + (v - gs) * 0.25, 0, 0.7);
    if (it.id === 'pre' || it.id === 'post' || !it.phases) { }
    if (it.id === 'taxi') {
      if (ph === 0) { inp.thr = tax(2.5); inp.rud = steer(fm, line(fm)); }
      else if (ph === 1) { inp.thr = tax(1.6); inp.rud = -1; }
      else if (ph === 2) { inp.thr = tax(2.5); inp.rud = steer(fm, Math.PI - line(fm)); }
      else if (ph === 3) { inp.thr = tax(1.4); inp.rud = 1; }
      else inp.thr = 0;
    } else if (it.id === 'takeoff' || (it.id === 'emergency' && ph === 0)) {
      if (fm.onGround || fm.pos.y < 2) { inp.thr = 1; inp.rud = steer(fm, line(fm)); inp.ele = fm.airspeed > 8.5 ? 0.35 : 0; if (!stab) inp.ail = cl(e.z * 1.5, -1, 1); }
      else { flyRoute(fm, inp, pattern, 30, {}, RA); }
    } else if (it.id === 'pattern' || (it.id === 'emergency' && ph === 1)) flyRoute(fm, inp, pattern, 30, {}, RA);
    else if (it.id === 'eight') flyRoute(fm, inp, eight, 30, { eight: true }, RA);
    else if (it.id === 'landing' && ph === 4) inp.thr = 0;
    else if (it.id === 'landing' || it.id === 'emergency') {
      ST.uturn = it.id === 'landing' && ph === 3;
      const idle = it.id === 'emergency';
      const p = fm.pos;
      if (idle && ph >= 2) { // 怠速迫降：飛向最近的跑道段，靠近時轉正，逆順風皆可
        if (ST.dir == null) ST.dir = p.z > 20 ? 0 : Math.PI;      // 在南邊就朝北落，在北邊就朝南落
        const sgn = ST.dir ? 1 : -1, off = Math.abs(p.x), w0 = Math.atan2(p.x, -sgn * Math.max(6, off * 0.75)); // 斜切進跑道中心線
        const w = off < 3 ? ST.dir + sgn * -cl(p.x * 0.05, -0.2, 0.2) * -1 : w0;
        const lim = p.y < 3 ? 0.25 : 0.65, d = cl(wrap(w - e.y) * 1.2, -lim, lim);
        inp.ail = stab ? -d / (50 / D) : cl((e.z - d) * 1.5 - fm.w.z * 0.1, -1, 1); inp.thr = 0;
        const wantP = p.y < 2 ? 0.02 + (2 - p.y) * 0.05 : cl(-0.10 + (fm.airspeed - 11.5) * 0.06, -0.3, 0.1);
        inp.ele = stab ? cl((wantP - fm.trim.pitch) / (28 / D), -1, 1) : cl((wantP - e.x) * 1.4 - fm.w.x * 0.15 + 0.12 + Math.abs(e.z) * 0.2, -0.5, 0.8);
        if (fm.onGround) { inp.ele = 0; inp.ail = 0; inp.rud = steer(fm, ST.dir); }
      } else if (ST.final || (p.x > -32 && p.z > 5 && Math.abs(wrap(e.y)) < 1.2 && ph >= 1)) glideIn(fm, inp, ST, idle);
      else if (!idle && ph === 0 && p.x > -75 && !ST.joined) { // 剛飛完 8 字：先壓坡度往西轉離飛手
        flyRoute(fm, inp, pattern, 28, {}, {}); const d = cl(wrap(Math.PI / 2 - e.y) * 1.2, -0.75, 0.75);
        inp.ail = stab ? -d / (50 / D) : cl((e.z - d) * 1.5, -1, 1);
      } else { ST.joined = true; flyRoute(fm, inp, pattern, ph >= 1 ? 22 : 28, { descending: ph >= 1 }, RA); }
    }
    fm.step(dt, inp);
    if (ex.groundOnly) { const gy = terrainHeight(fm.pos.x, fm.pos.z) + fm.gearH; if (fm.pos.y > gy) { fm.pos.y = gy; if (fm.vel.y > 0) fm.vel.y = 0; } }
    if (fm.event) { ex.event(fm, fm.event); fm.event = null; }
    ex.update(dt, fm, inp);
  }
  if (log) console.log(`考照 ${stab ? '自穩' : '手動'} 風 ${wind} 陣風 ${gust * 100}%：` + (rep ? rep.map(r => `${r.code}${r.name} ${r.score ?? '-'}${r.pass ? '' : '✗(' + r.notes.join('/') + ')'}`).join('、') : `未完成 item ${ITEMS[ex.item].id} phase ${ex.phase} pos ${fm.pos.toArray().map(v => v.toFixed(0))} onG ${fm.onGround}`));
  return rep;
}
export function lessons(stab, wind, gust) {
  const out = [];
  for (const L of LESSONS) {
    seed = 7; const fm = new FlightModel(PLANES.trainer, terrainHeight); fm.rng = rng; fm.wind.set(0, 0, wind); fm.gust = gust;
    place(fm, L.setup); let res = null;
    const inp = { thr: L.setup.air ? (L.setup.thr >= 0.5 ? fm.trim.thr : L.setup.thr) : 0, ail: 0, ele: 0, rud: 0, stab, rate: 0.8, assistStall: true, assistCoord: true, assistLvl: 0.7 };
    const t = new Tutor({ step() { }, hint() { }, good() { }, complete() { res = '完成'; }, fail(m) { res = '失敗：' + m; } }); t.start(L); const ST = {}; let T = 0;
    for (; T < 150 && !res; T += dt) {
      const s = t.idx, e = fm.euler(); inp.ail = inp.ele = inp.rud = 0;
      if (L.id === 'thr') inp.thr = [0.9, 0, 0, 0.3, 0][s];
      if (L.id === 'rud') { inp.thr = s < 3 ? (Math.hypot(fm.vel.x, fm.vel.z) > 2.5 ? 0.2 : 0.4) : 0; inp.rud = [0, -0.6, 0.6, 0][s]; }
      if (L.id === 'ele') inp.ele = s === 0 ? 0.25 : s === 1 ? -0.25 : (stab ? 0 : cl((fm.trim.pitch - e.x) - fm.vel.y * 0.04, -0.4, 0.4));
      if (L.id === 'ele' && !stab) inp.ail = cl(e.z, -0.5, 0.5);
      if (L.id === 'ail') { const d = [-32, 0, 32, 0, 35, 0][s] / D; inp.ail = stab ? -d / (50 / D) * 0.8 : cl((e.z - d) * 1.2, -0.6, 0.6); inp.ele = s === 4 ? 0.2 : stab ? 0 : cl((fm.trim.pitch - e.x) * 0.6, -0.3, 0.3); }
      if (L.id === 'land') { glideIn(fm, inp, ST, false); if (s === 0) inp.thr = 0.05; }
      fm.step(dt, inp);
      if (L.groundOnly) { const gy = fm.gearH; if (fm.pos.y > gy) { fm.pos.y = gy; if (fm.vel.y > 0) fm.vel.y = 0; } }
      if (fm.crashed) res = '墜機 ' + fm.crashInfo;
      if (fm.event) { t.event(fm, fm.event); fm.event = null; }
      t.update(dt, fm, inp);
    }
    out.push(`${L.name}：${res ?? `逾時（第 ${t.idx + 1} 步，高度 ${fm.pos.y.toFixed(0)}）`} ${T.toFixed(0)}s`);
  }
  console.log(`教學 ${stab ? '自穩' : '手動'}：` + out.join('、'));
}
lessons(true, 2, 0.3); lessons(false, 2, 0.3);
for (const stab of [true, false]) for (const [w, g] of [[0, 0], [2, 0.3], [5, 0.6]]) exam(stab, w, g, 11);
