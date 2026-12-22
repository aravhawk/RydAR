import assert from 'node:assert/strict';
import { test } from 'node:test';
import { appStoreCopy } from '../content/app-store.ts';
import { home } from '../content/pages.ts';
import { fmt, stats } from '../content/stats.ts';
import { datasetCurves, totals } from '../content/totals.ts';

import { readSiteFile as read } from '../scripts/built-site.ts';
const pagesWithCounts = ['index.html', 'iphone-app.html', 'how-it-works.html', 'data-and-privacy.html', 'curve-speed-calculator.html', 'llms.txt'];

test('curve-totals.json adds up and records the manifest it came from', () => {
  const states = Object.values(totals.states);
  assert.equal(states.length, 51);
  assert.equal(totals.total.states, 51);
  assert.equal(states.reduce((sum, state) => sum + state.curves, 0), datasetCurves);
  assert.equal(states.filter((state) => state.hosted).reduce((sum, state) => sum + state.curves, 0), totals.total.hosted_curves);
  assert.match(totals.manifest.sha256, /^[0-9a-f]{64}$/);
  assert.equal(totals.generated_by, 'python3 tools/curves_hf/export_totals.py');
  assert.deepEqual(Object.keys(totals.states).sort(), Object.keys(stats.states).sort());
});

test('every curve count on the site is the dataset total from curve-totals.json', async () => {
  const total = fmt(datasetCurves);
  const old = fmt(stats.total.curves);
  assert.notEqual(old, total);
  for (const name of pagesWithCounts) {
    const text = await read(name);
    assert(text.includes(total), `${name} does not quote ${total}`);
    assert(!text.includes(old), `${name} still quotes the older count ${old}`);
  }
  const html = await read('index.html');
  for (const tag of ['name="description"', 'property="og:description"', 'name="twitter:description"']) {
    assert(html.includes(`<meta ${tag} content="${home.description}">`), `homepage ${tag} description`);
  }
  assert(html.includes(`Showing ${total} curves in the United States</p>`));
  assert(html.includes(`Free map of the ${total} curves in the RydAR dataset`), 'JSON-LD WebApplication description');
  assert(home.description.includes(`${total} U.S. curve records`));
  assert(appStoreCopy().includes(`${total} curve records`));
  assert(!appStoreCopy().includes(old));
});

test('no page claims every curve on every road', async () => {
  for (const name of pagesWithCounts) assert.doesNotMatch(await read(name), /every curve on every road/i, name);
});

test('the map keeps its own label for the bundled counts when the dataset is unreachable', async () => {
  const html = await read('index.html');
  assert.match(html, /\(county counts; the map draws the 50 sharpest in each county\)/);
  assert.match(html, /hostedPending/);
});
