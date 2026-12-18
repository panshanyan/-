// Windows 外殼：載入與手機版相同的遊戲
const { app, BrowserWindow, Menu, shell, powerSaveBlocker, protocol, session, ipcMain } = require('electron');
const { Updater } = require('./updater');
const path = require('path'), fs = require('fs');
app.commandLine.appendSwitch('force_high_performance_gpu');      // 雙顯卡筆電用獨立顯卡
app.commandLine.appendSwitch('autoplay-policy', 'no-user-gesture-required');
app.setPath('userData', path.join(app.getPath('appData'), 'RCFlightSim')); // 固定資料夾：安裝版與免安裝版共用設定
protocol.registerSchemesAsPrivileged([{ scheme: 'rcsim', privileges: { standard: true, secure: true, supportFetchAPI: true } }]); // 固定來源，設定不受安裝路徑影響
const test = process.env.RCSIM_TEST;                              // 自動測試：結果與截圖輸出到此資料夾
if (test) app.commandLine.appendSwitch('enable-unsafe-swiftshader');
if (!test && !app.requestSingleInstanceLock()) app.quit();

let win;
app.on('second-instance', () => { if (win) { if (win.isMinimized()) win.restore(); win.focus(); } });
app.whenReady().then(() => {
  Menu.setApplicationMenu(null);
  // 遊戲檔案：rcsim://game/路徑 → 已下載的新版或內建版本
  const upd = new Updater(__dirname, app.getPath('userData'));
  const MIME = { html: 'text/html; charset=utf-8', json: 'application/json', glb: 'model/gltf-binary', js: 'text/javascript' };
  protocol.handle('rcsim', req => {
    const p = decodeURIComponent(new URL(req.url).pathname).replace(/^\/+/, '') || 'index.html', f = upd.file(p);
    if (!f) return new Response('', { status: 404 });
    return new Response(fs.readFileSync(f), { headers: { 'content-type': MIME[p.split('.').pop()] || 'application/octet-stream', 'cache-control': 'no-cache' } });
  });
  ipcMain.on('upd', (e, cmd) => {
    if (cmd === 'status') { e.returnValue = upd.status(); return; }
    if (cmd === 'start') upd.check();
    if (cmd === 'apply') { upd.apply(); win.loadURL('rcsim://game/'); }
    if (cmd === 'shell' && upd.shellUrl) shell.openExternal(upd.shellUrl);
  });
  if (!test) { upd.check(); setInterval(() => upd.check(), 30 * 60 * 1000); }
  win = new BrowserWindow({
    width: 1366, height: 768, minWidth: 900, minHeight: 480, backgroundColor: '#05080c', title: 'RC 飛行模擬', show: false,
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, nodeIntegration: false, sandbox: true },
  });
  win.once('ready-to-show', () => { win.maximize(); win.show(); });
  win.loadURL('rcsim://game/');
  win.on('close', () => session.defaultSession.flushStorageData());
  win.on('blur', () => { if (!test) win.webContents.executeJavaScript('window.__pause&&__pause()').catch(() => {}); });
  win.webContents.setWindowOpenHandler(({ url }) => { if (/^https:/.test(url)) shell.openExternal(url); return { action: 'deny' }; });
  win.webContents.on('will-navigate', (e, url) => { if (!url.startsWith('rcsim:')) e.preventDefault(); });
  win.webContents.on('before-input-event', (e, k) => {
    if (k.type !== 'keyDown') return;
    if (k.key === 'F11') { win.setFullScreen(!win.isFullScreen()); e.preventDefault(); }
  });
  powerSaveBlocker.start('prevent-display-sleep');
  if (test) runTest().catch(e => { fs.writeFileSync(path.join(test, 'result.json'), JSON.stringify({ err: String(e) })); app.exit(1); });
});
app.on('window-all-closed', () => app.quit());

async function runTest() {
  const js = s => win.webContents.executeJavaScript(s), wait = ms => new Promise(r => setTimeout(r, ms)), shot = async n => fs.writeFileSync(path.join(test, n), (await win.webContents.capturePage()).toPNG());
  const errs = []; win.webContents.on('console-message', (e, l, m) => { const t = e.message ?? m, v = e.level ?? l; if (v === 'error' || v === 3) errs.push(t); });
  await new Promise(r => win.webContents.once('did-finish-load', r)); await wait(6000);
  const saved = await js('JSON.parse(localStorage.getItem("rcsim")||"{}").plane||"none"');
  await js('document.getElementById("mFree").click()'); await wait(25000); await js('document.querySelector("[data-k=f22]").click()'); await wait(4000); await shot('hangar.png');
  await js('document.getElementById("hgGo").click()'); await wait(1500);
  // 用真正的鍵盤事件測：F 空中開始、W 加油門、→ 副翼
  const key = (k, d) => win.webContents.sendInputEvent({ type: d ? 'keyDown' : 'keyUp', keyCode: k });
  win.focus(); key('F', 1); key('F', 0); await wait(2500); key('W', 1); await wait(1500); key('W', 0); key('Right', 1); await wait(2500);
  const r = await js('(()=>{const f=__dbg.fm;return{plane:f.spec.name,kmh:f.airspeed*3.6,alt:f.pos.y,bank:f.euler().z*57.3,thr:__dbg.input.thr,ail:__dbg.input.ail,crash:f.crashInfo,w:innerWidth,h:innerHeight,pc:document.body.classList.contains("pc"),gl:__dbg.renderer.getContext().getParameter(7938)}})()');
  await shot('fly.png'); key('Right', 0); key('Escape', 1); key('Escape', 0); await wait(1500); r.menu = await js('document.getElementById("menu").classList.contains("show")');
  await js('document.getElementById("kbHelp").scrollIntoView({block:"center"})'); await wait(500); await shot('menu.png');
  fs.writeFileSync(path.join(test, 'result.json'), JSON.stringify({ saved, data: app.getPath('userData'), errs, ...r }, null, 1)); session.defaultSession.flushStorageData(); await wait(1000); app.quit();
}
