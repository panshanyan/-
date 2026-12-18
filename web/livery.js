// 精細機模的塗裝：原始模型沒有貼圖時，依零件分區上色，國徽與機號用投影貼花
// 在模型還是原始座標（機頭 -X、上 +Y、左翼 +Z，單位公尺）時呼叫
import * as THREE from 'three';
import { DecalGeometry } from 'three/examples/jsm/geometries/DecalGeometry.js';

const cv = (w, h, draw) => { const c = document.createElement('canvas'); c.width = w; c.height = h; draw(c.getContext('2d'), w, h); const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 4; return t; };
const BLUE = '#0b3a8c', RED = '#c8102e';

// 青天白日：白日十二道光芒，外圈一道藍環
function sun(g, x, y, R, fill) {
  g.fillStyle = '#fff'; g.beginPath();
  for (let i = 0; i < 24; i++) { const a = -Math.PI / 2 + i * Math.PI / 12, r = i % 2 ? R * .53 : R; g.lineTo(x + Math.cos(a) * r, y + Math.sin(a) * r); }
  g.fill(); g.fillStyle = fill; g.beginPath(); g.arc(x, y, R * .5, 0, 7); g.fill(); g.fillStyle = '#fff'; g.beginPath(); g.arc(x, y, R * .43, 0, 7); g.fill();
}
const roundel = () => cv(256, 256, (g, w) => { g.fillStyle = BLUE; g.beginPath(); g.arc(128, 128, 126, 0, 7); g.fill(); sun(g, 128, 128, 92, BLUE); });
const flag = () => cv(384, 256, (g, w, h) => { g.fillStyle = RED; g.fillRect(0, 0, w, h); g.fillStyle = BLUE; g.fillRect(0, 0, w / 2, h / 2); sun(g, w / 4, h / 4, h * .19, BLUE); });
const text = (s, col, font = 'bold 150px Arial, sans-serif', w = 512, h = 192) => cv(w, h, g => { g.fillStyle = col; g.font = font; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText(s, w / 2, h / 2 + 6); });
const glare = () => cv(512, 128, (g, w, h) => {   // 機鼻防眩板：往機頭收尖
  g.fillStyle = '#16181a'; g.beginPath(); g.moveTo(0, h * .38); g.quadraticCurveTo(w * .35, h * .02, w, 0); g.lineTo(w, h); g.quadraticCurveTo(w * .35, h * .98, 0, h * .62); g.fill();
});

// 在 mesh 表面投影一張貼花；from 是投影方向（從外往內）、at 是目標點附近
// depth 要比該處厚度小，否則薄的垂尾、機翼會連背面一起印到（變成反字）
function decal(root, mesh, tex, at, from, w, h, flip = false, mat = {}, depth = Math.max(w, h) * .8) {
  if (flip) { tex = tex.clone(); tex.wrapS = THREE.RepeatWrapping; tex.repeat.x = -1; tex.offset.x = 1; tex.needsUpdate = true; }  // 國旗右側要鏡像，旗面藍色才會朝機頭
  const ray = new THREE.Raycaster(at.clone().addScaledVector(from.clone().normalize(), -100), from.clone().normalize(), 0, 200), hit = ray.intersectObject(mesh, false)[0];
  if (!hit) return;
  // 沿表面法線投影（機翼有下反角、垂尾有傾斜），法線朝外
  const nrm = hit.face.normal.clone().transformDirection(mesh.matrixWorld); if (nrm.dot(from) > 0) nrm.negate();
  const o = new THREE.Object3D(); o.position.copy(hit.point); if (Math.abs(nrm.y) > .9) o.up.set(0, 0, 1);   // 近垂直時 lookAt 需要另一個參考方向
  o.lookAt(hit.point.clone().add(nrm));
  const geo = new DecalGeometry(mesh, hit.point, o.rotation, new THREE.Vector3(w, h, depth));
  const m = new THREE.MeshStandardMaterial({ map: tex, transparent: true, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -4, roughness: .45, metalness: .25, ...mat });
  const d = new THREE.Mesh(geo, m); d.renderOrder = 1; d.name = 'decal'; root.add(d);
}

// 國軍標誌：機翼上下國徽、垂尾兩側國旗（藍角朝機頭）與機號、機身兩側國徽與「中華民國空軍」
// 參數都是原始模型座標（公尺）：wing=[x, z 的絕對值, 大小]、fins=[[x, y, z, 寬]...]、body=[x, y, 大小]、text=[x, y, 寬]
function rocMarks(meshes, m, o) {
  const up = new THREE.Vector3(0, -1, 0), dn = new THREE.Vector3(0, 1, 0), R = roundel(), F = flag();
  const W = meshes[o.wing[0]], B = meshes[o.body[0]], T = meshes[o.fin[0]];
  if (W) for (const z of [-o.wing[2], o.wing[2]]) { decal(m, W, R, new THREE.Vector3(o.wing[1], 50, z), up, o.wing[3], o.wing[3], false, {}, .12); decal(m, W, R, new THREE.Vector3(o.wing[1], -50, z), dn, o.wing[3], o.wing[3], false, {}, .12); }
  if (T) for (const [x, y, z, w] of o.fin[1]) for (const s of z ? [Math.sign(z)] : [-1, 1]) {
    const from = new THREE.Vector3(0, 0, -s), at = new THREE.Vector3(x, y, z || 0);
    decal(m, T, F, at, from, w, w * .66, s < 0, {}, .1);
    decal(m, T, text(o.serial, '#151515'), at.clone().add(new THREE.Vector3(.15 * w, -.62 * w, 0)), from, w * 1.1, w * .41, false, {}, .1);
  }
  if (B) for (const s of [-1, 1]) {
    const from = new THREE.Vector3(0, 0, -s);
    if (o.body[3]) decal(m, B, R, new THREE.Vector3(o.body[1], o.body[2], 0), from, o.body[3], o.body[3], false, {}, .3);
    if (o.text) decal(m, B, text('中華民國空軍', '#151515', 'bold 120px "Noto Sans CJK TC", "Microsoft JhengHei", sans-serif', 1024, 160), new THREE.Vector3(o.text[0], o.text[1], 0), from, o.text[2], o.text[2] * .16, false, {}, o.text[3] || .3);
  }
}
// 名稱 → 網格；同一個零件拆成多個網格時（名稱後面帶 _1、_2）取頂點最多的那個
const named = m => {
  const o = {}, n = c => c.geometry.attributes.position.count;
  m.traverse(c => { if (!c.isMesh) return; const k = c.name.replace(/_/g, ' '), b = k.replace(/ \d+$/, '');
    o[k] = c; if (!o[b] || (o[b] !== c && n(c) > n(o[b]))) o[b] = c; });
  return o;
};

export const LIVERY = {
  // C-130H：原本的灰色（法國國徽已從貼圖清掉）＋國軍標誌
  c130(m) {
    m.updateMatrixWorld(true);
    rocMarks(named(m), m, { wing: ['ailes', 1.4, 13.5, 2.6], fin: ['derive', [[12.0, 7.6, 0, 1.6]]], body: ['fuselage', 6.5, 2.2, 1.9], text: [-6.5, 2.6, 5.2], serial: '1310' });
  },
  // C-119G：金屬原色（機鼻標記已從貼圖清掉）＋國軍標誌，雙垂尾各在外側貼國旗
  c119(m) {
    m.updateMatrixWorld(true);
    m.traverse(c => { if (c.isMesh && !c.material.transparent) { c.material.metalness = .55; c.material.roughness = .38; } });
    rocMarks(named(m), m, { wing: ['ailes', -1.8, 11.5, 2.3], fin: ['derive', [[11.5, 2.4, 4.45, .95], [11.5, 2.4, -4.45, .95]]], body: ['fuselage', -4.6, -1.0, 1.5], text: [-8.4, -2.05, 3.6, .9], serial: '3158' });
  },

  // F-104：金屬原色、台灣空軍國徽與國旗
  f104(m) {
    const metal = (c, rough = .34, met = .78) => new THREE.MeshStandardMaterial({ color: c, roughness: rough, metalness: met, envMapIntensity: 1.15, side: THREE.DoubleSide });
    const skin = [0xc4c8cc, 0xbcc1c6, 0xc9ccd0, 0xb8bdc2].map(c => metal(c)), dark = metal(0x6f7378, .45, .7), burnt = metal(0x8d8578, .5, .8),
      inside = new THREE.MeshStandardMaterial({ color: 0x3b3f44, roughness: .8, metalness: .1, side: THREE.DoubleSide }), tire = new THREE.MeshStandardMaterial({ color: 0x1c1c1c, roughness: .9 }),
      white = new THREE.MeshStandardMaterial({ color: 0xe8e8e4, roughness: .5, side: THREE.DoubleSide });
    m.updateMatrixWorld(true);
    let i = 0; const meshes = {};
    m.traverse(o => {
      if (!o.isMesh || o.material.transparent) return;
      const n = o.name.replace(/_/g, ' '), b = new THREE.Box3().setFromObject(o), c = b.getCenter(new THREE.Vector3()), mn = o.material.name;
      meshes[n] = o;  // 以原始名稱（空格）索引
      if (/^(Torus|rear wheel cart)/.test(n)) o.material = tire;
      else if (/wheel rim|fork|bolt|bracket|Cube03[0-4]|Cylinder04[56]|BezierCurve|^Object$/.test(n)) o.material = white;
      else if (/^Sphere078$/.test(n)) o.material = burnt;                         // 發動機段
      else if (/intake cone/.test(n)) o.material = dark;
      else if (c.x > -6.3 && c.x < -4.0 && b.max.y < 1.05 && Math.abs(c.z) < .55 && !/^(fuselage|canopy outer|hatch|nose gear)/.test(n)) o.material = inside;  // 座艙內
      else if (/Material\.00[67]|black/.test(mn)) o.material = tire;
      else o.material = skin[i++ % skin.length];
    });
    const F = meshes['fuselage1'], W = meshes['central wings'], FIN = meshes['helm'], up = new THREE.Vector3(0, -1, 0), dn = new THREE.Vector3(0, 1, 0);
    const R = roundel();
    if (F) decal(m, F, glare(), new THREE.Vector3(-6.05, 1, 0), up, 1.5, .44, false, { roughness: .9, metalness: 0 }, .22);
    if (W) for (const z of [-1.95, 1.95]) { decal(m, W, R, new THREE.Vector3(1.6, 1, z), up, .85, .85, false, {}, .05); decal(m, W, R, new THREE.Vector3(1.6, -1, z), dn, .85, .85, false, {}, .05); }
    if (FIN) for (const s of [-1, 1]) {
      const from = new THREE.Vector3(0, 0, -s), fl = s < 0;
      decal(m, FIN, flag(), new THREE.Vector3(6.55, 2.05, 0), from, .78, .52, fl, {}, .05);
      decal(m, FIN, text('4310', '#151515'), new THREE.Vector3(6.25, 1.48, 0), from, .9, .34, false, {}, .05);
    }
    if (F) for (const s of [-1, 1]) decal(m, F, text('中華民國空軍', '#151515', 'bold 120px "Noto Sans CJK TC", "Microsoft JhengHei", sans-serif', 1024, 160), new THREE.Vector3(-2.9, .25, 0), new THREE.Vector3(0, 0, -s), 1.9, .3, false, {}, .25);
  },
};
