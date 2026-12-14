import type { Page } from '../content/pages.ts';
import { readFile, writeFile, mkdir, readdir, rm } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { home, pages, site } from '../content/pages.ts';
import { stats, fmt } from '../content/stats.ts';
import { datasetCurves, datasetCoverage } from '../content/totals.ts';
import { appStoreCopy } from '../content/app-store.ts';
import { renderCard } from './og-card.ts';
import { ICONS, renderIcon } from './icons.ts';
import { cardFile } from '../content/social.ts';

const publicDir = fileURLToPath(new URL('../public/', import.meta.url));
const url = (path: string) => `${site.origin}${path}`;
const write = (name: string, html: string) => writeFile(`${publicDir}${name}`, html.replace(/[ \t]+$/gm, ''));
const indexed = pages;

await mkdir(`${publicDir}og`, { recursive: true });
// One social card per page that has one. Cards for pages that no longer exist are removed.
const cards = indexed.filter((page) => page.card);
for (const page of cards) await writeFile(`${publicDir}${cardFile(page)}`, renderCard(page.card));
const current = new Set(cards.map((page) => cardFile(page).slice(3)));
for (const name of await readdir(`${publicDir}og`)) if (!current.has(name)) await rm(`${publicDir}og/${name}`);

// The manifest's PNG icons, drawn from the logo.
const logoSVG = await readFile(`${publicDir}logo.svg`, 'utf8');
await mkdir(`${publicDir}icons`, { recursive: true });
for (const [name, size, maskable] of ICONS) await writeFile(`${publicDir}icons/${name}`, renderIcon(logoSVG, size, maskable));

const clean = pages.map(({ path }) => path);
// Every address earlier versions of the site used still works. The old per-state and per-county pages open the map
// on that state or county.
type Place = {name: string; state: string; fips: string};
const places: Place[] = JSON.parse(await readFile(`${publicDir}data/us-counties.geojson`, 'utf8')).features.map((feature: {properties: Place}) => feature.properties);
const countySlug = (name: string) => `${name.toLowerCase().replaceAll('.', '').replaceAll(' ', '-')}-county`;
const legacy = [
  ['/states', '/'],
  ['/map', '/'],
  ['/map/arkansas', '/?state=AR'],
  ['/arkansas-curve-map', '/?state=AR'],
  ...Object.entries(stats.states).map(([code, state]) => [`/states/${state.slug}`, `/?state=${code}`]),
  ...places.filter((place: { state: string; }) => place.state === 'AR').flatMap((place) => [
    [`/states/arkansas/${countySlug(place.name)}`, `/?county=${place.fips}`],
    [`/arkansas-curve-map/${countySlug(place.name)}`, `/?county=${place.fips}`],
  ]),
];
const redirects = [
  '/index / 301!',
  '/index.html / 301!',
  ...legacy.flatMap(([old, path]) => [`${old} ${path} 301!`, `${old}.html ${path} 301!`]),
  ...clean.map((path) => `${path}.html ${path} 301!`),
];
await write('_redirects', redirects.join('\n') + '\n');

// Modification dates come from real history: the last commit that touched a page (and, for the
// map pages, the curve data), or today for files with uncommitted changes. Where git history is
// unavailable (a source upload or a shallow clone), keep the dates already in the committed sitemap.
const git = (...args: string[]) => execFileSync('git', args, { cwd: publicDir, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
let history = true;
try { history = git('rev-parse', '--is-shallow-repository') === 'false'; } catch { history = false; }
const previous = new Map();
try {
  for (const [, loc, date] of (await readFile(`${publicDir}sitemap.xml`, 'utf8')).matchAll(/<loc>(.*?)<\/loc>(?:<lastmod>(.*?)<\/lastmod>)?/g)) if (date) previous.set(loc, date);
} catch {}
const today = new Date().toISOString().slice(0, 10);
const lastmod = (page: Page) => {
  if (!history) return previous.get(url(page.path));
  const files = ['../app', '../content', ...(page.path === '/' ? ['data', '../browser', 'map.css'] : ['information.css'])];
  try {
    if (git('status', '--porcelain', '--', ...files)) return today;
    return git('log', '-1', '--format=%cs', '--', ...files) || previous.get(url(page.path));
  } catch { return previous.get(url(page.path)); }
};
const entry = (page: Page) => { const date = lastmod(page); return `  <url><loc>${url(page.path)}</loc>${date ? `<lastmod>${date}</lastmod>` : ''}</url>`; };
await writeFile(`${publicDir}sitemap.xml`, `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${[home, ...indexed].map(entry).join('\n')}
</urlset>
`);

await writeFile(new URL('../../docs/app-store-copy.md', import.meta.url), appStoreCopy());

// A plain-text summary for AI search and answer engines (llmstxt.org).
await writeFile(`${publicDir}llms.txt`, `# RydAR

> RydAR (rydar.org) is a free map of the ${fmt(datasetCurves)} curves in the RydAR dataset, on roads across the United States, in ${datasetCoverage}, and an iPhone app that speaks a suggested speed before tight curves ("Slow to 25 mph for the curve ahead."). The suggested speed comes from V = √(15 · R · (e + f)) and is separate from posted speed limits. The app works across the United States (50 states and DC) offline, with the curve data built in.

- Map: works in any browser, no account. Opens on the whole United States with a curve count for every county; zoom in for individual curves.
- iPhone app: free on the App Store (${site.appStore}). The curve data is stored on the phone. Driver mode and Teen driver mode.
- Source code: ${site.source}

## Pages

${[home, ...pages].map((page) => `- [${page.title}](${url(page.path)}): ${page.description}`).join('\n')}
`);
console.log(`Prepared ${cards.length} social cards, sitemap, llms.txt, and routes.`);
