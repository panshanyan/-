// 選飛機的機庫：真正的 3D 飛機放在地上，可拖曳旋轉、左右切換，下方是每架的縮圖
import * as THREE from 'three';

const $ = id => document.getElementById(id);
// 極速（m/s）取自 test/flight.mjs 的測試結果；其餘為主觀評分
import { DESIGNS } from './designs.js';
import { HIFI } from './hifi.js';
const VMAX = {trainer: 20.3, sport: 24.3, glider: 22, c119: 24.3, f16: 37.5, f18: 39.1, f14: 38.7, f22: 39.7, j20: 40.8, j10: 37.8, f104: 39.8, f5e: 36, f4u: 24.6, p51: 26.1, c130: 24.3};
export const CATS = [['all', '全部'], ['basic', '基本'], ['prop', '螺旋槳戰機'], ['jet', '噴射機'], ['cargo', '運輸機']];
export const INFO = {
  trainer: { desc: '上單翼教練機，反應溫和、失速也不兇。教學和考照都用這架。', easy: 90, agile: 35, cat: 'basic' },
  sport: { desc: '全翼展大副翼、50° 舵角、推力是重量的 2 倍多，可以吊機、刀鋒飛行。切到手動模式才能發揮。', easy: 20, agile: 100, cat: 'basic' },
  glider: { desc: '翼展長、阻力小，關掉油門還能飄很久。轉彎要提早壓。', easy: 65, agile: 18, cat: 'basic' },
  c119: { desc: '雙發雙尾桁運輸機。又重又大，加速和減速都慢，進場要提早準備。', easy: 50, agile: 30, cat: 'cargo' },
};
for (const [k, d] of Object.entries(DESIGNS)) INFO[k] = { desc: d.desc, easy: d.easy, agile: d.agile, cat: d.cat };
const level = e => e >= 80 ? '入門' : e >= 55 ? '中級' : e >= 30 ? '進階' : '高手';

export function createHangar({ renderer, env, planes, build, paints, cfg, save }) {
  const keys = Object.keys(planes), scene = new THREE.Scene(), cam = new THREE.PerspectiveCamera(30, 2, 0.05, 60);
  scene.environment = env; scene.environmentIntensity = 0.75;
  scene.fog = new THREE.Fog(0x3d5670, 7, 17);
  // 傍晚停機坪：天空漸層＋水泥地
  const sky = new THREE.Mesh(new THREE.SphereGeometry(40, 32, 16), new THREE.ShaderMaterial({
    side: THREE.BackSide, depthWrite: false, fog: false,
    vertexShader: 'varying vec3 p; void main(){ p = position; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.); }',
    fragmentShader: 'varying vec3 p; void main(){ float h = normalize(p).y; vec3 c = mix(vec3(.93,.62,.36), vec3(.36,.50,.62), smoothstep(-.02,.16,h)); c = mix(c, vec3(.05,.13,.27), smoothstep(.10,.55,h)); c = mix(vec3(.20,.24,.28), c, smoothstep(-.03,.0,h)); gl_FragColor = vec4(c, 1.); }',
  }));
  scene.add(sky);
  const floorTex = (() => {
    const c = document.createElement('canvas'); c.width = c.height = 512; const g = c.getContext('2d');
    g.fillStyle = '#747d85'; g.fillRect(0, 0, 512, 512);
    let s = 3; const R = () => (s = (s * 16807) % 2147483647) / 2147483647;
    for (let i = 0; i < 5000; i++) { const v = 95 + R() * 60 | 0; g.fillStyle = `rgba(${v},${v + 5},${v + 10},.35)`; g.fillRect(R() * 512, R() * 512, 2 + R() * 3, 2); }
    g.strokeStyle = 'rgba(25,32,40,.75)'; g.lineWidth = 5; g.strokeRect(0, 0, 512, 512);
    g.strokeStyle = 'rgba(230,236,240,.22)'; g.lineWidth = 2; for (const k of [256]) { g.beginPath(); g.moveTo(k, 0); g.lineTo(k, 512); g.moveTo(0, k); g.lineTo(512, k); g.stroke(); }
    const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.wrapS = t.wrapT = THREE.RepeatWrapping; t.repeat.set(36, 36); t.anisotropy = 8; return t;
  })(); // 一張 = 1 m，細線切成 50 cm
  const floor = new THREE.Mesh(new THREE.PlaneGeometry(36, 36), new THREE.MeshStandardMaterial({ map: floorTex, roughness: 0.75, metalness: 0.05 }));
  floor.rotation.x = -Math.PI / 2; floor.receiveShadow = true; scene.add(floor);
  const key = new THREE.DirectionalLight(0xffd9b0, 3.2); key.position.set(-3, 3.4, -2.4); key.castShadow = true;
  key.shadow.mapSize.set(1024, 1024); Object.assign(key.shadow.camera, { left: -1.6, right: 1.6, top: 1.6, bottom: -1.6, near: 0.5, far: 10 }); key.shadow.bias = -0.0006; key.shadow.normalBias = 0.01;
  const fill = new THREE.DirectionalLight(0x9cc4ff, 0.9); fill.position.set(3, 2, 2.5);
  scene.add(key, fill);
  // 低畫質沒有即時陰影時，用柔邊貼圖墊在機腹下
  const sc = document.createElement('canvas'); sc.width = sc.height = 128; { const g = sc.getContext('2d'), a = g.createRadialGradient(64, 64, 4, 64, 64, 64); a.addColorStop(0, 'rgba(0,0,0,.55)'); a.addColorStop(1, 'rgba(0,0,0,0)'); g.fillStyle = a; g.fillRect(0, 0, 128, 128); }
  const soft = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), new THREE.MeshBasicMaterial({ map: new THREE.CanvasTexture(sc), transparent: true, depthWrite: false })); soft.rotation.x = -Math.PI / 2; soft.position.y = 0.003; scene.add(soft);

  const models = {}, thumbs = {};
  let cat = 'all', queue = [], cur = cfg.plane, yaw = 0.7, pitch = 0.2, vel = 0, idle = 99, cb = {}, t = 0, slide = 0;
  const get = k => {
    if (!models[k]) { const m = build(planes[k], cfg.paint), g = new THREE.Group(); const s = planes[k], G = s.gear, gh = s.gearH ?? 0.14, rp = G.ty != null ? Math.atan2(G.ty + gh, G.nz - G.z) : 0;
      m.group.rotation.x = rp; m.group.position.y = gh * Math.cos(rp) - (rp ? G.z * Math.sin(rp) : 0); g.add(m.group); g.visible = false; scene.add(g); models[k] = { m, g }; }
    return models[k];
  };
  // 只留目前這架與上一架，其他釋放掉，避免手機記憶體累積
  const drop = k => { const o = models[k]; if (!o) return; scene.remove(o.g); o.g.traverse(x => { if (x.isMesh) { x.geometry.dispose(); for (const m of [].concat(x.material)) { m.map && m.map.dispose(); m.dispose(); } } }); delete models[k]; };
  const solo = k => { for (const n of keys) if (models[n]) models[n].g.visible = n === k; const s = planes[k]; soft.scale.set(s.span * 1.05, s.length * 1.1, 1); };

  function frame(k, aspect, x0, x1, y0, y1) { // 讓翼展落在畫面 x0~x1、y0~y1 的範圍（0~1）
    const s = planes[k], w = Math.max(Math.hypot(s.span, s.length) * 0.86, s.length * 1.2), tv = Math.tan(cam.fov * Math.PI / 360), th = tv * aspect;
    const d = Math.max(w / (2 * th * (x1 - x0)), (s.length * 0.5 + 0.28) / (2 * tv * (y1 - y0)));
    cam.position.set(Math.sin(yaw) * Math.cos(pitch) * d, Math.sin(pitch) * d + 0.16, -Math.cos(yaw) * Math.cos(pitch) * d);
    cam.lookAt(0, s.span * 0.07, 0);
    cam.aspect = aspect;
    const cx = (x0 + x1) / 2, cy = (y0 + y1) / 2;
    cam.setViewOffset(1000, 1000 / aspect, (0.5 - cx) * 1000 + slide * 300, (0.5 - cy) * 1000 / aspect, 1000, 1000 / aspect);
    cam.updateProjectionMatrix();
  }
  function shoot(k) {
    const c = thumbs[k] || (thumbs[k] = document.createElement('canvas')), W = 264, H = 124; c.width = W; c.height = H;
    get(k); solo(k);
    const keep = [yaw, pitch, slide]; yaw = 0.75; pitch = 0.24; slide = 0;
    const pr = renderer.getPixelRatio();
    renderer.setScissorTest(false); renderer.setViewport(0, 0, W / pr, H / pr); frame(k, W / H, 0.04, 0.96, 0.02, 0.98); renderer.render(scene, cam);
    c.getContext('2d').drawImage(renderer.domElement, 0, renderer.domElement.height - H, W, H, 0, 0, W, H);
    [yaw, pitch, slide] = keep;
  }
  const thumb = k => { if (!thumbs[k]) shoot(k); const c = document.createElement('canvas'); c.width = 264; c.height = 124; c.getContext('2d').drawImage(thumbs[k], 0, 0); return c; };

  function ui() {
    const s = planes[cur], I = INFO[cur];
    $('hgName').textContent = s.name; $('hgDesc').textContent = I.desc; $('hgCredit').textContent = HIFI[cur] ? HIFI[cur].credit : '';
    $('hgSpec').innerHTML = [['難度', level(I.easy)], ['翼展', `${(s.span * 100).toFixed(0)} cm`], ['機長', `${(s.length * 100).toFixed(0)} cm`], ['重量', `${s.mass.toFixed(1)} kg`], ['巡航', `${(s.vref * 3.6).toFixed(0)} km/h`], ['極速', `${(VMAX[cur] * 3.6).toFixed(0)} km/h`]].map(([a, b]) => `<dt>${a}</dt><dd>${b}</dd>`).join('');
    $('hgBars').innerHTML = [['好上手', I.easy], ['速度', VMAX[cur] / 42 * 100], ['靈活', I.agile]].map(([a, v]) => `<div class="hgBar">${a}<i style="--v:${v}%"></i></div>`).join('');
    const p = $('hgPaint'); p.innerHTML = '';
    if (s.detail === 'trainer') for (const [k, v] of Object.entries(paints)) {
      const b = document.createElement('button'); b.className = 'swatch' + (cfg.paint === k ? ' sel' : ''); b.style.background = '#' + v.c.toString(16).padStart(6, '0'); b.textContent = v.name;
      b.onclick = () => { cfg.paint = k; save(); drop('trainer'); get('trainer'); shoot('trainer'); solo(cur); strip(); ui(); };
      p.appendChild(b);
    }
    [...$('hgStrip').children].forEach(b => b.classList.toggle('sel', b.dataset.k === cur));
  }
  const list = () => keys.filter(k => cat === 'all' || INFO[k].cat === cat);
  function strip() {
    const tb = $('hgCats'); tb.innerHTML = '';
    for (const [c, t] of CATS) { const b = document.createElement('button'); b.textContent = t; b.className = c === cat ? 'sel' : ''; b.onclick = () => { cat = c; strip(); if (!list().includes(cur)) pick(list()[0]); else ui(); }; tb.appendChild(b); }
    const el = $('hgStrip'); el.innerHTML = ''; queue = [];
    for (const k of list()) {
      const b = document.createElement('button'); b.dataset.k = k;
      const c = document.createElement('canvas'); c.width = 264; c.height = 124; if (thumbs[k]) c.getContext('2d').drawImage(thumbs[k], 0, 0); else queue.push([k, c]);
      b.append(c, planes[k].name); b.onclick = () => pick(k, keys.indexOf(k) - keys.indexOf(cur)); el.appendChild(b);
    }
  }
  function pick(k, dir = 1) {
    if (k === cur) return;
    const old = cur; cur = k; get(k); solo(k); for (const n of Object.keys(models)) if (n !== cur && n !== old) drop(n); slide = -Math.sign(dir || 1); yaw = 0.7; pitch = 0.2; vel = 0; idle = 99; ui();
    const b = [...$('hgStrip').children].find(b => b.dataset.k === k), el = $('hgStrip'); if (b) el.scrollTo({ left: b.offsetLeft - el.clientWidth / 2 + b.offsetWidth / 2, behavior: 'smooth' });
  }
  // 高擬真模型背景載好後，重拍它的縮圖
  window.addEventListener('hifi-ready', e => { const k = e.detail; if (!thumbs[k]) return; delete thumbs[k]; const c = $('hgStrip').querySelector(`[data-k=${k}] canvas`); if (c) queue.push([k, c]); });
  const step = d => { const L = list(), i = L.indexOf(cur); pick(L[(i + d + L.length) % L.length], d); };
  $('hgPrev').onclick = () => step(-1); $('hgNext').onclick = () => step(1);
  window.addEventListener('keydown', e => { if (api.open && e.code === 'ArrowLeft') step(-1); if (api.open && e.code === 'ArrowRight') step(1); });
  $('hgStrip').addEventListener('wheel', e => { e.currentTarget.scrollLeft += e.deltaY + e.deltaX; e.preventDefault(); }, { passive: false }); // 滑鼠滾輪橫捲
  // 拖曳旋轉
  const root = $('hangar'); let drag = null;
  root.addEventListener('pointerdown', e => { if (e.target.closest('button,.hgStrip')) return; drag = [e.clientX, e.clientY, e.pointerId]; root.setPointerCapture(e.pointerId); vel = 0; });
  root.addEventListener('pointermove', e => { if (!drag || e.pointerId !== drag[2]) return; const dx = e.clientX - drag[0], dy = e.clientY - drag[1]; yaw -= dx * 0.009; vel = -dx * 0.009 * 60; pitch = Math.max(0.03, Math.min(1.35, pitch + dy * 0.006)); drag[0] = e.clientX; drag[1] = e.clientY; idle = 0; });
  for (const n of ['pointerup', 'pointercancel']) root.addEventListener(n, () => { drag = null; });

  const close = fn => { api.open = false; root.classList.remove('show'); document.body.classList.remove('inHangar'); fn && fn(); };
  $('hgGo').onclick = () => { cfg.plane = cur; save(); close(cb.onGo); };
  $('hgBack').onclick = () => close(cb.onBack);

  const api = {
    open: false, thumb,
    back: () => close(cb.onBack),
    resize() { },
    show(o) {
      cb = o; cur = cfg.plane; $('hgGo').textContent = o.go; slide = 0; yaw = 0.7; pitch = 0.2; idle = 99;
      if (cat !== 'all' && INFO[cur].cat !== cat) cat = 'all';
      get(cur); solo(cur); strip(); ui();
      const b = $('hgStrip').querySelector('.sel'); 
      root.classList.add('show'); document.body.classList.add('inHangar'); api.open = true; if (b) $('hgStrip').scrollLeft = b.offsetLeft - $('hgStrip').clientWidth / 2 + b.offsetWidth / 2;
    },
    render(dt) {
      // 縮圖一幀補一張，開頁不卡
      if (queue.length) { const [k, c] = queue.shift(); shoot(k); c.getContext('2d').drawImage(thumbs[k], 0, 0); if (k !== cur) drop(k); solo(cur); }
      t += dt; idle += dt; slide *= Math.exp(-9 * dt);
      if (!drag) { if (idle > 2.5) vel += (0.28 - vel) * Math.min(1, dt * 1.5); else vel *= Math.exp(-3 * dt); yaw += vel * dt; }
      const { m } = models[cur], a = Math.sin(t * 1.1) * 0.6;
      m.update({ ail: a, ele: Math.sin(t * 0.8) * 0.5, rud: Math.sin(t * 0.6) * 0.6, sweep: planes[cur].swing ? (0.5 - 0.5 * Math.cos(t * 0.5)) * planes[cur].swing.max : 0 }, 1.2, dt); // 舵面緩慢動作、槳慢轉
      const W = window.innerWidth, H = window.innerHeight, port = H > W;
      renderer.setScissorTest(false); renderer.setViewport(0, 0, W, H);
      port ? frame(cur, W / H, 0.05, 0.95, 0.30, 0.62) : frame(cur, W / H, 0.27, 0.77, 0.10, 0.76);
      renderer.render(scene, cam);
    },
  };
  return api;
}
