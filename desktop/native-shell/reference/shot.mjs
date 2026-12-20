#!/usr/bin/env node
// Screenshot the ORIGINAL React UI (reference) via headless Chrome + CDP.
// Needs: native app running with SC_DEBUG_RPC_PORT=47123 and the reference
// vite server on :1430 (`npx vite --config native-shell/reference/vite.config.ts`).
//
// Usage:
//   node native-shell/reference/shot.mjs <path> <out.png> [--w 1240] [--h 820]
//        [--wait 2500] [--eval "<js run after load>"] [--after 800] [--full]
// Examples:
//   node shot.mjs /library/likes /tmp/ref/likes.png
//   node shot.mjs /home /tmp/ref/eq.png --eval "document.querySelector('[title=\"Equalizer\"]')?.click()"
// --eval may be repeated; each runs in order with --after ms pause.

import { spawn } from 'node:child_process';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';

const args = process.argv.slice(2);
const route = args[0];
const out = args[1];
const opt = (k, d) => {
  const i = args.indexOf(`--${k}`);
  return i >= 0 ? args[i + 1] : d;
};
const evals = args.flatMap((a, i) => (a === '--eval' ? [args[i + 1]] : []));
const W = Number(opt('w', 1240));
const H = Number(opt('h', 820));
const wait = Number(opt('wait', 3000));
const after = Number(opt('after', 900));
const full = args.includes('--full');
const base = opt('base', 'http://localhost:1420');

const port = 9300 + Math.floor(Math.random() * 500);
const profile = mkdtempSync(path.join(tmpdir(), 'sc-ref-'));
const chrome = spawn(
  '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
  [
    '--headless=new',
    `--remote-debugging-port=${port}`,
    `--user-data-dir=${profile}`,
    '--hide-scrollbars',
    '--force-device-scale-factor=2',
    `--window-size=${W},${H}`,
    'about:blank',
  ],
  { stdio: 'ignore' },
);

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function target() {
  for (let i = 0; i < 50; i++) {
    try {
      const list = await (await fetch(`http://127.0.0.1:${port}/json`)).json();
      const page = list.find((t) => t.type === 'page');
      if (page) return page.webSocketDebuggerUrl;
    } catch {}
    await sleep(100);
  }
  throw new Error('chrome did not start');
}

try {
  const ws = new WebSocket(await target());
  await new Promise((r) => ws.addEventListener('open', r, { once: true }));
  let id = 0;
  const pending = new Map();
  ws.addEventListener('message', (m) => {
    const msg = JSON.parse(m.data);
    if (process.env.SHOT_DEBUG && msg.method === 'Runtime.exceptionThrown')
      console.error('page exception:', msg.params.exceptionDetails?.exception?.description?.slice(0, 300));
    if (process.env.SHOT_DEBUG && msg.method === 'Runtime.consoleAPICalled' && msg.params.type === 'error')
      console.error('console.error:', msg.params.args.map((a) => a.value ?? a.description).join(' ').slice(0, 300));
    if (msg.id && pending.has(msg.id)) {
      pending.get(msg.id)(msg);
      pending.delete(msg.id);
    }
  });
  const send = (method, params = {}) =>
    new Promise((r) => {
      const i = ++id;
      pending.set(i, r);
      ws.send(JSON.stringify({ id: i, method, params }));
    });

  await send('Emulation.setDeviceMetricsOverride', { width: W, height: H, deviceScaleFactor: 2, mobile: false });
  await send('Page.enable');
  await send('Runtime.enable');
  await send('Page.navigate', { url: base + route });
  await sleep(wait);
  for (const js of evals) {
    const r = await send('Runtime.evaluate', { expression: js, awaitPromise: true, returnByValue: true });
    if (r.result?.exceptionDetails) console.error('eval error:', r.result.exceptionDetails.text);
    else if (r.result?.result?.value !== undefined) console.error('eval:', JSON.stringify(r.result.result.value).slice(0, 400));
    await sleep(after);
  }
  let clip;
  if (full) {
    const m = await send('Page.getLayoutMetrics');
    const s = m.result.cssContentSize;
    clip = { x: 0, y: 0, width: s.width, height: s.height, scale: 1 };
  }
  const shot = await send('Page.captureScreenshot', { format: 'png', ...(clip ? { clip, captureBeyondViewport: true } : {}) });
  writeFileSync(out, Buffer.from(shot.result.data, 'base64'));
  console.log(out);
  ws.close();
} finally {
  chrome.kill('SIGKILL');
}
