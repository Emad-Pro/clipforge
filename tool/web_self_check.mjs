// Runs the example app's self-check in headless Chrome and prints the result.
//
//   cd example && flutter build web --release
//   node ../tool/web_self_check.mjs build/web
//
// `flutter test --platform chrome` cannot drive WebCodecs reliably, so this
// script serves the built app, opens it with ?selfcheck through the Chrome
// DevTools Protocol, and relays the FRAMEFORGE_CHECK lines from the console.
// Exits 0 when every check passes. Needs Node 22+ (built-in WebSocket).

import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { mkdtempSync, readFileSync, existsSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, extname, resolve } from 'node:path';

const root = resolve(process.argv[2] ?? 'build/web');
const chrome = process.env.CHROME ??
  (process.platform === 'win32'
    ? 'C:/Program Files/Google/Chrome/Application/chrome.exe'
    : process.platform === 'darwin'
      ? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
      : 'google-chrome');
const types = {
  '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.json': 'application/json', '.wasm': 'application/wasm', '.css': 'text/css',
  '.png': 'image/png', '.ttf': 'font/ttf', '.otf': 'font/otf', '.bin': 'application/octet-stream',
};

const server = createServer((req, res) => {
  let path = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  if (path.endsWith('/')) path += 'index.html';
  const file = join(root, path);
  if (!file.startsWith(root) || !existsSync(file) || statSync(file).isDirectory()) {
    res.writeHead(404).end();
    return;
  }
  res.writeHead(200, { 'content-type': types[extname(file)] ?? 'application/octet-stream' });
  res.end(readFileSync(file));
});
await new Promise((ok) => server.listen(0, '127.0.0.1', ok));
const url = `http://127.0.0.1:${server.address().port}/?selfcheck=1`;

const port = 9300 + Math.floor(Math.random() * 500);
const browser = spawn(chrome, [
  '--headless=new', `--remote-debugging-port=${port}`,
  `--user-data-dir=${mkdtempSync(join(tmpdir(), 'ff-chrome-'))}`,
  '--no-first-run', '--no-default-browser-check', 'about:blank',
], { stdio: 'ignore' });

function finish(code) {
  browser.kill();
  server.close();
  process.exit(code);
}
setTimeout(() => { console.log('TIMEOUT'); finish(2); }, 180_000);

let target;
for (let i = 0; i < 100 && !target; i++) {
  await new Promise((ok) => setTimeout(ok, 200));
  try {
    const list = await (await fetch(`http://127.0.0.1:${port}/json/list`)).json();
    target = list.find((t) => t.type === 'page');
  } catch { /* Chrome is still starting. */ }
}
if (!target) { console.log('Chrome did not start'); finish(2); }

const ws = new WebSocket(target.webSocketDebuggerUrl);
let id = 0;
const send = (method, params = {}) => ws.send(JSON.stringify({ id: ++id, method, params }));
ws.onopen = () => {
  send('Runtime.enable');
  send('Page.enable');
  send('Page.navigate', { url });
};
ws.onmessage = (event) => {
  const msg = JSON.parse(event.data);
  if (msg.method === 'Runtime.consoleAPICalled') {
    const text = msg.params.args.map((a) => a.value ?? a.description ?? '').join(' ');
    if (text.includes('FRAMEFORGE_CHECK')) console.log(text);
    if (text.startsWith('FRAMEFORGE_CHECK_DONE')) finish(text.endsWith('PASS') ? 0 : 1);
  } else if (msg.method === 'Runtime.exceptionThrown') {
    console.log('EXCEPTION', msg.params.exceptionDetails.exception?.description ??
      msg.params.exceptionDetails.text);
  }
};
