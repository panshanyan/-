// 高擬真機模：FlightGear 開源機模轉成的 GLB（授權見 web/models/README.md）
// 模型是 models/ 底下的獨立檔案，選到才下載解碼（App 自動更新時只需下載有變動的模型）；載入前先顯示程式產生的外型，載好後自動替換；物理不受影響
// 所有模型座標：機頭朝 -X、上 +Y、左翼 +Z（FlightGear 慣例）
import * as THREE from 'three';
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { toCreasedNormals, mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import { LIVERY } from './livery.js';

const NOGEAR = /door|bay|flap|well|indexer|seal|hose/i;
export const HIFI = {
  f16: { file: 'f16.glb', credit: '機模：FlightGear F-16 團隊（GPL v2）', hide: /^(Chute|Box|BoxLeft|BoxRight|FanRHighSpeed|FanR|RNLAF_Tailroot|Rect)$/, flame: /^(ExternalFlame|InternalFlame|Afetrburner)/, gear: /^LandingGear$/,
    ail: /Aileron|Flap$/, stab: /HorizonTail/, rud: /^Rudder/, ailMax: 21, stabMax: 25, tailMax: 5, rudMax: 30, pilot: 1, canopy: /^CanopyForwardOutside$/ },
  f18: { file: 'f18.glb', credit: '機模：FlightGear F/A-18C（SammySkycrafts）', hide: /puff|shadow/i, flame: /flame|burner/i, gear: /^(FrontGear|FrontWheels|LeftRearWheel|RightRearWheel|LeftGear|RightGear|.*MainGear.*)$/,
    ail: /^(Left|Right)Aileron$/, stab: /^(Left|Right)Stabilizer$/, rud: /^(Left|Right)Rudder$/, ailMax: 25, stabMax: 22, tailMax: 6, rudMax: 30, pilot: 1 },
  f14: { file: 'f14.glb', credit: '機模：FlightGear F-14B（Alexis Bory、Richard Harrison）', hide: /^(Ladder|gear-indexer)/, flame: /flame|burner/i, gear: /^(MainWheel[LR]|NsWheel|MnGrStrut.*|NsGearStrut.*|WheelBrake.*)$/,
    stab: /^Stabilator[LR]$/, rud: /^Rudder[LR]$/, stabMax: 22, tailMax: 12, rudMax: 30, pilot: 1,
    sweep: { L: /^(WingL|Flap\dL|FlapSeal\dL|Flap\dBrowL|Spoiler\dL)(_\d+)?$/, R: /^(WingR|Flap\dR|FlapSeal\dR|Flap\dBrowR|Spoiler\dR)(_\d+)?$/ } },
  f5e: { file: 'f5e.glb', credit: '機模：FlightGear 巴西 F-5E（CC BY-NC-SA 3.0／GPL）', hide: /^disk$/, flame: /flame|burner/i, gear: /^([LR]MainGearStrut|[LR]MainTire|NGear(Fork|Strut|Tire)).*$/,
    ail: /^[LR]Aileron$/, stab: /^[LR]HStab$/, rud: /^Rudder$/, ailMax: 22, stabMax: 20, tailMax: 0, rudMax: 30 },
  f4u: { file: 'f4u.glb', credit: '機模：FlightGear F4U（GPL v2）', hide: /^(pdisk|transparent)$/, gear: /^(gearleg.*|gearp\d[LR]|gearsc.*|gearcylinder[LR]|wheel1?[LR]|tailgear\d|tailwheel1?)$/,
    ail: /^aileron\.?[LR]$/, elev: /^elevator[LR]$/, rud: /^rudder$/, prop: /^prop$/, ailMax: 20, stabMax: 24, rudMax: 28, pilot: 1 },
  f104: { file: 'f104.glb', credit: '機模：FlightGear F-104S（Megaf，GPL v2），塗裝為台灣空軍風格', livery: 1,
    gear: /^(Torus|front_wheel.*|fork_bracket|front_fork.*|rear_wheel_cart.*|wheel_rim.*|Cube03[0-4]|Cylinder04[56]|BezierCurve003|Object|rear_landing_gear_light.*)$/,
    ail: /^aileron[LR]$/, stab: /^stabilizer[LR]$/, rud: /^rudder$/, ailMax: 20, stabMax: 18, tailMax: 0, rudMax: 25 },
  p51: { file: 'p51.glb', credit: '機模：FlightGear P-51D（Hal Van Engel，GPL v2）', propOne: 1,
    gear: /^(mainWheel(Left|Right)|lowerStrut.*|upperStrut.*|tailWheel|tailWheelKnuckle|tailWheelSpinleAssembly)$/,
    ail: /^aileron(Left|Right)$/, elev: /^elevator$/, rud: /^rudder$/, prop: /^(propBlade\d|spinner)$/, ailMax: 17, stabMax: 24, rudMax: 28 },
  f22: { file: 'f22.glb', credit: '機模：FlightGear F-22（FGUK，GPL v2）', fixAlpha: 1, gear: /Gear|Wheel|wheel|gear-axl/,
    ail: /^(left|right)-aileron/, stab: /^(left|right)-elevator/, rud: /^(left|right)-rudder$/, ailMax: 22, stabMax: 25, tailMax: 8, rudMax: 30 },
  c130: { file: 'c130.glb', credit: '機模：FlightGear C-130（Op-RedFlag，GPL v2），塗裝為國軍風格', livery: 1, hide: /^cables$/, gear: /^roue/,
    ail: /^aileron[DG]$/, elev: /^profondeur$/, rud: /^direction$/, prop: /^prop[1-4]$/, ailMax: 20, stabMax: 24, rudMax: 28 },
  c119: { file: 'c119.glb', credit: '機模：FlightGear C-119（FGMEMBERS，GPL v2），塗裝為國軍風格', livery: 1, hide: /^((propblur|propdisc)[DG]|cables|antennes)$/, gear: /^roue[ADG]$/,
    ail: /^aileron[DG]$/, elev: /^profondeur$/, rud: /^direction[DG]$/, prop: /^helice[DG]$/, ailMax: 20, stabMax: 24, rudMax: 28 },
};

const cache = {}, D = Math.PI / 180;
// 讀二進位檔：一般用 fetch；從 file:// 開啟（測試）時 fetch 不能用，改用 XHR
const getBin = url => fetch(url).then(r => { if (!r.ok) throw new Error(url + ' ' + r.status); return r.arrayBuffer(); })
  .catch(() => new Promise((ok, no) => { const x = new XMLHttpRequest(); x.open('GET', url); x.responseType = 'arraybuffer'; x.onload = () => x.response && (x.status === 200 || x.status === 0) ? ok(x.response) : no(new Error(url + ' ' + x.status)); x.onerror = () => no(new Error(url)); x.send(); }));
function load(key) {
  if (!cache[key]) cache[key] = new Promise((ok, no) => {
    getBin((window.__modelBase || 'models/') + HIFI[key].file).then(b => new GLTFLoader().parse(b, '', g => ok(g.scene), no), no);
  });
  return cache[key];
}

// 把一群網格依材質合併成 container 底下的幾個網格（座標換算到 container），原網格移除
const _m = new THREE.Matrix4(), _inv = new THREE.Matrix4();
function merge(container, list) {
  container.updateMatrixWorld(true); _inv.copy(container.matrixWorld).invert();
  const groups = new Map();
  for (const o of list) {
    if (!o.isMesh || !o.parent) continue;
    o.updateWorldMatrix(true, false);
    let g = o.geometry.index ? o.geometry.toNonIndexed() : o.geometry.clone();
    g.applyMatrix4(_m.multiplyMatrices(_inv, o.matrixWorld));
    for (const k of Object.keys(g.attributes)) if (k !== 'position' && k !== 'normal' && k !== 'uv') g.deleteAttribute(k);
    g.morphAttributes = {};
    const key = o.material.uuid + '|' + Object.keys(g.attributes).sort().join();
    if (!groups.has(key)) groups.set(key, { mat: o.material, list: [], cast: false, order: o.renderOrder });
    const G = groups.get(key); G.list.push(g); G.cast = G.cast || o.castShadow;
    // 網格底下若還掛著其他零件，換成空節點保留它們
    if (o.children.length) { const e = new THREE.Object3D(); e.name = o.name; e.position.copy(o.position); e.quaternion.copy(o.quaternion); e.scale.copy(o.scale); o.parent.add(e); while (o.children.length) e.add(o.children[0]); }
    o.removeFromParent();
  }
  for (const G of groups.values()) {
    const geo = mergeGeometries(G.list, false); if (!geo) { console.warn('merge failed', G.mat.name, G.list.map(g => Object.keys(g.attributes).map(k => k + g.attributes[k].itemSize + (g.attributes[k].normalized ? 'n' : '') + g.attributes[k].array.constructor.name).join()).join(' / ')); continue; }
    const mm = new THREE.Mesh(geo, G.mat); mm.castShadow = G.cast; mm.receiveShadow = !G.mat.transparent; mm.renderOrder = G.order;
    container.add(mm);
  }
}

export function buildHifi(spec, fallback) {
  const H = HIFI[spec.key], root = new THREE.Group(), P = { ail: [], stab: [], rud: [], flame: [], gear: [], sweep: [], prop: [] };
  root.add(fallback.group);
  let ready = false; const discs = [];
  load(spec.key).then(src => {
    // 所有轉軸、對齊都在飛機自身座標計算：載入完成時飛機可能已經擺在跑道或空中，先暫時移回原點，最後放回
    const par = root.parent, pos = root.position.clone(), quat = root.quaternion.clone(), scl = root.scale.clone();
    if (par) par.remove(root);
    root.position.set(0, 0, 0); root.quaternion.identity(); root.scale.set(1, 1, 1); root.updateMatrixWorld(true);
    const m = src.clone(true);
    // 材質：同一個原始材質只調整一次；屬性完全相同的材質共用一個（之後才能合併成少數幾次繪製）
    const byOld = new Map(), bySig = new Map();
    const sig = t => [t.color.getHex(), t.map ? t.map.uuid : '', t.transparent, t.opacity.toFixed(3), t.roughness, t.metalness, t.emissive ? t.emissive.getHex() : 0, t.emissiveMap ? t.emissiveMap.uuid : '', t.side, t.depthWrite].join('|');
    m.traverse(o => {
      if (!o.isMesh) return;
      o.geometry = toCreasedNormals(o.geometry, 38 * D);
      const old = o.material;
      if (byOld.has(old)) { const t = byOld.get(old); o.material = t; o.castShadow = o.receiveShadow = !t.transparent; if (t.transparent) o.renderOrder = 2; return; }
      let mat = old.clone();
      if (H.fixAlpha && mat.transparent && mat.opacity < .02) Object.assign(mat, { transparent: false, opacity: 1 });  // 原檔透明度誤設為 0 的材質
      const glass = /glass|canopy.*in|trans/i.test(old.name) || (mat.transparent && mat.opacity < .8);
      if (glass) Object.assign(mat, { transparent: true, opacity: Math.max(.22, Math.min(.4, mat.opacity)), roughness: .03, metalness: .3, envMapIntensity: 2.2, depthWrite: false });
      else if (!/light|emissive/i.test(old.name) && !mat.transparent) { Object.assign(mat, { roughness: .58, metalness: .12, envMapIntensity: .9 }); if (mat.map) mat.color.multiplyScalar(.85); }
      if (!mat.transparent) mat.side = THREE.DoubleSide;   // 原始模型有些面方向相反
      const k = sig(mat); if (bySig.has(k)) mat = bySig.get(k); else bySig.set(k, mat);
      byOld.set(old, mat);
      o.material = mat; o.castShadow = o.receiveShadow = !mat.transparent;
      if (mat.transparent) o.renderOrder = 2;
    });
    if (H.livery) LIVERY[spec.key](m);   // 沒有貼圖的模型自己上塗裝
    // 機頭朝 -Z、左翼朝 -X；機頭對齊 Z(0)、輪子踩在 -gearH
    m.rotation.y = -Math.PI / 2; m.updateMatrixWorld(true);
    // 縮放：仿真機型照設計比例；其他（C-119）照機身長度
    let k = spec.design ? 1 / spec.design.k : 0;
    if (!k) { const b0 = new THREE.Box3().setFromObject(m); k = spec.length / (b0.max.z - b0.min.z); }
    m.scale.setScalar(k); m.updateMatrixWorld(true);
    const hide = []; m.traverse(o => { if (H.hide && H.hide.test(o.name || '')) hide.push(o); }); for (const o of hide) o.removeFromParent();
    m.updateMatrixWorld(true);
    const bb = new THREE.Box3().setFromObject(m);
    m.position.set(0, -spec.gearH - bb.min.y, (spec.design ? (0 - spec.zc) * k : spec.noseZ) - bb.min.z);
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
    // 同一片舵面若拆成好幾個網格（名稱只差 _0、_1），合成一組一起轉
    const groups = re => { const g = {}; for (const o of find(re)) (g[o.name.replace(/_\d+$/, '')] ||= []).push(o); return Object.values(g); };
    for (const [grp, re, up, frac] of [['ail', H.ail, 0, 0], ['stab', H.stab, 0, .3], ['stab', H.elev, 0, 0], ['rud', H.rud, 1, 0]]) if (re) for (const L of groups(re)) { const h = hinge(L, up, frac); if (h) { h.piv.name = grp + (h.side > 0 ? 'R' : 'L') + P[grp].length; h.piv.userData = { axis: h.ax.toArray(), side: h.side }; P[grp].push(h); } }   // 名稱與轉軸給匯出（Godot 版）用
    if (H.sweep) for (const [s, re] of [[-1, H.sweep.L], [1, H.sweep.R]]) {
      const L = find(re), wing = L.find(o => /^Wing/.test(o.name)); if (!wing) continue;
      const V = [], v = new THREE.Vector3(); for (const o of meshes([wing])) { const p = o.geometry.attributes.position; for (let i = 0; i < p.count; i++) V.push(v.fromBufferAttribute(p, i).applyMatrix4(o.matrixWorld).clone()); }
      const xin = Math.min(...V.map(p => Math.abs(p.x))), root2 = V.filter(p => Math.abs(p.x) < xin + .05 * k * 12);
      const A = root2.reduce((a, b) => a.add(b), new THREE.Vector3()).divideScalar(root2.length);
      P.sweep.push({ piv: pivot(L, A), s });
    }
    // 螺旋槳：每個符合的零件各自一組；propOne 表示槳葉與槳帽分開存檔，全部合成一組
    if (H.prop) for (const L of (H.propOne ? [find(H.prop)] : find(H.prop).map(o => [o]))) {
      if (!L.length) continue;
      const bx = new THREE.Box3(); for (const o of L) bx.expandByObject(o);
      const c = bx.getCenter(new THREE.Vector3()), p = pivot(L, c); P.prop.push(p);
      const R = bx.getSize(new THREE.Vector3()).y / 2;
      const disc = new THREE.Mesh(new THREE.CircleGeometry(R, 40), new THREE.MeshBasicMaterial({ color: 0x222222, transparent: true, opacity: 0, side: THREE.DoubleSide, depthWrite: false })); disc.position.copy(c); root.add(disc); discs.push(disc);
    }
    m.traverse(o => { if (H.flame && H.flame.test(o.name || '')) { P.flame.push(o); o.visible = false; } });
    P.gear = find(H.gear).filter(o => !NOGEAR.test(o.name));
    if (H.pilot && fallback.cockpit) {   // 借用程式產生的飛行員與座椅
      const ck = fallback.cockpit; root.add(ck);
      const cn = H.canopy && find(H.canopy)[0];
      if (cn) {   // 依模型座艙罩的位置大小擺進去：前後對齊座艙罩中段，頭頂在罩頂下方
        for (const o of [...ck.children]) if (o.userData.panel) o.removeFromParent();   // 儀表板、抬頭顯示器用模型自己的
        const cb = new THREE.Box3().setFromObject(cn); ck.updateMatrixWorld(true); const kb = new THREE.Box3().setFromObject(ck);
        const f = Math.min(1, (cb.max.z - cb.min.z) * .62 / (kb.max.z - kb.min.z));
        ck.scale.multiplyScalar(f); ck.updateMatrixWorld(true); const k2 = new THREE.Box3().setFromObject(ck);
        ck.position.x += (cb.min.x + cb.max.x) / 2 - (k2.min.x + k2.max.x) / 2;
        ck.position.z += (cb.min.z * .45 + cb.max.z * .55) - (k2.min.z + k2.max.z) / 2;
        ck.position.y += cb.max.y - (cb.max.y - cb.min.y) * .12 - k2.max.y;
      }
    }
    // 手機效能：不會動的零件依材質合併成少數幾塊（原本數百個零件＝數百次繪製）；舵面、螺旋槳、起落架各自合併
    const gearG = new THREE.Group(); gearG.name = 'gear'; m.add(gearG);
    merge(gearG, meshes(P.gear)); P.gear = [gearG];
    const skip = new Set(); for (const o of P.flame) o.traverse(c => skip.add(c));
    merge(m, meshes([m]).filter(o => !skip.has(o) && !gearG.children.includes(o)));
    for (const p of [...P.ail, ...P.stab, ...P.rud, ...P.sweep]) merge(p.piv, meshes([p.piv]));
    for (const p of P.prop) merge(p, meshes([p]));
    root.remove(fallback.group);
    root.position.copy(pos); root.quaternion.copy(quat); root.scale.copy(scl);
    if (par) par.add(root);
    root.updateMatrixWorld(true);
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
      for (const d of discs) d.material.opacity = Math.min(.26, Math.max(0, (rpm - 20) / 60));
      const f = Math.max(0, (rpm / 1500 - .82) / .18);
      for (const o of P.flame) o.visible = f > .05;
      const gk = c.gear ?? 1; for (const o of P.gear) o.visible = gk > .5;
    },
  };
}
