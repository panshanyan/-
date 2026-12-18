// 匯出飛機參數與氣動分段給 Godot 版使用，並錄一段固定操作的飛行當作比對基準
// 用法：node tools/export_spec.mjs f104
import { writeFileSync } from 'fs';
import { PLANES, FlightModel } from '../web/physics.js';
import { terrainHeight } from '../web/terrain.js';
const key = process.argv[2] || 'f104', spec = PLANES[key];
const fm = new FlightModel(spec, terrainHeight);
const strips = fm.strips.map(s => ({ ...s }));
const clean = o => JSON.parse(JSON.stringify(o, (k, v) => (k === 'design' ? undefined : v)));
const out = {
  key, spec: clean(spec), strips: clean(strips), trim: fm.trim, restPitch: fm.restPitch, restY: fm.restY,
  wheels: fm.wheels, hard: fm.hard, pAxis: fm.pAxis, eng: fm.eng.map(e => ({ r: e.r })), J0: fm.J0, pA: fm.pA, ar0: fm.ar0, gearH: fm.gearH,
};
writeFileSync(`godot/data/${key}.json`, JSON.stringify(out));
// 比對用飛行：自穩模式，滿油門起飛，3 秒後拉桿，8 秒後右壓桿
fm.reset(0, 40, 0); fm.gust = 0; fm.rng = () => 0.5;
const rec = [];
for (let i = 0; i <= 60 * 14; i++) {
  const t = i / 60, ctrl = { thr: 1, ail: t > 8 && t < 10 ? 0.5 : 0, ele: t > 3 && t < 5 ? 0.6 : 0, rud: 0, stab: true, rate: 1, assistLvl: 0.7, assistStall: true, assistCoord: true };
  if (i % 30 === 0) { const e = fm.euler(); rec.push([t, fm.pos.x, fm.pos.y, fm.pos.z, fm.vel.x, fm.vel.y, fm.vel.z, e.x, e.y, e.z, fm.airspeed, fm.onGround ? 1 : 0]); }
  fm.step(1 / 60, ctrl);
}
writeFileSync(`godot/data/${key}_ref.json`, JSON.stringify(rec));
console.log(key, 'strips', strips.length, 'trim', JSON.stringify(fm.trim), 'end', rec.at(-1).map(v => +v.toFixed(2)).join(' '), fm.crashInfo || 'ok');
