#!/usr/bin/env node
//
// Screenshots a route of the built web app in headless Chromium, for Claude
// Code on the web where claude-in-chrome isn't available.
//
// Usage:
//   ./scripts/playwright-setup.sh          # once per machine; installs the pinned Playwright
//   flutter build web --debug --dart-define-from-file=.env.local.json
//   node scripts/web-shot.mjs [route] [out.png] [--flow scripts/web-flows/x.mjs]
//   node scripts/web-shot.mjs /shell/home /tmp/home.png
//   node scripts/web-shot.mjs /shell/prs /tmp/prs.png --flow scripts/web-flows/add-pr.mjs
//
// Signs in as the seeded a@a.com / 123456 user (the local Supabase stack must
// be up and seeded), optionally runs a flow, then screenshots the route.
//
// Flutter paints to a canvas, but this script turns on Flutter's accessibility
// tree, which mirrors the widgets as ARIA-labelled DOM nodes. Prefer driving a
// flow through it with Playwright's role locators:
//   await page.getByRole('button', { name: 'Add sets' }).click();
//   await page.getByRole('switch', { name: 'Rep range' }).click();
//   await page.getByRole('button', { name: 'Increase Reps' }).click();
// Names are the visible label, a widget's tooltip/semantics label, or for a
// NumberStepperField's -/+ buttons "Decrease <label>" / "Increase <label>".
// Coordinate clicks (page.mouse.click(x, y)) still work as a fallback, but they
// drift with layout and taps on small targets are sometimes dropped.
// The tree is switched on once after sign-in and survives in-app navigation
// (page.goto to another #/route). Only a full reload drops it; call
// `await enableSemantics()` again after one.
// A flow is an ES module whose default export is
// `async (page, { base, shot, enableSemantics })` that runs after sign-in;
// `shot(name)` saves a screenshot next to out.png. Navigate inside a flow with
// `page.goto(`${base}/#/route`)`.

import { createServer } from 'node:http';
import { existsSync } from 'node:fs';
import { readFile } from 'node:fs/promises';
import { dirname, extname, join, normalize, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const SETUP_HINT = 'Run ./scripts/playwright-setup.sh (installs the Playwright version pinned in package.json and its Chromium).';

function fail(message) {
  console.error(`web-shot: ${message}`);
  process.exit(1);
}

// Playwright comes from the repo's package.json (node_modules/), never a
// global install, so every machine runs the same version.
let chromium;
try {
  ({ chromium } = await import('playwright'));
} catch {
  fail(`the playwright package isn't installed in this repo. ${SETUP_HINT}`);
}
if (!existsSync(chromium.executablePath())) {
  fail(`Playwright's Chromium isn't downloaded. ${SETUP_HINT}`);
}

const args = process.argv.slice(2);
const flowIdx = args.indexOf('--flow');
const flowPath = flowIdx >= 0 ? args.splice(flowIdx, 2)[1] : null;
const route = args[0] ?? '/shell/home';
const out = args[1] ?? 'web-shot.png';
const root = join(process.cwd(), 'build', 'web');
if (!existsSync(join(root, 'index.html'))) {
  fail('no web build at build/web. Run: flutter build web --debug --dart-define-from-file=.env.local.json');
}

const types = {
  '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.json': 'application/json', '.wasm': 'application/wasm', '.css': 'text/css',
  '.png': 'image/png', '.svg': 'image/svg+xml', '.ico': 'image/x-icon',
};

const server = createServer(async (req, res) => {
  const path = normalize(new URL(req.url, 'http://x').pathname);
  const file = join(root, path === '/' ? 'index.html' : path);
  if (!file.startsWith(root)) { res.writeHead(403).end(); return; }
  try {
    const body = await readFile(file);
    res.writeHead(200, { 'content-type': types[extname(file)] ?? 'application/octet-stream' });
    res.end(body);
  } catch {
    res.writeHead(404).end();
  }
});
await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
const base = `http://127.0.0.1:${server.address().port}`;

// Flutter web keeps its accessibility tree off until a screen reader asks for
// it, via an offscreen "Enable accessibility" placeholder. Clicking that turns
// the tree on. Returns false if the app hasn't rendered the placeholder (yet).
async function enableSemantics(page) {
  const found = await page.evaluate(() => {
    const placeholder = document.querySelector('flt-semantics-placeholder');
    placeholder?.click();
    return Boolean(placeholder);
  });
  if (found) await page.waitForTimeout(500);
  return found;
}

// Signs in through the real login form, found by role and label. Waits for the
// app to leave /login, and says why when it doesn't, rather than carrying on and
// screenshotting the login page.
async function signIn(page) {
  await page.goto(`${base}/#/login`);
  await page.locator('flt-semantics-placeholder').waitFor({ state: 'attached', timeout: 60_000 });
  if (!(await enableSemantics(page))) fail('could not turn on Flutter\'s accessibility tree on /login');
  // A text field's DOM input only exists once it's focused, and keystrokes sent
  // before it appears are lost, hence the pause and the per-key delay.
  for (const [name, text] of [['Email', 'a@a.com'], ['Password', '123456']]) {
    await page.getByRole('textbox', { name }).click();
    await page.waitForTimeout(300);
    await page.keyboard.type(text, { delay: 40 });
  }
  await page.getByRole('button', { name: 'Log in' }).click();
  for (let i = 0; i < 60; i++) {
    if (!page.url().includes('#/login')) return;
    await page.waitForTimeout(500);
  }
  await page.screenshot({ path: out });
  fail(`sign-in as a@a.com failed (login screen saved to ${out}). Check that the local stack is up ` +
    '(supabase start; seeded by supabase db reset) and that build/web was built with ' +
    '--dart-define-from-file=.env.local.json: a build without it has no Supabase URL and never sends the request.');
}

const browser = await chromium.launch();
try {
  const page = await browser.newPage({ viewport: { width: 420, height: 900 } });
  await signIn(page);

  const shot = async (name) => {
    const file = join(dirname(resolve(out)), `${name}.png`);
    await page.screenshot({ path: file });
    console.log(`wrote ${file}`);
  };
  if (flowPath) {
    const flow = (await import(pathToFileURL(resolve(flowPath)))).default;
    await flow(page, { base, shot, enableSemantics: () => enableSemantics(page) });
  }

  await page.goto(`${base}/#${route}`);
  await page.waitForTimeout(3000);
  await page.screenshot({ path: out });
  console.log(`wrote ${out} (${route})`);
} finally {
  await browser.close();
  server.close();
}
