// 把網頁版的兩個場地（竹田、標準）匯出成 GLB 給 Godot 版：地形、跑道、建築都直接轉；
// 樹木、灌木等大量重複物件改成「一份模型＋每棵位置」（節點 extras.mm），Godot 用 MultiMesh 畫；
// 雲的位置、樹的碰撞資料另存 godot/data/world_<場地>.json
// 用法：node tools/export_world.mjs && python3 tools/export_world.py
import { build } from 'esbuild'; import { writeFileSync } from 'fs';
const src = `import * as THREE from 'three'; import { buildWorld } from './web/world.js';
import { GLTFExporter } from 'three/examples/jsm/exporters/GLTFExporter.js';
window.go = site => new Promise(ok => {
  const renderer = new THREE.WebGLRenderer({ canvas: document.createElement('canvas') });
  const scene = new THREE.Scene(), w = buildWorld(scene, renderer, 1, site);
  const out = new THREE.Scene(), clouds = [], rm = []; let cloudTex = null, n = 0;
  scene.traverse(o => {
    if (o.isLight || o.isSprite || (o.isMesh && o.material && o.material.isShaderMaterial)) { rm.push(o); if (o.isSprite) { clouds.push([o.position.x, o.position.y, o.position.z, o.scale.x, o.scale.y].map(v => +v.toFixed(1))); cloudTex = o.material.map; } }
  });
  for (const o of rm) o.parent.remove(o);
  scene.traverse(o => {
    if (!o.isInstancedMesh) return;
    const m = new THREE.Mesh(o.geometry, o.material); m.name = 'MM_' + (n++);
    const mats = [], cols = [], M = new THREE.Matrix4(), c = new THREE.Color();
    for (let i = 0; i < o.count; i++) { o.getMatrixAt(i, M); mats.push(...M.elements.map(v => +v.toFixed(4))); if (o.instanceColor) { o.getColorAt(i, c); cols.push(+c.r.toFixed(3), +c.g.toFixed(3), +c.b.toFixed(3)); } }
    m.userData = { mm: mats, mc: cols }; o.userData.swap = m;
  });
  const swaps = []; scene.traverse(o => { if (o.userData.swap) swaps.push(o); });
  for (const o of swaps) { const p = o.parent; p.add(o.userData.swap); p.remove(o); }
  w.sock.name = 'sock';
  scene.traverse(o => { if (o.isMesh && o.material && !Array.isArray(o.material) && o.material.polygonOffset) o.userData.lift = o.material.polygonOffsetUnits; });
  const ct = cloudTex.image.toDataURL('image/png');
  new GLTFExporter().parse(scene, b => { const u = new Uint8Array(b); let s = ''; for (let i = 0; i < u.length; i += 32768) s += String.fromCharCode.apply(null, u.subarray(i, i + 32768));
    ok(JSON.stringify({ glb: btoa(s), cloud: ct, info: { clouds, trees: w.trees.map(t => [t.x, t.z, t.y, t.h, t.s].map(v => +v.toFixed(2))), sock: w.sock.position.toArray() } })); }, e => ok('ERR ' + e), { binary: true });
});`;
const o = await build({ stdin: { contents: src, resolveDir: process.cwd() }, bundle: true, write: false, format: 'iife', logLevel: 'error' });
writeFileSync('build/export_world.js', o.outputFiles[0].text.replace(/<\/script/g, '<\\/script'));
