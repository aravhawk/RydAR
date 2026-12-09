import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { states } from '../content/stats.mjs';

const publicDir = fileURLToPath(new URL('../public/', import.meta.url));
const read = (name) => readFile(`${publicDir}${name}`, 'utf8');
const navOf = (html, label) => html.match(new RegExp(`<nav aria-label="${label}">.*?</nav>`))?.[0] ?? '';

test('no page singles out Arkansas in its navigation or head', async () => {
  for (const name of ['index.html', 'states.html', 'iphone-app.html', 'how-it-works.html', 'data-and-privacy.html', 'states/texas.html', 'states/arkansas.html', 'states/arkansas/benton-county.html']) {
    const html = await read(name);
    for (const label of ['Main', 'Footer']) {
      const nav = navOf(html, label);
      assert.ok(nav, `${name}: ${label} navigation`);
      assert.doesNotMatch(nav, /arkansas/i, `${name}: ${label} navigation`);
    }
    assert.match(html, /<meta name="geo\.region" content="US">/, `${name}: geo.region`);
    assert.doesNotMatch(html, /US-AR|geo\.placename/, `${name}: state-specific geo tag`);
  }
});

test('the homepage lists every state and DC and names none first', async () => {
  const html = await read('index.html');
  const listed = [...html.matchAll(/<a href="\/states\/([a-z-]+)" class="us-state"/g)].map((match) => match[1]);
  assert.equal(listed.length, states.length);
  assert.deepEqual(new Set(listed), new Set(states.map((state) => state.slug)));
});

test('removed Arkansas-only pages redirect to the equal pages and leave the sitemap', async () => {
  const redirects = (await read('_redirects')).split('\n');
  for (const rule of ['/map/arkansas /states/arkansas 301!', '/map/arkansas.html /states/arkansas 301!', '/arkansas-curve-map /states/arkansas 301!', '/arkansas-curve-map/benton-county /states/arkansas/benton-county 301!']) {
    assert.ok(redirects.includes(rule), rule);
  }
  const sitemap = await read('sitemap.xml');
  assert.doesNotMatch(sitemap, /\/map\/|arkansas-curve-map/);
  assert.ok(sitemap.includes('<loc>https://rydar.org/states/arkansas</loc>'));
});

test('llms.txt mentions Arkansas only in the state list', async () => {
  const lines = (await read('llms.txt')).split('\n').filter((line) => /arkansas/i.test(line));
  assert.equal(lines.length, 1);
  assert.match(lines[0], /^- \[Arkansas\]\(https:\/\/rydar\.org\/states\/arkansas\): [\d,]+ curves$/);
});
