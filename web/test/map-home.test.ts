import assert from 'node:assert/strict';
import { readFile, readdir } from 'node:fs/promises';
import { gunzipSync } from 'node:zlib';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { pages, site } from '../content/pages.ts';
import { stats } from '../content/stats.ts';
import { datasetCurves } from '../content/totals.ts';

const publicDir = fileURLToPath(new URL('../public/', import.meta.url));
import { readSiteFile as read } from '../scripts/built-site.ts';

test('the homepage is the map and opens on the whole United States', async () => {
  const html = await read('index.html');
  assert.match(html, /<main id="map" aria-label="Map of curves across the United States">/);
  assert.match(html, /US_BOUNDS = \[\[-125\.2, 24\.2\], \[-66\.6, 49\.6\]\]/);
  assert.match(html, /"\/data\/us-counties\.geojson", "\/data\/us-states\.geojson"/);
  assert.match(html, new RegExp(`Showing ${datasetCurves.toLocaleString('en-US')} curves in the United States`));
  assert.doesNotMatch(html, /bounds: \[\[-94\.8, 33\.0\]/, 'the map must not open on Arkansas');
  assert.doesNotMatch(html, /curves-arkansas|arkansas-counties/);
  assert.match(html, /name="geo\.region" content="US"/);
});

test('the homepage state and county pickers cover every state and DC from the data, not Arkansas first', async () => {
  const html = await read('index.html');
  assert.match(html, /<option value="">All states<\/option>/);
  assert.match(html, /<option value="">All counties<\/option>/);
  assert.doesNotMatch(html, /All of Arkansas/);
});

test('the map keeps data credit and the privacy and support links', async () => {
  const html = await read('index.html');
  assert.match(html, /© OpenStreetMap contributors \(ODbL\)/);
  assert.match(html, /U\.S\. Census Bureau/);
  assert.match(html, /href="\/data-and-privacy">Privacy</);
  assert.match(html, /href="mailto:support@rydar\.org"[^>]*>Support</);
  assert.match(html, /apps\.apple\.com\/us\/app\/rydar-safe-driving\/id6827042655/);
});

test('the page set is the v1 set plus the Validation Lab: map, iPhone app, how it works, calculator, lab, privacy', () => {
  assert.deepEqual(pages.map((page) => page.path), ['/iphone-app', '/how-it-works', '/curve-speed-calculator', '/validation-lab', '/data-and-privacy']);
});

test('v1 and v2 addresses redirect to the map', async () => {
  const redirects = (await read('_redirects')).split('\n');
  for (const rule of ['/states / 301!', '/states/texas /?state=TX 301!', '/arkansas-curve-map /?state=AR 301!', '/states/arkansas/benton-county /?county=05007 301!', '/arkansas-curve-map/benton-county.html /?county=05007 301!']) {
    assert.ok(redirects.includes(rule), rule);
  }
  assert.ok(redirects.includes('/data-and-privacy.html /data-and-privacy 301!'));
  assert.ok(redirects.includes('/iphone-app.html /iphone-app 301!'));
});

test('every page footer links to the repository and its Code of Conduct', async () => {
  const repo = 'https://github.com/aravhawk/RydAR';
  for (const name of ['index.html', ...pages.map(page => page.path.slice(1) + '.html')]) {
    const footer = (await read(name)).match(/<footer>(.*?)<\/footer>/s)?.[1];
    assert.ok(footer, name);
    assert.ok(footer.includes(`<a href="${repo}">GitHub</a>`), name);
    assert.ok(footer.includes(`<a href="${repo}/blob/main/CODE_OF_CONDUCT.md">Code of Conduct</a>`), name);
  }
});

test('information pages are v1 style: logo only in the header, links in the footer, no state pages', async () => {
  for (const name of ['iphone-app.html', 'how-it-works.html', 'curve-speed-calculator.html', 'data-and-privacy.html']) {
    const html = await read(name);
    assert.match(html, /<header class="top">\s*<a class="wordmark"/);
    assert.doesNotMatch(html, /<nav aria-label="Main">/);
    assert.match(html, /<nav aria-label="Footer"><a href="\/">Map<\/a>/);
    const footer = html.split('<footer>')[1];
    assert(footer.includes('This site is powered by <a href="https://www.netlify.com">Netlify</a>.'));
    assert(footer.includes(`href="${site.appStore}" rel="noopener">RydAR on the App Store</a>`));
    assert.doesNotMatch(html, /href="\/states/);
  }
});

test('the support and data-sharing copy matches 2.0.1', async () => {
  const text = (html: string) => html.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ');
  const app = text(await read('iphone-app.html'));
  assert.match(app, /Where do I get help\?/);
  assert.match(app, /Teen trips are never shared/);
  const privacy = text(await read('data-and-privacy.html'));
  assert.match(privacy, /Off until you tap Share on the Help map curves step/);
  assert.match(privacy, /Trips in Teen driver mode are never uploaded/);
  assert.match(privacy, /Only after you tap Share on the Help map curves step/);
});

test('curve lines ship as one chunk per state and DC, at most 50 per county', async () => {
  const dir = `${publicDir}data/curves/`;
  const files = (await readdir(dir)).sort();
  assert.deepEqual(files, Object.keys(stats.states).sort().map((code) => `${code}.json.gz`));
  type County = {fips: string; state: string};
  const counties: County[] = JSON.parse(await read('data/us-counties.geojson')).features.map((feature: {properties: County}) => feature.properties);
  const fipsState = new Map(counties.map((county) => [county.fips, county.state]));
  let total = 0;
  for (const file of files) {
    const code = file.slice(0, 2);
    const data = JSON.parse(gunzipSync(await readFile(dir + file)).toString());
    const perCounty = new Map();
    for (const feature of data.features) {
      const p = feature.properties;
      assert.equal(fipsState.get(p.county), code, `${file}: ${p.id} is in another state`);
      assert.equal(feature.geometry.type, 'LineString');
      assert.ok(p.radius_ft >= 50 && p.radius_ft < 600, `${file}: ${p.id} radius ${p.radius_ft}`);
      if (code !== 'AR') assert.equal(p.surface, '', `${file}: surface is unknown outside Arkansas`);
      perCounty.set(p.county, (perCounty.get(p.county) || 0) + 1);
    }
    for (const [county, count] of perCounty) assert.ok(count <= 50, `${file}: ${county} has ${count}`);
    total += data.features.length;
  }
  assert.equal(total, 157136);
});
