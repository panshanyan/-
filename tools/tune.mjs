// 由氣動力算出每架縮尺機的重心與自穩增益 → web/tuned.js：node tools/tune.mjs
import { writeFileSync } from 'fs';
import { FlightModel, PLANES, deriveSpec } from '../web/physics.js';
import { DESIGNS } from '../web/designs.js';
const D = Math.PI / 180;
const slopes = (spec, V) => { // 對重心的力矩導數
  const m = new FlightModel(spec, () => 0); m.air = [0, 0, 0]; m.agl = 50;
  const ev = (a, b, s, w = [0, 0, 0]) => { m.q.identity(); m.w.set(...w); m.vel.set(V * Math.sin(b), -V * Math.sin(a), -V * Math.cos(a)); Object.assign(m.surf, { ail: 0, ele: 0, rud: 0 }, s); for (let i = 0; i < 5; i++) m.aero(0, 0.3, true); return [...m.F, ...m.M]; };
  const a0 = 3 * D, d = (f, g, h) => f.map((v, i) => (v - g[i]) / h), b = ev(a0, 0, {});
  return { a: d(ev(a0 + .02, 0, {}), b, .02), b: d(ev(a0, .05, {}), b, .05), ail: d(ev(a0, 0, { ail: .3 }), b, .3), ele: d(ev(a0, 0, { ele: .3 }), b, .3), rud: d(ev(a0, 0, { rud: .3 }), b, .3), p: d(ev(a0, 0, {}, [0, 0, .5]), b, .5), S: spec.S, m };
};
const T = {}, t0 = PLANES.trainer, r0 = slopes(t0, t0.vref), eff = (r, s) => [r.ele[3] / s.inertia[0], -r.rud[4] / s.inertia[1], -r.ail[5] / s.inertia[2]], e0 = eff(r0, t0);
for (const k of Object.keys(DESIGNS)) {
  let cg = deriveSpec(k, {}).cg[2], sp, r; const want = DESIGNS[k].cat === 'jet' ? 0.07 : 0.12;
  for (let i = 0; i < 6; i++) { sp = deriveSpec(k, { cg }); r = slopes(sp, sp.vref); const mac = sp.S / sp.span; const sm = -r.a[3] / (r.a[1] * mac); cg += (sm - want) * mac; }
  const e = eff(r, sp), ctl = e.map((v, i) => +Math.min(2.5, Math.max(0.12, e0[i] / v)).toFixed(3));
  T[k] = { cg: +cg.toFixed(4), ctl };
  const L = sp.length, zr = (cg * DESIGNS[k].k + sp.zc).toFixed(2);
  console.log(k.padEnd(5), `S ${(sp.S * 100).toFixed(1)}dm² 翼展 ${sp.span.toFixed(2)} 長 ${L.toFixed(2)} 翼載 ${(sp.mass * 10 / sp.S).toFixed(0)} vref ${sp.vref} CG實機z ${zr} 主輪z ${(sp.gear.z * DESIGNS[k].k + sp.zc).toFixed(2)} Cnβ ${(-r.b[4] / sp.inertia[1]).toFixed(0)} Clβ ${(r.b[5] / sp.inertia[2]).toFixed(0)} 滾轉率@滿舵 ${(Math.abs(r.ail[5] / r.p[5]) * 57.3).toFixed(0)} eff ${e.map(v => v.toFixed(0))} ctl ${ctl}`);
}
writeFileSync(new URL('../web/tuned.js', import.meta.url), '// 自動產生：node tools/tune.mjs\nexport const TUNED = ' + JSON.stringify(T, null, 1) + ';\n');
