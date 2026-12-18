// 高擬真機模：FlightGear 開源機模轉成的 GLB（授權見 web/models/README.md）
// 選到才解碼；載入前先顯示程式產生的外型，載好後自動替換；物理不受影響
// 所有模型座標：機頭朝 -X、上 +Y、左翼 +Z（FlightGear 慣例）
import * as THREE from 'three';
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { toCreasedNormals } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import f16 from './models/f16.glb';
import f18 from './models/f18.glb';
import f14 from './models/f14.glb';
import f5e from './models/f5e.glb';
import f4u from './models/f4u.glb';
import f104 from './models/f104.glb';
import { LIVERY } from './livery.js';

const NOGEAR = /door|bay|flap|well|indexer|seal|hose/i;
export const HIFI = {
  f16: { data: f16, credit: '機模：FlightGear F-16 團隊（GPL v2）', hide: /^(Chute|Box|BoxLeft|BoxRight|FanRHighSpeed|FanR|RNLAF_Tailroot|Rect|Transparency)/, flame: /^(ExternalFlame|InternalFlame|Afetrburner)/, gear: /^LandingGear$/,
    ail: /Aileron|Flap$/, stab: /HorizonTail/, rud: /^Rudder/, ailMax: 21, stabMax: 25, tailMax: 5, rudMax: 30, pilot: 1 },
  f18: { data: f18, credit: '機模：FlightGear F/A-18C（SammySkycrafts）', hide: /puff|shadow/i, flame: /flame|burner/i, gear: /^(FrontGear|FrontWheels|LeftRearWheel|RightRearWheel|LeftGear|RightGear|.*MainGear.*)$/,
    ail: /^(Left|Right)Aileron$/, stab: /^(Left|Right)Stabilizer$/, rud: /^(Left|Right)Rudder$/, ailMax: 25, stabMax: 22, tailMax: 6, rudMax: 30, pilot: 1 },
  f14: { data: f14, credit: '機模：FlightGear F-14B（Alexis Bory、Richard Harrison）', hide: /^(Ladder|gear-indexer)/, flame: /flame|burner/i, gear: /^(MainWheel[LR]|NsWheel|MnGrStrut.*|NsGearStrut.*|WheelBrake.*)$/,
    stab: /^Stabilator[LR]$/, rud: /^Rudder[LR]$/, stabMax: 22, tailMax: 12, rudMax: 30, pilot: 1,
    sweep: { L: /^(WingL|Flap\dL|FlapSeal\dL|Flap\dBrowL|Spoiler\dL)(_\d+)?$/, R: /^(WingR|Flap\dR|FlapSeal\dR|Flap\dBrowR|Spoiler\dR)(_\d+)?$/ } },
  f5e: { data: f5e, credit: '機模：FlightGear 巴西 F-5E（CC BY-NC-SA 3.0／GPL）', hide: /^disk$/, flame: /flame|burner/i, gear: /^([LR]MainGearStrut|[LR]MainTire|NGear(Fork|Strut|Tire)).*$/,
    ail: /^[LR]Aileron$/, stab: /^[LR]HStab$/, rud: /^Rudder$/, ailMax: 22, stabMax: 20, tailMax: 0, rudMax: 30 },
  f4u: { data: f4u, credit: '機模：FlightGear F4U（GPL v2）', hide: /^(pdisk|transparent)$/, gear: /^(gearleg.*|gearp\d[LR]|gearsc.*|gearcylinder[LR]|wheel1?[LR]|tailgear\d|tailwheel1?)$/,
    ail: /^aileron\.?[LR]$/, elev: /^elevator[LR]$/, rud: /^rudder$/, prop: /^prop$/, ailMax: 20, stabMax: 24, rudMax: 28, pilot: 1 },
  f104: { data: f104, credit: '機模：FlightGear F-104S（Megaf，GPL v2），塗裝為台灣空軍風格', hide: /^$/, livery: 1,
    gear: /^(Torus|front_wheel.*|fork_bracket|front_fork.*|rear_wheel_cart.*|wheel_rim.*|Cube03[0-4]|Cylinder04[56]|BezierCurve003|Object|rear_landing_gear_light.*)$/,
    ail: /^aileron[LR]$/, stab: /^stabilizer[LR]$/, rud: /^rudder$/, ailMax: 20, stabMax: 18, tailMax: 0, rudMax: 25 },
};

const cache = {}, D = Math.PI / 180;
function load(key) {
  if (!cache[key]) cache[key] = new Promise((ok, no) => {
    const s = atob(HIFI[key].data), b = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) b[i] = s.charCodeAt(i);  // 選到才解碼
    new GLTFLoader().parse(b.buffer, '', g => ok(g.scene), no);
  });
  return cache[key];
}

export function buildHifi(spec, fallback) {
  const H = HIFI[spec.key], root = new THREE.Group(), P = { ail: [], stab: [], rud: [], flame: [], gear: [], sweep: [], prop: [] };
  root.add(fallback.group);
  let ready = false, disc = null;
  load(spec.key).then(src => {
    const m = src.clone(true), k = 1 / spec.design.k;
    m.traverse(o => {
      if (!o.isMesh) return;
      o.geometry = toCreasedNormals(o.geometry, 38 * D);
      const old = o.material, mat = old.clone(), glass = /glass|canopy.*in|trans/i.test(old.name) || (old.transparent && old.opacity < .8);
      if (glass) Object.assign(mat, { transparent: true, opacity: Math.min(.4, mat.opacity), roughness: .03, metalness: .3, envMapIntensity: 2.2, depthWrite: false });
      else if (!/light|emissive/i.test(old.name) && !mat.transparent) { Object.assign(mat, { roughness: .58, metalness: .12, envMapIntensity: .9 }); if (mat.map) mat.color.multiplyScalar(.85); }
      if (!mat.transparent) mat.side = THREE.DoubleSide;   // 原始模型有些面方向相反
      o.material = mat; o.castShadow = o.receiveShadow = !mat.transparent;
      if (mat.transparent) o.renderOrder = 2;
    });
    if (H.livery) LIVERY[spec.key](m);   // 沒有貼圖的模型自己上塗裝
    // 機頭朝 -Z、左翼朝 -X；機頭對齊 Z(0)、輪子踩在 -gearH
    m.rotation.y = -Math.PI / 2; m.scale.setScalar(k); m.updateMatrixWorld(true);
    const hide = []; m.traverse(o => { if (H.hide.test(o.name || '')) hide.push(o); }); for (const o of hide) o.removeFromParent();
    m.updateMatrixWorld(true);
    const bb = new THREE.Box3().setFromObject(m);
    m.position.set(0, -spec.gearH - bb.min.y, (0 - spec.zc) * k - bb.min.z);
    root.add(m); m.updateMatrixWorld(true);
    // 依名稱找零件（含整組底下的所有網格）
    const find = re => { const out = []; m.traverse(o => { if (re.test(o.name || '') && !out.some(p => { let q = o.parent; while (q) { if (q === p) return true; q = q.parent; } return false; })) out.push(o); }); return out; };
    const meshes = nodes => { const out = []; for (const n of nodes) n.traverse(o => { if (o.isMesh) out.push(o); }); return out; };
    const cx = o => new THREE.Box3().setFromObject(o).getCenter(new THREE.Vector3()).x;
    const pivot = (list, A) => { const p = new THREE.Group(); p.position.copy(A); root.add(p); p.updateMatrixWorld(true); for (const o of list) p.attach(o); return p; };
    // 鉸鏈：前緣（方向舵以下緣到上緣）；frac>0 為全動翼面的轉軸位置
    const hinge = (list, up, frac = 0) => {
      const V = [], v = new THREE.Vector3();
      for (const o of meshes(list)) { const p = o.geometry.attributes.position; for (let i = 0; i < p.count; i++) V.push(v.fromBufferAttribute(p, i).applyMatrix4(o.matrixWorld).clone()); }
      if (!V.length) return null;
      const s = up ? (p => p.y) : (p => Math.abs(p.x)), lo = Math.min(...V.map(s)), hi = Math.max(...V.map(s)), r = hi - lo || 1;
      const end = sel => { const Q = V.filter(sel), z0 = Math.min(...Q.map(p => p.z)), z1 = Math.max(...Q.map(p => p.z)), p = Q.reduce((a, b) => b.z < a.z ? b : a); return new THREE.Vector3(p.x, p.y, z0 + (z1 - z0) * frac); };
      const A = end(p => s(p) < lo + r * .15), B = end(p => s(p) > hi - r * .15), ax = B.clone().sub(A).normalize();
      if (up ? ax.y < 0 : ax.x < 0) ax.negate();
      return { piv: pivot(list, A), ax, side: Math.sign(A.x) || 1 };
    };
    for (const [grp, re, up, frac] of [['ail', H.ail, 0, 0], ['stab', H.stab, 0, .3], ['stab', H.elev, 0, 0], ['rud', H.rud, 1, 0]]) if (re) for (const o of find(re)) { const h = hinge([o], up, frac); if (h) P[grp].push(h); }
    if (H.sweep) for (const [s, re] of [[-1, H.sweep.L], [1, H.sweep.R]]) {
      const L = find(re), wing = L.find(o => /^Wing/.test(o.name)); if (!wing) continue;
      const V = [], v = new THREE.Vector3(); for (const o of meshes([wing])) { const p = o.geometry.attributes.position; for (let i = 0; i < p.count; i++) V.push(v.fromBufferAttribute(p, i).applyMatrix4(o.matrixWorld).clone()); }
      const xin = Math.min(...V.map(p => Math.abs(p.x))), root2 = V.filter(p => Math.abs(p.x) < xin + .05 * k * 12);
      const A = root2.reduce((a, b) => a.add(b), new THREE.Vector3()).divideScalar(root2.length);
      P.sweep.push({ piv: pivot(L, A), s });
    }
    if (H.prop) for (const o of find(H.prop)) {
      const c = new THREE.Box3().setFromObject(o).getCenter(new THREE.Vector3()), p = pivot([o], c); P.prop.push(p);
      const R = new THREE.Box3().setFromObject(o).getSize(new THREE.Vector3()).y / 2;
      disc = new THREE.Mesh(new THREE.CircleGeometry(R, 40), new THREE.MeshBasicMaterial({ color: 0x222222, transparent: true, opacity: 0, side: THREE.DoubleSide, depthWrite: false })); disc.position.copy(c); root.add(disc);
    }
    m.traverse(o => { if (H.flame && H.flame.test(o.name || '')) { P.flame.push(o); o.visible = false; } });
    P.gear = find(H.gear).filter(o => !NOGEAR.test(o.name));
    if (H.pilot && fallback.cockpit) root.add(fallback.cockpit);   // 借用程式產生的飛行員與座椅
    root.remove(fallback.group);
    ready = true;
    window.dispatchEvent(new CustomEvent('hifi-ready', { detail: spec.key }));
  }).catch(e => console.warn('hifi', spec.key, e));
  return {
    group: root, hifi: true,
    update(c, rpm, dt) {
      if (!ready) return fallback.update(c, rpm, dt);
      for (const p of P.ail) p.piv.quaternion.setFromAxisAngle(p.ax, -p.side * c.ail * H.ailMax * D);
      for (const p of P.stab) p.piv.quaternion.setFromAxisAngle(p.ax, (-c.ele * H.stabMax - p.side * c.ail * (H.tailMax || 0)) * D);
      for (const p of P.rud) p.piv.quaternion.setFromAxisAngle(p.ax, c.rud * H.rudMax * D);
      for (const p of P.sweep) p.piv.rotation.y = -p.s * (c.sweep || 0);
      for (const p of P.prop) p.rotation.z -= Math.min(rpm, 40) * dt;  // 高轉速時改用模糊槳盤
      if (disc) disc.material.opacity = Math.min(.26, Math.max(0, (rpm - 20) / 60));
      const f = Math.max(0, (rpm / 1500 - .82) / .18);
      for (const o of P.flame) o.visible = f > .05;
      const gk = c.gear ?? 1; for (const o of P.gear) o.visible = gk > .5;
    },
  };
}
