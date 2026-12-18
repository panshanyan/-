// 電腦版自動更新：和 Android 相同，從 GitHub Release 的 rcsim-latest/manifest.json 檢查，
// 只下載和內建版本不同的檔案到 使用者資料/game/vN/，全部驗證通過才啟用（下次開啟或按「立即套用」）
// 外殼（exe）本身需要更新時，只提示並打開下載頁
const fs = require('fs'), path = require('path'), crypto = require('crypto');
const BASE = process.env.RCSIM_UPDATE_BASE || 'https://github.com/panshanyan/-/releases/download/', MANIFEST = BASE + 'rcsim-latest/manifest.json';

class Updater {
  constructor(appDir, dataDir) {
    this.app = path.join(appDir, 'game'); this.root = path.join(dataDir, 'game');
    fs.mkdirSync(this.root, { recursive: true });
    this.bundled = JSON.parse(fs.readFileSync(path.join(this.app, 'manifest.json'), 'utf8'));
    this.bundledV = this.bundled.v | 0; this.shellMine = this.bundled.shell.desktop | 0;
    this.st = { state: 'idle', shell: 'none', latest: 0, shellV: 0, size: 0, done: 0 };
    this.serving = this.active(); this.cleanup();
  }
  current() { return this.serving || this.bundledV; }
  active() {
    try { const a = +fs.readFileSync(path.join(this.root, 'active'), 'utf8'); if (a > this.bundledV && fs.existsSync(path.join(this.root, 'v' + a, 'manifest.json'))) return a; } catch (e) { }
    return 0;
  }
  /** 網頁要的檔案：先找已下載的新版，再找內建 */
  file(p) {
    if (p.includes('..')) return null;
    if (this.serving) { const f = path.join(this.root, 'v' + this.serving, p); if (fs.existsSync(f)) return f; }
    const f = path.join(this.app, p); return fs.existsSync(f) ? f : null;
  }
  status() { return JSON.stringify({ cur: this.current(), ...this.st }); }
  apply() { this.serving = this.active(); this.cleanup(); }
  async check() {
    if (this.busy) return; this.busy = true;
    try { await this._check(); } catch (e) { if (this.st.state !== 'ready') this.st.state = 'idle'; } finally { this.busy = false; this.cleanup(); }
  }
  async _check() {
    const r = await fetch(MANIFEST, { cache: 'no-store' }); if (!r.ok) throw new Error('manifest ' + r.status);
    const m = await r.json(), v = m.v | 0; this.st.latest = v;
    const need = m.shell.desktop | 0;
    if (need > this.shellMine) { this.st.shell = 'available'; this.st.shellV = need; this.shellUrl = 'https://github.com/panshanyan/-/releases/tag/' + m.tag; return; }
    if (v <= this.current()) return;
    if (this.active() >= v) { this.st.state = 'ready'; return; }
    const hashes = man => Object.fromEntries(man.files.map(f => [f.p, f.h]));
    const have = hashes(this.bundled), cur = this.serving ? hashes(JSON.parse(fs.readFileSync(path.join(this.root, 'v' + this.serving, 'manifest.json'), 'utf8'))) : {};
    const todo = m.files.filter(f => f.h !== have[f.p]);
    this.st.size = todo.filter(f => f.h !== cur[f.p]).reduce((a, f) => a + f.s, 0); this.st.done = 0; this.st.state = 'downloading';
    const tmp = path.join(this.root, 'tmp' + v); fs.rmSync(tmp, { recursive: true, force: true });
    for (const f of todo) {
      const out = path.join(tmp, f.p); fs.mkdirSync(path.dirname(out), { recursive: true });
      let buf;
      if (f.h === cur[f.p]) buf = fs.readFileSync(path.join(this.root, 'v' + this.serving, f.p));
      else {
        const res = await fetch(BASE + m.tag + '/' + encodeURIComponent(f.a)); if (!res.ok) throw new Error(f.p + ' ' + res.status);
        buf = Buffer.from(await res.arrayBuffer()); this.st.done += buf.length;
      }
      if (crypto.createHash('sha256').update(buf).digest('hex') !== f.h) throw new Error('hash ' + f.p);
      fs.writeFileSync(out, buf);
    }
    fs.writeFileSync(path.join(tmp, 'manifest.json'), JSON.stringify(m));
    const dst = path.join(this.root, 'v' + v); fs.rmSync(dst, { recursive: true, force: true }); fs.renameSync(tmp, dst);
    fs.writeFileSync(path.join(this.root, 'active'), String(v));
    this.st.state = 'ready'; this.cleanup();
  }
  cleanup() {
    const keep = new Set(['v' + this.serving, 'v' + this.active()]);
    for (const n of fs.readdirSync(this.root)) if (fs.statSync(path.join(this.root, n)).isDirectory() && !keep.has(n) && !(this.busy && n.startsWith('tmp'))) fs.rmSync(path.join(this.root, n), { recursive: true, force: true });
  }
}
module.exports = { Updater };
