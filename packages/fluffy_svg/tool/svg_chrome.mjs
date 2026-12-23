// Records what headless Chrome draws for every SVG of the comparison corpus,
// each shown by an <img> at the size the case is compared at, and writes the
// manifest the Dart side reads (tool/svg_compare_test.dart).
//
//   node tool/svg_chrome.mjs OUT_DIR [--update] GROUP=DIR[@SCALE[@document|@RRGGBB]] ...
//
// A group marked `document` is opened as a document instead, each file at
// its own size, so Chrome loads the files its <image> elements name, as for
// an SVG inline in a page; an <img> loads none. Folders named assets hold
// those files and are not cases.
// A group with a color is drawn on a page of that color rather than white:
// icons for dark themes are white, and white on white agrees with anything.
// The size of a case is the width and height of its <svg> (or its viewBox,
// or 200 by 200), scaled by its group's SCALE and kept within 800 pixels. A
// PNG already recorded is kept unless --update is given.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { pathToFileURL } from 'node:url';

const args = process.argv.slice(2);
const outDir = path.resolve(args.shift());
const update = args.includes('--update');
const groups = args.filter((arg) => arg.includes('=')).map((arg) => {
  const [name, rest] = arg.split('=');
  const [dir, scale, mode] = rest.split('@');
  return { name, dir: path.resolve(dir), scale: Number(scale ?? 1), document: mode === 'document', page: /^[0-9a-f]{6}$/i.test(mode ?? '') ? mode : 'ffffff' };
});

function svgFiles(dir) {
  const found = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory() && entry.name !== 'assets') found.push(...svgFiles(full));
    else if (entry.name.endsWith('.svg')) found.push(full);
  }
  return found.sort();
}

function number(raw) {
  if (raw == null) return null;
  const match = /^\s*([0-9.]+)\s*(px)?\s*$/.exec(raw);
  return match ? Number(match[1]) : null;
}

function sizeOf(text) {
  const tag = /<svg\b[^>]*>/i.exec(text)?.[0] ?? '';
  const attribute = (name) => new RegExp(`\\s${name}\\s*=\\s*["']([^"']*)["']`).exec(tag)?.[1];
  const box = (attribute('viewBox') ?? '').trim().split(/[\s,]+/).map(Number);
  const hasBox = box.length === 4 && box[2] > 0 && box[3] > 0;
  let width = number(attribute('width'));
  let height = number(attribute('height'));
  if (width && !height && hasBox) height = (width * box[3]) / box[2];
  if (height && !width && hasBox) width = (height * box[2]) / box[3];
  if (!width || !height) [width, height] = hasBox ? [box[2], box[3]] : [200, 200];
  return [width, height];
}

const cases = [];
for (const group of groups) {
  for (const file of svgFiles(group.dir)) {
    let [width, height] = sizeOf(fs.readFileSync(file, 'utf8'));
    width *= group.scale;
    height *= group.scale;
    const fit = Math.min(1, 800 / Math.max(width, height));
    cases.push({
      group: group.name,
      name: path.relative(group.dir, file).replace(/\.svg$/, ''),
      file,
      width: Math.max(1, Math.round(width * fit)),
      height: Math.max(1, Math.round(height * fit)),
      document: group.document,
      page: group.page,
    });
  }
}

for (const entry of cases) {
  entry.png = path.join(outDir, entry.group, `${entry.name}.png`);
}
fs.mkdirSync(outDir, { recursive: true });
fs.writeFileSync(path.join(outDir, 'manifest.json'), JSON.stringify(cases, null, 1));

const todo = cases.filter((entry) => update || !fs.existsSync(entry.png));
console.log(`${cases.length} cases, ${todo.length} to record`);
if (todo.length === 0) process.exit(0);

const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'svg-chrome-'));
const host = path.join(profile, 'host.html');
fs.writeFileSync(host, '<!doctype html><style>html,body{margin:0;background:#fff}img{display:block}</style><img id=i>');
const env = { ...process.env };
delete env.DISPLAY;
const chrome = spawn('google-chrome', ['--headless=new', '--no-sandbox', '--disable-gpu', '--hide-scrollbars',
  '--force-device-scale-factor=1', '--remote-debugging-port=0', `--user-data-dir=${profile}`,
  '--allow-file-access-from-files', '--window-size=900,900', 'about:blank'], { env, stdio: ['ignore', 'ignore', 'pipe'] });
const killChrome = () => { try { chrome.kill('SIGKILL'); } catch {} };
process.on('exit', killChrome);
const port = await new Promise((resolve, reject) => {
  const timer = setTimeout(() => reject(new Error('Chrome did not start')), 20000);
  let text = '';
  chrome.stderr.on('data', (chunk) => {
    text += chunk;
    const match = /DevTools listening on ws:\/\/[^:]+:(\d+)\//.exec(text);
    if (match) { clearTimeout(timer); resolve(match[1]); }
  });
});
const targets = await (await fetch(`http://127.0.0.1:${port}/json`)).json();
const socket = new WebSocket(targets.find((target) => target.type === 'page').webSocketDebuggerUrl);
await new Promise((resolve) => socket.addEventListener('open', resolve));
let nextId = 0;
const pending = new Map();
socket.addEventListener('message', (event) => {
  const message = JSON.parse(event.data);
  if (message.id != null && pending.has(message.id)) {
    pending.get(message.id)(message);
    pending.delete(message.id);
  }
});
function send(method, params = {}, timeout = 15000) {
  const id = ++nextId;
  socket.send(JSON.stringify({ id, method, params }));
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => { pending.delete(id); reject(new Error(`${method} timed out`)); }, timeout);
    pending.set(id, (message) => { clearTimeout(timer); resolve(message.result ?? {}); });
  });
}
await send('Page.enable');
await send('Runtime.enable');
await send('Page.navigate', { url: pathToFileURL(host).href });
await new Promise((resolve) => setTimeout(resolve, 500));

let done = 0;
let onHost = true;
for (const entry of todo) {
  const src = pathToFileURL(entry.file).href;
  await send('Emulation.setDeviceMetricsOverride', {
    width: Math.max(entry.width, 16), height: Math.max(entry.height, 16), deviceScaleFactor: 1, mobile: false,
  });
  if (entry.document) {
    await send('Page.navigate', { url: src });
    await new Promise((resolve) => setTimeout(resolve, 700));
    onHost = false;
  } else {
    if (!onHost) {
      await send('Page.navigate', { url: pathToFileURL(host).href });
      await new Promise((resolve) => setTimeout(resolve, 500));
      onHost = true;
    }
    await send('Runtime.evaluate', {
    awaitPromise: true,
    expression: `(async () => {
      const img = document.getElementById('i');
      document.body.style.background = '#${entry.page}';
      document.documentElement.style.background = '#${entry.page}';
      img.style.width = '${entry.width}px';
      img.style.height = '${entry.height}px';
      img.src = ${JSON.stringify(src)};
      try { await img.decode(); } catch (e) {}
      await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
    })()`,
    });
  }
  const shot = await send('Page.captureScreenshot', {
    format: 'png', clip: { x: 0, y: 0, width: entry.width, height: entry.height, scale: 1 },
  });
  fs.mkdirSync(path.dirname(entry.png), { recursive: true });
  fs.writeFileSync(entry.png, Buffer.from(shot.data ?? '', 'base64'));
  if (++done % 200 === 0) console.log(`${done}/${todo.length}`);
}
socket.close();
killChrome();
fs.rmSync(profile, { recursive: true, force: true });
console.log(`recorded ${done}`);
