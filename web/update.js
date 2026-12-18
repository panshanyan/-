// 自動更新提示：App 外殼（Android／電腦版）在背景檢查與下載，這裡只顯示狀態
// 外殼提供 window.RCNative：status() 回傳 JSON 字串；startUpdate()、apply()、installShell()
// 只在首頁或機庫顯示，飛行中不打擾
const $ = id => document.getElementById(id);
const N = window.RCNative, B = window.__build || { v: 0 };
const mb = b => (b / 1048576).toFixed(b > 1e7 ? 0 : 1) + ' MB';
let hidden = '', last = '';

function read() { try { return N && N.status ? JSON.parse(N.status()) : null; } catch (e) { return null; } }

function view(s) {
  if (!s) return null;
  if (s.shell === 'ready') return { k: 'shell' + s.shellV, t: 'App 外殼有新版，需要安裝一次', b: '安裝', go: () => N.installShell() };
  if (s.shell === 'available') return { k: 'shellA' + s.shellV, t: 'App 外殼有新版 v' + s.shellV, b: '下載', go: () => N.installShell() };
  if (s.state === 'available') return { k: 'av' + s.latest, t: '有新版 v' + s.latest + '（' + mb(s.size) + '），目前是行動網路', b: '下載', go: () => N.startUpdate() };
  if (s.state === 'downloading') return { k: 'dl' + s.latest, t: '正在下載新版 v' + s.latest + '… ' + Math.round(100 * s.done / Math.max(1, s.size)) + '%', b: '' };
  if (s.state === 'ready') return { k: 'ok' + s.latest, t: '新版 v' + s.latest + ' 已下載，下次開啟自動套用', b: '立即套用', go: () => N.apply() };
  return null;
}

function tick() {
  const s = read(), cur = s && s.cur ? s.cur : B.v;
  $('verTxt').textContent = cur ? '版本 v' + cur : '';
  const idle = $('home').classList.contains('show') || $('hangar').classList.contains('show');
  const w = view(s), el = $('upd');
  if (!w || !idle || hidden === w.k) { el.classList.remove('show'); return; }
  if (last !== w.k + w.t) { $('updT').textContent = w.t; $('updB').textContent = w.b; $('updB').onclick = w.go || null; last = w.k + w.t; }
  $('updX').onclick = () => { hidden = w.k; el.classList.remove('show'); };
  el.classList.add('show');
}

export function startUpdateUi() { tick(); setInterval(tick, 1500); }
