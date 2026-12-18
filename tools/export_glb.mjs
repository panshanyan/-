// 把網頁版每架飛機（含塗裝、精細模型）匯出成 GLB 給 Godot 版用。
// 會逐一試動副翼、升降舵、方向舵、後掠、起落架、轉速，找出哪些零件會動，把動法寫進節點的 extras.anim：
//   axis（零件自身座標的轉軸）、ail/ele/rud/sweep（每單位操作的轉角，弧度）、gear（收起時轉角）、gearHide、
//   prop（每單位轉速×時間的轉角）、blades（高轉速時隱藏）、disc（高轉速時的槳盤不透明度）、flame（後燃器火焰）
// 用法：node tools/export_glb.mjs && python3 tools/export_glb.py 輸出資料夾 [機型...]
import { build } from 'esbuild'; import { writeFileSync } from 'fs';
const src = `import * as THREE from 'three'; import { buildPlane } from './web/model.js'; import { PLANES } from './web/physics.js'; import { HIFI } from './web/hifi.js';
import { GLTFExporter } from 'three/examples/jsm/exporters/GLTFExporter.js'; import { mergeVertices } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
const C = () => ({ ail: 0, ele: 0, rud: 0, sweep: 0, gear: 1, thr: 0 });
function probe(m) {
  const objs = []; m.group.traverse(o => objs.push(o));
  const snap = () => objs.map(o => ({ q: o.quaternion.clone(), v: o.visible, op: o.isMesh && !Array.isArray(o.material) ? o.material.opacity : null }));
  const restore = s => objs.forEach((o, i) => { o.quaternion.copy(s[i].q); o.visible = s[i].v; });
  m.update(C(), 0, 0); m.group.updateMatrixWorld(true);
  const base = snap(), anim = new Map(), A = o => { if (!anim.has(o)) anim.set(o, {}); return anim.get(o); };
  const rot = (i, ch, k) => { const dq = base[i].q.clone().invert().multiply(objs[i].quaternion); let ang = 2 * Math.acos(Math.min(1, Math.abs(dq.w))); if (ang < 1e-5) return;
    const ax = new THREE.Vector3(dq.x, dq.y, dq.z).normalize(); if (dq.w < 0) ax.negate(); const a = A(objs[i]);
    if (!a.axis) a.axis = ax.toArray().map(v => +v.toFixed(5)); else if (new THREE.Vector3(...a.axis).dot(ax) < 0) ang = -ang;
    a[ch] = +(ang / k).toFixed(5); };
  for (const ch of ['ail', 'ele', 'rud', 'sweep']) { const c = C(); c[ch] = 0.2; m.update(c, 0, 0); objs.forEach((o, i) => rot(i, ch, 0.2)); restore(base); }
  { const c = C(); c.gear = 0; m.update(c, 0, 0); objs.forEach((o, i) => { rot(i, 'gear', 1); if (base[i].v && !o.visible) A(o).gearHide = 1; }); restore(base); m.update(C(), 0, 0); }
  { m.update(C(), 0.2, 1); objs.forEach((o, i) => rot(i, 'prop', 0.2)); restore(base);
    m.update(C(), 1500, 0); objs.forEach((o, i) => { const b = base[i];
      if (!b.v && o.visible) A(o).flame = 1; if (b.v && !o.visible) A(o).blades = 1;
      if (b.op !== null && o.material.opacity > b.op + 0.01) A(o).disc = +o.material.opacity.toFixed(3); });
    restore(base); m.update(C(), 0, 0); }
  for (const [o, a] of anim) { o.userData.anim = a; if (a.flame) o.visible = true; if (a.disc) o.material.opacity = 0; }
  return anim.size;
}
window.go = key => new Promise(ok => {
  const finish = m => { const n = probe(m), g = m.group; g.updateMatrixWorld(true);
    g.traverse(o => { if (o.isMesh && o.material && o.material.color && o.material.color.getHex() === 0xf4b41a) o.material.name = 'paint'; }); // 練習機可換色的烤漆
    g.traverse(o => { if (o.isMesh) o.geometry = mergeVertices(o.geometry, 1e-4); });
    new GLTFExporter().parse(g, b => { const u = new Uint8Array(b); let s = ''; for (let i = 0; i < u.length; i += 32768) s += String.fromCharCode.apply(null, u.subarray(i, i + 32768)); ok(n + ' ' + btoa(s)); }, e => ok('ERR ' + e), { binary: true }); };
  const spec = PLANES[key];
  let m; if (HIFI[key] || spec.detail === 'c119') { addEventListener('hifi-ready', () => setTimeout(() => finish(m), 50), { once: true }); m = buildPlane(spec, 'yellow'); new THREE.Scene().add(m.group); }
  else { m = buildPlane(spec, 'yellow'); new THREE.Scene().add(m.group); finish(m); }
});`;
const o = await build({ stdin: { contents: src, resolveDir: process.cwd() }, bundle: true, write: false, format: 'iife', logLevel: 'error' });
writeFileSync('build/export_glb.js', o.outputFiles[0].text.replace(/<\/script/g, '<\\/script'));
console.log('build/export_glb.js');
