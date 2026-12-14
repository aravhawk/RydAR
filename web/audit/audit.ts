// Lighthouse and axe-core against the production Next.js build, served locally with clean URLs and gzip.
//
//   cd web && pnpm install --frozen-lockfile && pnpm build && cd audit
//   CHROME_PATH=/path/to/chrome node audit.ts --out ../../docs/results/web-redesign/after --label after
//
// Flags: --out <dir> where JSON and the Markdown summary go; --label <name>; --pages /a,/b limits the pages; --root <dir> audits another build;
// --assert exits 1 on any axe violation (light or dark) or a Lighthouse accessibility, best-practices or SEO score under 0.95.
import http from 'node:http';
import zlib from 'node:zlib';
import { createRequire } from 'node:module';
import { mkdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { extname, join, normalize, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import puppeteer from 'puppeteer-core';
import lighthouse from 'lighthouse';

const args = process.argv.slice(2);
const flag = (name: string) => { const i = args.indexOf(`--${name}`); return i < 0 ? undefined : args[i + 1]; };
const label = flag('label') || 'run';
const out = flag('out') || `audit-${label}`;
const assert = args.includes('--assert');
const root = flag('root') ? `${resolve(flag('root')!)}/` : fileURLToPath(new URL('../public/', import.meta.url));
const chrome = process.env.CHROME_PATH || '/usr/local/bin/chromium';
const pages = (flag('pages') || '/,/how-it-works,/curve-speed-calculator,/iphone-app,/data-and-privacy').split(',');
const axeSource = readFileSync(createRequire(import.meta.url).resolve('axe-core/axe.min.js'), 'utf8');

const nextDir = fileURLToPath(new URL("../.next/", import.meta.url));
const types: Record<string, string> = { '.html': 'text/html; charset=utf-8', '.css': 'text/css', '.js': 'text/javascript', '.mjs': 'text/javascript', '.json': 'application/json', '.geojson': 'application/geo+json', '.svg': 'image/svg+xml', '.png': 'image/png', '.ico': 'image/x-icon', '.txt': 'text/plain', '.xml': 'application/xml', '.webmanifest': 'application/manifest+json', '.woff2': 'font/woff2' };
const compressible = new Set(['.html', '.css', '.js', '.mjs', '.json', '.geojson', '.svg', '.txt', '.xml', '.webmanifest']);
const server = http.createServer((req, res) => {
  let path = decodeURIComponent(new URL(req.url ?? '/', 'http://x').pathname);
  if (path.length > 1 && path.endsWith('/')) path = path.slice(0, -1);
  for (const candidate of path === '/' ? ['/index.html'] : [path, `${path}.html`]) {
    const file = flag('root') ? join(root, normalize(candidate))
      : candidate.startsWith('/_next/static/') ? join(nextDir, normalize(candidate.slice(6)))
      : candidate.endsWith('.html') ? join(nextDir, 'server/app', normalize(candidate))
      : join(root, normalize(candidate));
    let body;
    try { if (!statSync(file).isFile()) continue; body = readFileSync(file); } catch { continue; }
    const ext = extname(file);
    const headers: Record<string, string> = { 'content-type': types[ext] || 'application/octet-stream', 'cache-control': ext === '.html' ? 'no-cache' : 'public, max-age=31536000, immutable' };
    if (compressible.has(ext) && /\bgzip\b/.test(req.headers['accept-encoding'] || '')) { body = zlib.gzipSync(body); headers['content-encoding'] = 'gzip'; }
    res.writeHead(200, headers);
    res.end(body);
    return;
  }
  res.writeHead(404, { 'content-type': 'text/html; charset=utf-8' });
  res.end(readFileSync(flag('root') ? join(root, '404.html') : join(nextDir, 'server/app/_not-found.html')));
});
await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
const origin = `http://127.0.0.1:${(server.address() as import("node:net").AddressInfo).port}`;

const browser = await puppeteer.launch({ executablePath: chrome, headless: true, args: ['--no-sandbox', '--disable-gpu', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--remote-debugging-port=9333'] });
mkdirSync(out, { recursive: true });
type AxeSummary = Record<string, {violations: {id: string; nodes: number; impact: unknown; help: string}[]; passes: number; incomplete: number}>;
const results: {path: string; score: Record<string, number>; lcp: number; tbt: number; cls: number; bytes: number; axe: AxeSummary}[] = [];
for (const path of pages) {
  const flags: Parameters<typeof lighthouse>[1] = { port: 9333, output: 'json', logLevel: 'error', onlyCategories: ['performance', 'accessibility', 'best-practices', 'seo'] };
  const report = await lighthouse(`${origin}${path}`, flags);
  if (!report) throw new Error("Missing Lighthouse report");
  const { lhr } = report;
  const score = Object.fromEntries(Object.entries(lhr.categories).map(([id, c]) => [id, Math.round((c.score ?? 0) * 100)]));
  const metric = (id: string) => lhr.audits[id]?.numericValue ?? NaN;
  const axe: AxeSummary = {};
  for (const scheme of ['light', 'dark']) {
    const page = await browser.newPage();
    await page.emulateMediaFeatures([{ name: 'prefers-color-scheme', value: scheme }]);
    await page.setViewport({ width: 1280, height: 800 });
    await page.goto(`${origin}${path}`, { waitUntil: 'networkidle0', timeout: 60000 });
    await page.evaluate(axeSource);
    const run = await page.evaluate(() => (window as Window & typeof globalThis & {axe: typeof import("axe-core")}).axe.run(document, { runOnly: { type: 'tag', values: ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa', 'best-practice'] } }));
    axe[scheme] = { violations: run.violations.map((v) => ({ id: v.id, impact: v.impact, nodes: v.nodes.length, help: v.help })), passes: run.passes.length, incomplete: run.incomplete.length };
    await page.close();
  }
  results.push({ path, score, lcp: metric('largest-contentful-paint'), tbt: metric('total-blocking-time'), cls: metric('cumulative-layout-shift'), bytes: metric('total-byte-weight'), axe });
  console.error(`audited ${path}`);
}
await browser.close();
server.close();

const count = (r: (typeof results)[number]) => ['light', 'dark'].map((s) => r.axe[s].violations.reduce((sum, v) => sum + v.nodes, 0));
const ids = (r: (typeof results)[number]) => [...new Set(['light', 'dark'].flatMap((s) => r.axe[s].violations.map((v) => v.id)))].join(', ') || 'none';
const table = [
  `| Page | Perf | A11y | Best practices | SEO | LCP (ms) | TBT (ms) | CLS | Transfer (KB) | axe nodes light / dark | axe rules |`,
  `|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|`,
  ...results.map((r) => `| ${r.path} | ${r.score.performance} | ${r.score.accessibility} | ${r.score['best-practices']} | ${r.score.seo} | ${Math.round(r.lcp)} | ${Math.round(r.tbt)} | ${r.cls.toFixed(3)} | ${Math.round(r.bytes / 1024)} | ${count(r).join(' / ')} | ${ids(r)} |`),
].join('\n');
writeFileSync(join(out, `${label}.json`), JSON.stringify(results, null, 2));
writeFileSync(join(out, `${label}.md`), table + '\n');
console.log(table);
if (process.env.GITHUB_STEP_SUMMARY) writeFileSync(process.env.GITHUB_STEP_SUMMARY, `### Lighthouse and axe (${label})\n\n${table}\n`, { flag: 'a' });
if (assert) {
  const failures = results.flatMap((r) => [
    ...(count(r).some(Boolean) ? [`${r.path}: axe violations (${ids(r)})`] : []),
    ...['accessibility', 'best-practices', 'seo'].filter((k) => r.score[k] < 95).map((k) => `${r.path}: ${k} ${r.score[k]} < 95`),
  ]);
  if (failures.length) { console.error(failures.join('\n')); process.exit(1); }
}
