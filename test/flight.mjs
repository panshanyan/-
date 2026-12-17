// 飛行測試：node test/flight.mjs  —  檢查新物理核心的基本飛行特性
import { FlightModel, PLANES } from '../web/physics.js';
const D = 180 / Math.PI, flat = () => 0, dt = 1 / 120;
const C = o => ({ thr: 0, ail: 0, ele: 0, rud: 0, stab: false, rate: 1, ...o });
const air = (k, V, y = 100) => { const m = new FlightModel(PLANES[k], flat); m.reset(0, 0, 0); m.pos.y = y; m.onGround = false; m.airTime = 5; m.q.setFromAxisAngle({ x: 1, y: 0, z: 0 }, m.trim.pitch); m.vel.set(0, 0, -(V ?? m.spec.vref)); m.omega = 600; return m; };
const run = (m, T, f) => { for (let i = 0; i < T / dt && !m.crashed; i++) { m.step(dt, C(f(i * dt, m))); } return m; };
const f1 = x => x.toFixed(1);
const only = process.argv.slice(2);
for (const k of Object.keys(PLANES)) {
  if (only.length && !only.includes(k)) continue;
  let m = air(k); const t = m.trim;
  console.log(`\n== ${PLANES[k].name}  配平殘差 ${m.trimErr.toExponential(1)}  平飛 ${m.spec.vref} m/s：油門 ${(t.thr * 100).toFixed(0)}%、俯仰 ${f1(t.pitch * D)}°、升降 ${t.ele.toFixed(2)}、副翼 ${t.ail.toFixed(2)}、方向 ${t.rud.toFixed(2)}`);
  { const h = new FlightModel(PLANES[k], flat); h.vel.set(0, 0, 0); h.air = [0, 0, 0]; h.aero(0, 1, true); console.log(`靜推力 ${f1(h.thrust)} N（推重比 ${(h.thrust / h.spec.mass / 9.81).toFixed(2)}）、${(h.omega * 9.549).toFixed(0)} rpm、${f1(h.amps)} A`); }
  m = air(k); run(m, 20, () => ({ thr: t.thr })); let e = m.euler();
  console.log(`放手 20 秒：高度 ${f1(m.pos.y)}、空速 ${f1(m.airspeed)}、坡度 ${f1(e.z * D)}°、俯仰 ${f1(e.x * D)}°`);
  m = air(k); let b0 = 0; run(m, 0.6, () => ({ thr: t.thr, ail: 0.6 })); b0 = m.euler().z * D; run(m, 12, () => ({ thr: t.thr })); console.log(`壓坡度後放手：${f1(b0)}° → 12 秒後 ${f1(m.euler().z * D)}°`);
  m = air(k); let mx = 0, yawAdv = 0; run(m, 1.2, (s, q) => { mx = Math.max(mx, Math.abs(q.w.z)); if (s < 0.15) yawAdv = q.w.y * D; return { thr: t.thr, ail: 1 }; }); console.log(`全副翼滾轉率 ${f1(mx * D)}°/s；剛壓右副翼時機頭偏航 ${f1(yawAdv)}°/s（+ 為往左＝反向偏航）`);
  m = air(k); run(m, 25, () => ({ thr: 1, stab: true })); console.log(`全油門自穩：空速 ${f1(m.airspeed)} m/s、爬升 ${f1(m.vel.y)} m/s`);
  m = air(k, null, 400); run(m, 25, () => ({ thr: 0 })); { const y = m.pos.y; run(m, 10, () => ({ thr: 0 })); console.log(`關油門滑翔：空速 ${f1(m.airspeed)}、下沉 ${f1((y - m.pos.y) / 10)} m/s、滑翔比 ${f1(m.airspeed / ((y - m.pos.y) / 10))}`); }
  m = air(k, null, 300); let vs = 99, al = 0, drop = 0, rolled = 0; run(m, 20, (s, q) => { if (q.stalled && vs === 99) { vs = q.airspeed; al = q.alpha * D; } if (vs < 99) rolled = Math.max(rolled, Math.abs(q.euler().z) * D); return { thr: 0, ele: Math.min(1, s * 0.12) }; }); console.log(`慢慢拉桿失速：${vs === 99 ? '未失速' : `${f1(vs)} m/s、攻角 ${f1(al)}°、之後最大坡度 ${f1(rolled)}°`}`);
  m = air(k, null, 300); run(m, 8, (s) => ({ thr: s < 1 ? 0.2 : 0, ele: Math.min(1, s * 0.5), rud: s > 2 ? 1 : 0, ail: s > 2 ? -0.3 : 0 })); console.log(`拉到底＋滿方向舵：偏航 ${f1(m.w.clone().applyQuaternion(m.q).y * D)}°/s、下降 ${f1(-m.vel.y)} m/s、攻角 ${f1(m.alpha * D)}°`);
  run(m, 5, () => ({ thr: 0, ele: -0.3 })); run(m, 3, () => ({ thr: 0 , stab: true})); console.log(`放舵改出：偏航 ${f1(m.w.clone().applyQuaternion(m.q).y * D)}°/s、攻角 ${f1(m.alpha * D)}°`);
  m = new FlightModel(PLANES[k], flat); m.reset(0, 0, 0); run(m, 2, () => ({})); console.log(`靜置：高度 ${m.pos.y.toFixed(4)}、俯仰 ${(m.euler().x * D).toFixed(2)}°、漂移 ${m.vel.length().toFixed(4)}`);
  let lift = null; run(m, 8, (s, q) => { if (!q.onGround && lift === null && q.pos.y > 0.4) lift = [s, -q.pos.z, q.airspeed, q.pos.x]; return { thr: 1, ele: q.airspeed > 8 ? 0.25 : 0 }; }); console.log(`起飛（無方向修正）：${lift ? `${f1(lift[0])} 秒、滑跑 ${f1(lift[1])} m、離地 ${f1(lift[2])} m/s、側偏 ${f1(lift[3])} m` : '未離地'} ${m.crashInfo}`);
}
