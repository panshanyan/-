// 高擬真機模：載入 GLB（目前是 FlightGear 的 F-16，GPL v2，見 web/models/f16/LICENSE）
// 載入前先顯示程式產生的外型，載好後自動替換；物理不受影響
import * as THREE from 'three';
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { toCreasedNormals } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import f16glb from './models/f16/f16.glb';

export const HIFI = {
  f16: {
    data: f16glb, credit: '機模：FlightGear F-16 團隊（GPL v2）',
    // 模型座標：機頭朝 -X、上 +Y、左翼 +Z
    hide: /^(Chute|Box|BoxLeft|BoxRight|FanRHighSpeed|FanR|RNLAF_Tailroot|Rect|Transparency)/,
    flame: /^(ExternalFlame|InternalFlame|Afetrburner)/,
    gear: /^LandingGear$/,
    ail: /Aileron|Flap$/, stab: /HorizonTail/, rud: /^Rudder/,
    ailMax: 21, stabMax: 25, tailMax: 5, rudMax: 30,
  },
};

const cache = {}, D = Math.PI / 180;
function load(key) {
  if (!cache[key]) cache[key] = new Promise((ok, no) => {
    const b = HIFI[key].data;
    new GLTFLoader().parse(b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength), '', g => ok(g.scene), no);
  });
  return cache[key];
}
for (const k in HIFI) setTimeout(() => load(k).catch(() => { }), 300); // 開機後先在背景解碼

export function buildHifi(spec, fallback) {
  const H = HIFI[spec.key], root = new THREE.Group(), parts = { ail: [], stab: [], rud: [], flame: [], gear: [] };
  root.add(fallback.group);
  let ready = false;
  load(spec.key).then(src => {
    const m = src.clone(true), d = spec.design, k = 1 / d.k;
    m.traverse(o => {
      if (!o.isMesh) return;
      o.geometry = toCreasedNormals(o.geometry, 38 * D);
      const old = o.material, glass = /glass/i.test(old.name), lightM = /light|emissive|hook/i.test(old.name);
      const mat = old.clone();
      if (glass) Object.assign(mat, { transparent: true, opacity: .32, roughness: .03, metalness: .35, envMapIntensity: 2.2, depthWrite: false });
      else if (!lightM && !mat.transparent) { Object.assign(mat, { roughness: .58, metalness: .12, envMapIntensity: .9 }); if (mat.map) mat.color.multiplyScalar(.8); }
      if (!mat.transparent) mat.side = THREE.DoubleSide; // 原始模型有些面方向相反
      o.material = mat; o.castShadow = o.receiveShadow = !mat.transparent;
      if (glass) o.renderOrder = 2;
    });
    // 機頭朝 -Z、左翼朝 -X；機頭對齊 Z(0)、輪子踩在 -gearH
    m.rotation.y = -Math.PI / 2; m.scale.setScalar(k); m.updateMatrixWorld(true);
    const hide = [];
    m.traverse(o => { if (H.hide.test(o.name || '')) hide.push(o); });
    for (const o of hide) o.removeFromParent();
    m.updateMatrixWorld(true);
    const bb = new THREE.Box3().setFromObject(m);
    m.position.set(0, -spec.gearH - bb.min.y, (0 - spec.zc) * k - bb.min.z); m.updateMatrixWorld(true);
    // 可動舵面：以前緣（方向舵以底邊）為鉸鏈建立轉軸
    const hingeOf = (meshes, up, frac = 0) => {
      const P = [], v = new THREE.Vector3();
      for (const o of meshes) { const p = o.geometry.attributes.position; for (let i = 0; i < p.count; i += 1) P.push(v.fromBufferAttribute(p, i).applyMatrix4(o.matrixWorld).clone()); }
      const s = up ? (p => p.y) : (p => Math.abs(p.x)), lo = Math.min(...P.map(s)), hi = Math.max(...P.map(s)), r = hi - lo;
      const end = sel => { const Q = P.filter(sel); const zmin = Math.min(...Q.map(p => p.z)), zmax = Math.max(...Q.map(p => p.z)); const p = Q.reduce((a, b) => b.z < a.z ? b : a); return new THREE.Vector3(p.x, p.y, zmin + (zmax - zmin) * frac); };
      const A = end(p => s(p) < lo + r * .15), B = end(p => s(p) > hi - r * .15), ax = B.clone().sub(A).normalize();
      if (up ? ax.y < 0 : ax.x < 0) ax.negate();
      const piv = new THREE.Group(); piv.position.copy(A); root.add(piv); piv.updateMatrixWorld(true);
      for (const o of meshes) piv.attach(o);
      return { piv, ax, side: Math.sign(A.x) || 1 };
    };
    root.add(m); m.updateMatrixWorld(true);
    const named = re => { const out = []; m.traverse(o => { if (o.isMesh && re.test(o.name || o.parent?.name || '')) out.push(o); }); return out; };
    const side = list => { const R = [], L = []; for (const o of list) (new THREE.Box3().setFromObject(o).getCenter(new THREE.Vector3()).x > 0 ? R : L).push(o); return [R, L]; };
    for (const [grp, re, frac] of [['ail', H.ail, 0], ['stab', H.stab, .3]]) for (const list of side(named(re))) if (list.length) {
      // 外側、內側分開（副翼與襟副翼）
      const sub = {}; for (const o of list) { const n = (o.name || '').replace(/_\d+$|Upper|Lower/g, ''); (sub[n] ||= []).push(o); }
      for (const l of Object.values(sub)) parts[grp].push(hingeOf(l, false, frac));
    }
    const rl = named(H.rud); if (rl.length) parts.rud.push(hingeOf(rl, true));
    m.traverse(o => { if (H.flame.test(o.name || '')) { parts.flame.push(o); o.visible = false; } if (H.gear.test(o.name || '')) parts.gear.push(o); });
    // 座艙：借用程式產生的飛行員與座椅
    if (fallback.cockpit) { root.add(fallback.cockpit); }
    root.remove(fallback.group); fallback.group.traverse(o => { if (o.isMesh && o.parent !== fallback.cockpit && !fallback.cockpit?.getObjectById(o.id)) { o.geometry.dispose(); } });
    ready = true;
    window.dispatchEvent(new CustomEvent('hifi-ready', { detail: spec.key }));
  }).catch(e => console.warn('hifi', e));
  const q = new THREE.Quaternion();
  return {
    group: root, hifi: true,
    update(c, rpm, dt) {
      if (!ready) return fallback.update(c, rpm, dt);
      for (const p of parts.ail) p.piv.quaternion.setFromAxisAngle(p.ax, -p.side * c.ail * H.ailMax * D);
      for (const p of parts.stab) p.piv.quaternion.setFromAxisAngle(p.ax, (-c.ele * H.stabMax - p.side * c.ail * H.tailMax) * D);
      for (const p of parts.rud) p.piv.quaternion.setFromAxisAngle(p.ax, c.rud * H.rudMax * D);
      const f = Math.max(0, (rpm / 1500 - .82) / .18);
      for (const o of parts.flame) o.visible = f > .05;
      const gk = c.gear ?? 1; for (const o of parts.gear) o.visible = gk > .5;
    },
  };
}
