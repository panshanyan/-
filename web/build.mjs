// 打包：node web/build.mjs  →  app/src/main/assets/game/
//   index.html       程式本體（three.js 與遊戲程式）
//   models/*.glb     精細機模（選到才載入）
//   manifest.json    版本清單：每個檔案的雜湊與大小，App 用來判斷要下載哪些更新
// 版本號取 GitHub Actions 的 run number；shell.json 是外殼版本（改到 Android／電腦版外殼程式時才加 1）
import { build } from 'esbuild';
import { readFileSync, writeFileSync, mkdirSync, rmSync, readdirSync, copyFileSync } from 'fs';
import { createHash } from 'crypto';

const OUT = 'app/src/main/assets/game';
rmSync(OUT, { recursive: true, force: true }); mkdirSync(OUT + '/models', { recursive: true });
const r = await build({ entryPoints: ['web/main.js'], bundle: true, minify: true, format: 'iife', write: false, target: 'es2019' });
const js = r.outputFiles[0].text.replace(/<\/script/gi, '<\\/script');
const v = +(process.env.GITHUB_RUN_NUMBER || 0), shell = JSON.parse(readFileSync('shell.json', 'utf8'));
const html = readFileSync('web/index.html', 'utf8').replace('/*VERSION*/', () => JSON.stringify({ v, shell })).replace('/*BUNDLE*/', () => js);
writeFileSync(OUT + '/index.html', html);
for (const f of readdirSync('web/models')) if (f.endsWith('.glb')) copyFileSync('web/models/' + f, OUT + '/models/' + f);

const files = ['index.html', ...readdirSync(OUT + '/models').map(f => 'models/' + f)].map(p => {
  const b = readFileSync(OUT + '/' + p);
  return { p, a: p.split('/').pop(), h: createHash('sha256').update(b).digest('hex'), s: b.length };
});
writeFileSync(OUT + '/manifest.json', JSON.stringify({ v, tag: 'rcsim-v' + v, shell, files }, null, 1));
console.log('index.html', (html.length / 1024).toFixed(0), 'KB；全部', (files.reduce((a, f) => a + f.s, 0) / 1048576).toFixed(1), 'MB，', files.length, '個檔案');
