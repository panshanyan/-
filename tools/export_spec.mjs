// 匯出所有機型給 Godot 版：參數與氣動分段（godot/data/<機型>.json）、比對用的固定操作飛行（<機型>_ref.json）、
// 機庫用的機型清單（planes.json：名稱、說明、分類、評分、極速、尺寸）
// 用法：node tools/export_spec.mjs [機型...]（不給就全部）
import { writeFileSync } from 'fs';
import { PLANES, FlightModel } from '../web/physics.js';
import { terrainHeight } from '../web/terrain.js';
import { INFO, CATS } from '../web/hangar.js';
import { HIFI } from '../web/hifi.js';
import { PAINTS } from '../web/trainer.js';
const keys = process.argv.slice(2).length ? process.argv.slice(2) : Object.keys(PLANES);
const clean = o => JSON.parse(JSON.stringify(o, (k, v) => (k === 'design' ? undefined : v)));
const VMAX = { trainer: 20.3, sport: 24.3, glider: 22, c119: 24.3, f16: 37.5, f18: 39.1, f14: 38.7, f22: 39.7, j20: 40.8, j10: 37.8, f104: 39.8, f5e: 36, f4u: 24.6, p51: 26.1, c130: 24.3 };
const list = [];
for (const key of keys) {
  const spec = PLANES[key], fm = new FlightModel(spec, terrainHeight);
  writeFileSync(`godot/data/${key}.json`, JSON.stringify({
    key, spec: clean(spec), strips: clean(fm.strips), trim: fm.trim, restPitch: fm.restPitch, restY: fm.restY,
    wheels: fm.wheels, hard: fm.hard, pAxis: fm.pAxis, eng: fm.eng.map(e => ({ r: e.r })), J0: fm.J0, pA: fm.pA, ar0: fm.ar0, gearH: fm.gearH,
  }));
  // 比對用飛行：自穩模式，滿油門起飛，3 秒後拉桿，8 秒後右壓桿
  fm.reset(0, 40, 0); fm.gust = 0; fm.rng = () => 0.5;
  const rec = [];
  for (let i = 0; i <= 60 * 14; i++) {
    const t = i / 60, ctrl = { thr: 1, ail: t > 8 && t < 10 ? 0.5 : 0, ele: t > 3 && t < 5 ? 0.6 : 0, rud: 0, stab: true, rate: 1, assistLvl: 0.7, assistStall: true, assistCoord: true };
    if (i % 30 === 0) { const e = fm.euler(); rec.push([t, fm.pos.x, fm.pos.y, fm.pos.z, fm.vel.x, fm.vel.y, fm.vel.z, e.x, e.y, e.z, fm.airspeed, fm.onGround ? 1 : 0]); }
    fm.step(1 / 60, ctrl);
  }
  writeFileSync(`godot/data/${key}_ref.json`, JSON.stringify(rec));
  const I = INFO[key] || {};
  list.push({ key, name: spec.name, desc: I.desc || '', cat: I.cat || 'basic', easy: I.easy || 50, agile: I.agile || 50, vmax: VMAX[key] || 0,
    span: spec.span, length: spec.length, mass: spec.mass, vref: spec.vref, credit: HIFI[key] ? HIFI[key].credit : '', paints: spec.detail === 'trainer', jet: !!spec.edf, engines: fm.eng.length });
  console.log(key.padEnd(8), 'strips', String(fm.strips.length).padStart(3), 'end', rec.at(-1).slice(1, 4).map(v => v.toFixed(1)).join(' '), fm.crashInfo || 'ok');
}
if (keys.length === Object.keys(PLANES).length) writeFileSync('godot/data/planes.json', JSON.stringify({ cats: CATS, planes: list, paints: Object.entries(PAINTS).map(([k, v]) => ({ key: k, name: v.name, c: '#' + v.c.toString(16).padStart(6, '0') })) }, null, 1));
