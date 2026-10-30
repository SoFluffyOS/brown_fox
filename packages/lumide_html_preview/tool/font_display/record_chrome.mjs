// Records what headless Chrome draws while a web font is held back, for every
// font-display value, with and without a preload: per font file delay and
// time since the navigation, the text is `invisible` (laid out in the
// fallback, not drawn), in the `fallback`, or in the `font`.
//
//   node record_chrome.mjs FONT.ttf OUT.json
//
// A loopback server delays each font request by the `d` it names. Widths are
// read in the page at exact times; whether fallback text is drawn is read from
// a screenshot taken at that time (the PNG's ink in the row of the text).
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import zlib from 'node:zlib';
import { spawn } from 'node:child_process';

const [fontPath, outPath] = process.argv.slice(2);
const DISPLAYS = ['auto', 'block', 'swap', 'fallback', 'optional'];
const DELAYS = [0, 60, 300, 2000, 3500];
const GRID = [25, 150, 1000, 2500, 3300, 4200];
const ROW = 50;
const fontBytes = fs.readFileSync(fontPath);

function page(display, preload) {
  const rows = DELAYS.map((delay) => {
    const name = `F${display}${delay}`;
    return `<div class=r><span id=${name} style="font:40px ${name},'Liberation Sans Narrow'">Hello world mmm</span></div>`;
  });
  const faces = DELAYS.map((delay) => {
    const name = `F${display}${delay}`;
    return `@font-face{font-family:${name};src:url(probe.ttf?d=${delay}&n=${name}) format("truetype");font-display:${display}}`;
  });
  const links = !preload ? '' : DELAYS.map((delay) =>
    `<link rel=preload as=font type=font/ttf crossorigin href="probe.ttf?d=${delay}&n=F${display}${delay}">`).join('');
  const reference = `<div class=r><span id=ref style="font:40px 'Liberation Sans Narrow'">Hello world mmm</span></div>`;
  const sampler = `
    var ids=[...document.querySelectorAll('span')].map(s=>s.id), grid=${JSON.stringify(GRID)}, t0=performance.now();
    window.__w=[];
    grid.forEach(function(t,i){setTimeout(function(){
      var row={}; ids.forEach(function(id){row[id]=Math.round(document.getElementById(id).getBoundingClientRect().width*10)/10;});
      window.__w[i]=row;},t);});
    setTimeout(function(){window.__done=true;},${GRID[GRID.length - 1] + 300});`;
  return `<!doctype html><meta charset=utf-8>${links}<style>body{margin:0;background:#fff;color:#000}.r{height:${ROW}px;white-space:nowrap}${faces.join('')}</style><body>${rows.join('')}${reference}<script>${sampler}</script>`;
}

let startedAt = 0;
const server = http.createServer((req, res) => {
  const url = new URL(req.url, 'http://x');
  if (url.pathname === '/probe.ttf') {
    setTimeout(() => { res.setHeader('content-type', 'font/ttf'); res.end(fontBytes); }, +(url.searchParams.get('d') || 0));
    return;
  }
  const match = /^\/(\w+)-(plain|preload)\.html$/.exec(url.pathname);
  if (!match) { res.statusCode = 404; res.end(); return; }
  res.setHeader('content-type', 'text/html');
  res.end(page(match[1], match[2] === 'preload'));
});
await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
const port = server.address().port;

function decodePng(base64) {
  const bytes = Buffer.from(base64, 'base64');
  let at = 8, width = 0, height = 0, type = 0;
  const parts = [];
  while (at < bytes.length) {
    const length = bytes.readUInt32BE(at), tag = bytes.toString('ascii', at + 4, at + 8);
    if (tag === 'IHDR') { width = bytes.readUInt32BE(at + 8); height = bytes.readUInt32BE(at + 12); type = bytes[at + 17]; }
    if (tag === 'IDAT') parts.push(bytes.subarray(at + 8, at + 8 + length));
    at += 12 + length;
  }
  const bpp = type === 6 ? 4 : 3, stride = width * bpp;
  const raw = zlib.inflateSync(Buffer.concat(parts)), out = Buffer.alloc(stride * height);
  for (let y = 0; y < height; y++) {
    const filter = raw[y * (stride + 1)];
    for (let x = 0; x < stride; x++) {
      const v = raw[y * (stride + 1) + 1 + x];
      const a = x >= bpp ? out[y * stride + x - bpp] : 0, u = y ? out[(y - 1) * stride + x] : 0;
      const c = x >= bpp && y ? out[(y - 1) * stride + x - bpp] : 0;
      let r;
      switch (filter) {
        case 0: r = v; break;
        case 1: r = v + a; break;
        case 2: r = v + u; break;
        case 3: r = v + ((a + u) >> 1); break;
        default: { const p = a + u - c, pa = Math.abs(p - a), pb = Math.abs(p - u), pc = Math.abs(p - c); r = v + (pa <= pb && pa <= pc ? a : pb <= pc ? u : c); }
      }
      out[y * stride + x] = r & 255;
    }
  }
  return { width, height, bpp, pixels: out };
}

const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'fdrec'));
const chrome = spawn('google-chrome', ['--headless=new', '--no-sandbox', '--disable-gpu', '--hide-scrollbars',
  '--force-device-scale-factor=1', '--remote-debugging-port=0', `--user-data-dir=${profile}`, '--window-size=800,1400', 'about:blank'],
  { env: { ...process.env, DISPLAY: undefined }, stdio: 'ignore' });
let debugPort;
for (let i = 0; i < 100 && !debugPort; i++) {
  try { debugPort = fs.readFileSync(path.join(profile, 'DevToolsActivePort'), 'utf8').split('\n')[0]; } catch { await new Promise((r) => setTimeout(r, 100)); }
}
const targets = await (await fetch(`http://127.0.0.1:${debugPort}/json`)).json();
const socket = new WebSocket(targets.find((t) => t.type === 'page').webSocketDebuggerUrl);
await new Promise((resolve) => { socket.onopen = resolve; });
let nextId = 0;
const pending = new Map();
socket.onmessage = (event) => {
  const message = JSON.parse(event.data);
  if (message.id && pending.has(message.id)) { pending.get(message.id)(message.result ?? message.error); pending.delete(message.id); }
};
const send = (method, params = {}) => new Promise((resolve) => { const id = ++nextId; pending.set(id, resolve); socket.send(JSON.stringify({ id, method, params })); });
await send('Page.enable');

const version = (await (await fetch(`http://127.0.0.1:${debugPort}/json/version`)).json()).Browser;
const cases = {};
for (const display of DISPLAYS) {
  for (const mode of ['plain', 'preload']) {
    const begun = Date.now();
    send('Page.navigate', { url: `http://127.0.0.1:${port}/${display}-${mode}.html` });
    const ink = [];
    for (const t of GRID) {
      const wait = begun + t - Date.now();
      if (wait > 0) await new Promise((r) => setTimeout(r, wait));
      const shot = await send('Page.captureScreenshot', { format: 'png' });
      const image = decodePng(shot.data);
      ink.push(DELAYS.map((_, row) => {
        let count = 0;
        for (let y = row * ROW; y < (row + 1) * ROW; y++) for (let x = 0; x < image.width; x++) if (image.pixels[(y * image.width + x) * image.bpp] < 200) count++;
        return count > 20;
      }));
    }
    for (let i = 0; i < 100; i++) {
      const done = await send('Runtime.evaluate', { expression: 'window.__done', returnByValue: true });
      if (done.result?.value) break;
      await new Promise((r) => setTimeout(r, 100));
    }
    const read = await send('Runtime.evaluate', { expression: 'JSON.stringify(window.__w)', returnByValue: true });
    const widths = JSON.parse(read.result.value);
    DELAYS.forEach((delay, row) => {
      const name = `F${display}${delay}`;
      cases[`${display}/${mode}/${delay}`] = GRID.map((t, i) => {
        if (widths[i][name] !== widths[i].ref) return 'font';
        // A screenshot lags the clock by tens of milliseconds, so a font that
        // arrives that soon after the first one may show in it though the
        // width was read before.
        if (i === 0 && delay < 150) return 'unknown';
        return ink[i][row] ? 'fallback' : 'invisible';
      });
    });
  }
}
fs.writeFileSync(outPath, JSON.stringify({ chrome: version, grid: GRID, delays: DELAYS, cases }, null, 1) + '\n');
chrome.kill();
await new Promise((resolve) => { chrome.on('exit', resolve); setTimeout(resolve, 3000); });
server.close();
try { fs.rmSync(profile, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 }); } catch { /* a temp folder left behind */ }
process.exit(0);
