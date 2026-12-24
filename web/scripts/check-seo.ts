import { readPage, pagesDir } from './built-site.ts';
import assert from 'node:assert/strict';
import { access, readFile, readdir } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { home, pages, site } from '../content/pages.ts';
import { stats, fmt } from '../content/stats.ts';
import { totals, datasetCurves } from '../content/totals.ts';
import { appStoreCopy } from '../content/app-store.ts';
import { lab, batch } from '../content/lab.ts';

const publicDir = fileURLToPath(new URL('../public/', import.meta.url));
const entries = [home, ...pages];
const isType = (node: {'@type': string | string[]}, type: string) => ([] as string[]).concat(node['@type']).includes(type);
const knownPaths = new Set(entries.map((page) => page.path));
const decode = (value: string) => value.replaceAll('&amp;', '&').replaceAll('&quot;', '"').replaceAll('&lt;', '<').replaceAll('&gt;', '>');
const titles = new Set();
const descriptions = new Set();
const links = new Map();
const htmlByPath = new Map();
const imageOwner = new Map();

for (const page of entries) {
  const html = await readPage(`${page.path === '/' ? 'index' : page.path.slice(1)}.html`);
  htmlByPath.set(page.path, html);
  assert.equal((html.match(/<h1\b/g) || []).length, 1, `${page.path}: exactly one H1`);
  assert.match(html, /<html lang="en">/);
  assert.doesNotMatch(html, /(?:name="robots"[^>]*content="[^"]*noindex|class="seo")/);
  const title = decode(html.match(/<title>(.*?)<\/title>/s)?.[1] || '');
  assert.equal(title, page.title);
  // Google truncates around 60 characters of title and 160 of description.
  assert(title.length <= 60, `${page.path}: title is ${title.length} characters`);
  assert(title.includes('RydAR'), `${page.path}: title should carry the brand`);
  assert(page.description.length <= 160, `${page.path}: description is ${page.description.length} characters`);
  assert(!titles.has(title), `Duplicate title: ${title}`);
  titles.add(title);
  const description = decode(html.match(/<meta name="description" content="([^"]+)"/)?.[1] || '');
  assert.equal(description, page.description);
  assert(!descriptions.has(description), `Duplicate description: ${page.path}`);
  descriptions.add(description);
  assert(html.includes(`<meta name="apple-itunes-app" content="app-id=${site.appStoreId}">`), `${page.path}: missing Smart App Banner`);
  assert(html.includes(site.appStore), `${page.path}: missing App Store link`);
  assert.doesNotMatch(html, /testflight/i, `${page.path}: TestFlight reference`);
  const canonical = html.match(/<link rel="canonical" href="([^"]+)"/g) || [];
  assert.equal(canonical.length, 1);
  assert(canonical[0].includes(`href="${site.origin}${page.path}"`), `${page.path}: canonical mismatch`);
  for (const [key, value] of [['og:title', title], ['og:description', description], ['og:url', `${site.origin}${page.path}`]]) {
    assert(html.includes(`property="${key}" content="`));
    const actual = decode(html.match(new RegExp(`<meta property="${key}" content="([^"]+)"`))![1]);
    assert.equal(actual, value);
  }
  // Social previews: every Open Graph and Twitter tag, and the image file those tags point at.
  const tag = (attr: string, key: string) => {
    const found = html.match(new RegExp(`<meta ${attr}="${key}" content="([^"]*)"`));
    assert(found, `${page.path}: missing ${key}`);
    return decode(found[1]);
  };
  assert.equal(tag('property', 'og:type'), 'website');
  assert.equal(tag('property', 'og:site_name'), 'RydAR');
  assert.equal(tag('property', 'og:locale'), 'en_US');
  assert.equal(tag('name', 'twitter:card'), 'summary_large_image');
  assert.equal(tag('name', 'twitter:title'), title);
  assert.equal(tag('name', 'twitter:description'), description);
  const image = tag('property', 'og:image');
  assert.equal(image, page.card ? `${site.origin}/og/${page.path.slice(1).replaceAll('/', '-')}.png` : `${site.origin}/og-image.png`, `${page.path}: unexpected social image`);
  assert.equal(tag('name', 'twitter:image'), image);
  assert.equal(tag('property', 'og:image:type'), 'image/png');
  assert.equal(tag('property', 'og:image:width'), '1200');
  assert.equal(tag('property', 'og:image:height'), '630');
  const alt = tag('property', 'og:image:alt');
  assert(alt.length >= 20 && alt.length <= 420, `${page.path}: og:image:alt is ${alt.length} characters`);
  assert.equal(tag('name', 'twitter:image:alt'), alt);
  assert(!imageOwner.has(image) || image.endsWith('/og-image.png'), `${page.path}: shares its social image with ${imageOwner.get(image)}`);
  imageOwner.set(image, page.path);
  const png = await readFile(`${publicDir}${image.slice(site.origin.length + 1)}`);
  assert.equal(png.subarray(1, 4).toString(), 'PNG', `${image}: not a PNG`);
  assert.deepEqual([png.readUInt32BE(16), png.readUInt32BE(20)], [1200, 630], `${image}: must be 1200x630`);
  assert(png.length < 300 * 1024, `${image}: ${png.length} bytes is heavy for a preview`);
  // Copy rules for everything a crawler or a feed shows.
  for (const text of [title, description, alt]) assert.doesNotMatch(text, /\u2014/, `${page.path}: no em dashes in metadata`);
  // Next metadata: icons, manifest, theme color, one language.
  for (const required of ['<link rel="icon" href="/favicon.ico"', '<link rel="icon" href="/logo.svg"', '<link rel="apple-touch-icon" href="/apple-touch-icon.png">', '<link rel="manifest" href="/manifest.webmanifest">', '<meta name="theme-color" content="#062e38">', '<meta name="viewport"']) {
    assert(html.includes(required), `${page.path}: missing ${required}`);
  }
  assert.doesNotMatch(html, /hreflang/, `${page.path}: the site is English only, so it has no hreflang`);
  const data = JSON.parse(html.match(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/)?.[1] || 'null');
  assert.equal(data['@context'], 'https://schema.org');
  type SchemaNode = { aggregateRating?: unknown; review?: unknown; "@type": string | string[]; name: string; logo: {url: string}; url: string; primaryImageOfPage: {url: string}; itemListElement: {item: string}[]; mainEntity: {name: string; acceptedAnswer: {text: string}}[] };
  const graph: SchemaNode[] = data['@graph'];
  assert.equal(graph.find((node) => isType(node, 'WebSite'))!.name, 'RydAR');
  assert(graph.find((node) => isType(node, 'Organization'))!.logo.url, 'Organization needs a logo');
  const webPage = graph.find((node) => isType(node, 'WebPage'))!;
  assert.equal(webPage.url, `${site.origin}${page.path}`);
  assert.equal(webPage.name, title);
  assert.equal(webPage.primaryImageOfPage.url, image, `${page.path}: JSON-LD image must match og:image`);
  if (page.path !== '/') {
    const crumbs = graph.find((node) => isType(node, 'BreadcrumbList'))!.itemListElement;
    assert.equal(crumbs.at(-1)!.item, webPage.url);
    assert.equal(crumbs.length, 2 + (page.parents?.length || 0), `${page.path}: breadcrumb depth`);
    assert(html.includes('aria-label="Breadcrumb"'));
    // Information pages should work without the map runtime or large data downloads.
    const markup = html.replace(/<script type="application\/ld\+json">[\s\S]*?<\/script>/, '');
    assert.doesNotMatch(markup, /maplibre|curves-arkansas-\d\.geojson/, `${page.path}: loads the map runtime`);
    if (!page.script) assert.doesNotMatch(html.replace(/<script src="\/_next\/[^>]+><\/script>/g, ""), /<script(?! type="application\/ld\+json")/, `${page.path}: unexpected script`);
  }
  // Structured FAQs must match questions a visitor can actually read on the page.
  const faq = page.blocks?.find((item) => item.type === 'faq');
  if (faq) {
    assert(isType(webPage, 'FAQPage'), `${page.path}: FAQ block without FAQPage data`);
    assert.equal(webPage.mainEntity.length, faq.items.length);
    for (const [question, answer, spanish] of faq.items) {
      assert(html.includes(`<summary>${question}`), `${page.path}: FAQ "${question}" not visible`);
      assert.doesNotMatch(answer, /<\/?p\b/, 'FAQ answers must be inline markup');
      if (spanish) assert(html.includes(`<p lang="es">${spanish}</p>`));
    }
  } else {
    assert(!isType(webPage, 'FAQPage'), `${page.path}: FAQPage data without visible questions`);
  }
  for (const node of graph) {
    assert(!node.aggregateRating && !node.review, 'Do not invent ratings or reviews');
  }
  const destinations = [];
  for (const [, attr, raw] of html.matchAll(/\b(href|src)="([^"]+)"/g)) {
    const value = decode(raw);
    if (/^(https?:|data:)/.test(value)) continue;
    if (value.startsWith('mailto:')) {
      assert.equal(attr, 'href', `${page.path}: email link must use href`);
      assert.equal(value, `mailto:${site.supportEmail}`, `${page.path}: unexpected email address`);
      continue;
    }
    const target = new URL(value, `${site.origin}${page.path}`);
    if (knownPaths.has(target.pathname)) {
      if (attr === 'href') destinations.push(target.pathname);
    } else {
      if (target.pathname.startsWith('/_next/')) await access(new URL('../../' + target.pathname.slice(7), pagesDir));
      else await access(`${publicDir}${target.pathname}`);
    }
    if (target.hash) {
      const targetHTML = htmlByPath.get(target.pathname) || await readPage(`${target.pathname === '/' ? 'index' : target.pathname.slice(1)}.html`);
      assert(targetHTML.includes(`id="${target.hash.slice(1)}"`), `${page.path}: broken anchor ${value}`);
    }
  }
  links.set(page.path, destinations);
}

// All indexable pages must be discoverable through ordinary HTML links from home.
const reached = new Set();
const queue = ['/'];
while (queue.length) {
  const path = queue.shift();
  if (reached.has(path)) continue;
  reached.add(path);
  queue.push(...links.get(path));
}
assert.deepEqual(reached, knownPaths);
const sitemap = await readFile(`${publicDir}sitemap.xml`, 'utf8');
assert(sitemap.includes('xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"'));
for (const [, date] of sitemap.matchAll(/<lastmod>(.*?)<\/lastmod>/g)) {
  assert(/^\d{4}-\d{2}-\d{2}$/.test(date) && date <= new Date().toISOString().slice(0, 10), `Bad sitemap lastmod: ${date}`);
}
assert.deepEqual(new Set([...sitemap.matchAll(/<loc>(.*?)<\/loc>/g)].map((match) => match[1])), new Set(entries.map((page) => `${site.origin}${page.path}`)));
const robots = await readFile(`${publicDir}robots.txt`, 'utf8');
assert(robots.includes(`Sitemap: ${site.origin}/sitemap.xml`));
assert.doesNotMatch(robots, /^Disallow:\s*\/\s*$/m);
const redirects = (await readFile(`${publicDir}_redirects`, 'utf8')).trim().split('\n');
assert.deepEqual(redirects.slice(0, 2), ['/index / 301!', '/index.html / 301!']);
const canonicalPages = entries.filter(({ path }) => path !== '/');
const countyFile = JSON.parse(await readFile(`${publicDir}data/us-counties.geojson`, 'utf8'));
const arkansasCounties = countyFile.features.filter((feature: { properties: { state: string; }; }) => feature.properties.state === 'AR').length;
assert.equal(redirects.length, 2 + canonicalPages.length + 2 * (4 + Object.keys(stats.states).length + 2 * arkansasCounties), 'one redirect pair per page and per old address');
for (const { path } of canonicalPages) {
  assert(redirects.includes(`${path}.html ${path} 301!`), `${path}: missing canonical redirect`);
  await access(new URL(`${path.slice(1)}.html`, pagesDir));
}
// Every address an earlier version of the site used still works and opens the map where it pointed.
const oldAddresses = [['/states', '/'], ['/map', '/'], ['/states/texas', '/?state=TX'], ['/states/arkansas/benton-county', '/?county=05007'], ['/arkansas-curve-map/benton-county', '/?county=05007']];
for (const [old, path] of oldAddresses) {
  for (const source of [old, `${old}.html`]) assert(redirects.includes(`${source} ${path} 301!`), `${source}: missing permanent redirect to ${path}`);
}
for (const rule of redirects) {
  const [, to, status] = rule.split(' ');
  if (status !== '301!' || to === '/') continue;
  const target = new URL(to, site.origin);
  assert(knownPaths.has(target.pathname), `${rule}: redirect target is not a page`);
  if (target.pathname === '/') {
    const query = new URLSearchParams(target.search);
    assert(query.has('state') || query.has('county'), `${rule}: unknown query`);
    if (query.has('county')) assert(countyFile.features.some((feature: { properties: { fips: string|null; }; }) => feature.properties.fips === query.get('county')), `${rule}: unknown county`);
    if (query.has('state')) assert(Object.hasOwn(stats.states, query.get('state')!), `${rule}: unknown state`);
  }
}
assert(!redirects.some((rule) => rule.includes('*')), 'Unknown pages must reach the 404');
assert((await readFile(`${publicDir}llms.txt`, 'utf8')).startsWith('# RydAR'));
// The social cards on disk are exactly the ones pages point at; none are left over from removed pages.
assert.deepEqual(
  (await readdir(`${publicDir}og`)).sort(),
  entries.filter((page) => page.card).map((page) => `${page.path.slice(1).replaceAll('/', '-')}.png`).sort(),
  'public/og holds a card for every page that has one, and nothing else',
);
// The web app manifest: installable (192 and 512 PNGs, one maskable) and every icon real.
const manifest = JSON.parse(await readFile(`${publicDir}manifest.webmanifest`, 'utf8'));
assert.equal(manifest.theme_color, '#062e38');
assert.equal(manifest.start_url, '/');
assert.equal(manifest.lang, 'en-US');
assert(manifest.id && manifest.scope, 'manifest needs an id and a scope');
for (const icon of manifest.icons) {
  const file = await readFile(`${publicDir}${icon.src.slice(1)}`);
  if (icon.type === 'image/png') {
    const [w, h] = [file.readUInt32BE(16), file.readUInt32BE(20)];
    assert.equal(`${w}x${h}`, icon.sizes, `${icon.src}: declared ${icon.sizes}`);
  }
}
for (const size of ['192x192', '512x512']) assert(manifest.icons.some((icon: {sizes: string; type: string; purpose?: string}) => icon.sizes === size && icon.type === 'image/png' && (icon.purpose || 'any') === 'any'), `manifest needs a ${size} PNG icon`);
assert(manifest.icons.some((icon: { purpose: string; type: string; }) => icon.purpose === 'maskable' && icon.type === 'image/png'), 'manifest needs a maskable icon');
assert((await readFile(`${publicDir}icons/icon-512.png`)).readUInt32BE(16) === 512);
// A missing page must not be indexed or claim a canonical address.
const notFound = await readPage('_not-found.html');
assert.match(notFound, /<meta name="robots" content="noindex">/);
assert.doesNotMatch(notFound, /rel="canonical"/);
// Curve counts. content/curve-totals.json (tools/curves_hf/export_totals.py, from the published dataset manifest) is the
// only source of a curve count that a page, llms.txt or the README quotes; content/stats.json (the older per-county
// counts the bundled fallback map draws from) is checked for consistency but never quoted.
const totalStates = Object.values(totals.states);
assert.equal(totalStates.length, 51, 'curve-totals.json lists the 50 states and DC');
assert.equal(totals.total.states, 51);
assert.equal(totalStates.reduce((sum, state) => sum + state.curves, 0), datasetCurves, 'curve-totals.json: total.curves is not the sum of its states');
assert.equal(totalStates.filter((state) => state.hosted).reduce((sum, state) => sum + state.curves, 0), totals.total.hosted_curves, 'curve-totals.json: hosted_curves');
assert.match(totals.manifest.sha256, /^[0-9a-f]{64}$/, 'curve-totals.json: manifest digest');
for (const code of totals.manifest.excluded_states as (keyof typeof totals.states)[]) assert(!totals.states[code].hosted, `curve-totals.json: ${code} is excluded but marked hosted`);
const stateEntries = Object.values(stats.states);
const counted = stateEntries.filter((state) => state.curves !== null);
assert.equal(stats.total.curves, counted.reduce((sum, state) => sum + state.curves, 0), 'stats.json: total.curves is not the sum of its states');
assert.equal(stats.total.states_with_counts, counted.length);
assert.equal(stats.total.states_total, stateEntries.length);
assert.equal(stateEntries.length, 51, 'stats.json lists the 50 states and DC');
for (const state of counted) {
  if (state.paved !== null) assert.equal(state.paved + state.unpaved, state.curves, `stats.json: ${state.name} paved + unpaved is not curves`);
  if (!state.counties) continue;
  assert.equal(Object.keys(state.counties).length, state.county_count, `stats.json: ${state.name} county_count`);
  assert.equal(Object.values(state.counties).reduce((sum, county) => sum + county.curves, 0), state.curves, `stats.json: ${state.name} counties do not sum to its curves`);
}
const everyNumber = new Set();
const collect = (value: unknown) => {
  if (typeof value === 'number') everyNumber.add(value);
  else if (value && typeof value === 'object') Object.values(value).forEach(collect);
};
collect(stats.states);
collect(stats.total);
collect(totals.total);
everyNumber.delete(stats.total.curves);
const labNumbers = new Set<number>();
const collectLab = (value: unknown) => {
  if (typeof value === 'number') labNumbers.add(value);
  else if (value && typeof value === 'object') Object.values(value).forEach(collectLab);
};
collectLab(lab);
collectLab(batch);
const quotable = new Set([datasetCurves, ...totalStates.map((state) => state.curves)]);
const readme = await readFile(new URL('../../README.md', import.meta.url), 'utf8');
const quoted = new Map([...htmlByPath].map(([path, html]) => [path, html.replace(/<(script|style)\b(?![^>]*ld\+json)[\s\S]*?<\/\1>/g, '')]));
quoted.set('llms.txt', await readFile(`${publicDir}llms.txt`, 'utf8'));
quoted.set('README.md', readme);
for (const [where, text] of quoted) {
  for (const [, digits] of text.matchAll(/(\d{1,3}(?:,\d{3})*)\s+(?:mapped\s+)?(?:curves|bends)\b/g)) {
    assert(quotable.has(Number(digits.replaceAll(',', ''))), `${where}: "${digits} curves" is not a curve count in curve-totals.json`);
  }
  for (const [digits] of text.matchAll(/\b\d{1,3}(?:,\d{3}){2,}\b|\b\d{2,3},\d{3}\b/g)) {
    // The Validation Lab page quotes lab counts, which come from lab-summary.json (written by tools/validation-lab).
    const n = Number(digits.replaceAll(',', ''));
    if (where === '/validation-lab' && labNumbers.has(n)) continue;
    assert(everyNumber.has(n), `${where}: ${digits} matches no count in curve-totals.json or stats.json`);
  }
}
const total = fmt(datasetCurves);
assert(home.description.includes(`${total} U.S. curve records`), `/: description should quote ${total} U.S. curve records`);
assert(htmlByPath.get('/').includes(`Showing ${total} curves in the United States`), '/: the map page should state the dataset count before scripts run');
const llms = quoted.get('llms.txt');
assert(llms.includes(`${total} curves in the RydAR dataset, on roads across the United States`), 'llms.txt: dataset count');
// The map's county layer must agree with stats.json: one feature per county, and the counts add up.
assert.equal(countyFile.features.length, stats.total.counties_with_counts, 'us-counties.geojson: one feature per county');
assert.equal(countyFile.features.reduce((sum: number, feature: {properties: {curves: number}}) => sum + feature.properties.curves, 0), stats.total.curves, 'us-counties.geojson: county counts do not add up to stats.json');
const stateFile = JSON.parse(await readFile(`${publicDir}data/us-states.geojson`, 'utf8'));
assert.equal(stateFile.features.length, 51, 'us-states.geojson: 50 states and DC');
for (const feature of stateFile.features) assert.equal(feature.properties.curves, stats.states[feature.properties.code as keyof typeof stats.states].curves, `us-states.geojson: ${feature.properties.code}`);
assert.equal(await readFile(new URL('../../docs/app-store-copy.md', import.meta.url), 'utf8'), appStoreCopy(), 'docs/app-store-copy.md is stale: run pnpm run build');
// Every state is equal: no Arkansas nav, footer item or geo tag. Arkansas appears only in the origin-story line and
// in the Arkansas GIS Office data credit.
for (const [path, html] of htmlByPath) {
  assert.doesNotMatch(html, /geo\.(region|placename)[^>]*US-AR|name="geo\.placename"/, `${path}: Arkansas geo tag`);
  assert(html.includes('<meta name="geo.region" content="US">'), `${path}: geo.region should be US`);
  assert(!/\/map\/arkansas|arkansas-curve-map|\/states\b/.test(html), `${path}: links to a removed page`);
  const navHtml = html.match(/<nav\b[^>]*>[\s\S]*?<\/nav>/g)?.filter((nav: string) => !/Breadcrumb/.test(nav)).join('') || '';
  assert.doesNotMatch(navHtml, /arkansas/i, `${path}: Arkansas in site navigation`);
  let body = html.replace(/<script type="application\/ld\+json">[\s\S]*?<\/script>/g, '').replaceAll('Arkansas GIS Office', 'the state GIS office').replace(/href="[^"]*"/g, '');
  if (path === '/how-it-works') body = body.replace('road lines</a> for Arkansas.', 'road lines</a>.').replace(/<details><summary>Where did RydAR start\?[\s\S]*?<\/details>/, '');
  assert(!/arkansas/i.test(body), `${path}: Arkansas outside the origin-story line and the data credit`);
}
const sitemapUrls = [...sitemap.matchAll(/<loc>(.*?)<\/loc>/g)].map((match) => match[1]);
assert(!sitemapUrls.some((loc) => /\/map\/|arkansas-curve-map/.test(loc)), 'sitemap lists a removed page');
assert(!/arkansas/i.test(llms), 'llms.txt mentions Arkansas');
console.log(`SEO checks passed: ${entries.length} crawlable pages, unique metadata, Open Graph and Twitter cards, social images, JSON-LD, FAQs, canonical URLs, sitemap, redirects (old state and county addresses included), counts that match curve-totals.json, and a fallback map layer that adds up.`);
