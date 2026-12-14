import { readSiteFile } from '../scripts/built-site.ts';
import type { Row } from '../browser/tiles.mts';
import type { Options, RenderRequest, RenderResult } from '../browser/controller.mts';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { gzipSync } from 'node:zlib';
import { LINE_MINZOOM, PROFILES, pickProfile, resolveBaseUrl } from '../browser/config.mts';
import { createController } from '../browser/controller.mts';
import {
  allocateBudget, applyHostedCounts, buildCollections, decodePath, fetchTile, joinUrl, parseManifest, selectTiles, simplify, toleranceFor,
} from '../browser/tiles.mts';

const publicDir = fileURLToPath(new URL('../public/', import.meta.url));
const BASE = 'https://huggingface.co/datasets/example/rydar-curves/resolve/main/';

function path(coords: number[][]) {
  const flat: number[] = [];
  coords.forEach(([x, y], i: number) => {
    const [px, py] = i ? coords[i - 1] : [0, 0];
    flat.push(i ? x - px : x, i ? y - py : y);
  });
  return flat;
}

const row = (id: string, county: string, radius: number, coords: number[][], surface = 0, road = ''): Row => [id, county, radius, 40, surface, road, path(coords)];
const tileBody = (rows: Row[], z = 9, x = 1, y = 1) => ({ v: 1, z, x, y, n: rows.length, c: rows });
const gz = (value: unknown) => gzipSync(JSON.stringify(value));
const response = (body: Buffer<ArrayBuffer>, status = 200) => ({ ok: status >= 200 && status < 300, status, arrayBuffer: async () => body.buffer.slice(body.byteOffset, body.byteOffset + body.byteLength), json: async () => JSON.parse(Buffer.from(body).toString()) });

function manifestJson(extra = {}) {
  return {
    schema: 'rydar-curves-tiles',
    version: 1,
    coordinate_scale: 100000,
    tile_path: 'tiles/{z}/{x}/{y}.json.gz',
    tile_fields: ['z', 'x', 'y', 'n', 'bytes', 'sha256', 'west', 'south', 'east', 'north'],
    states: ['RI', 'DC'],
    excluded_states: ['AR', 'NJ'],
    attribution: 'Curves: © OpenStreetMap contributors (ODbL)',
    counties: { '44007': 3, '11001': 1 },
    totals: { curves: 4, tiles: 2, bytes: 200 },
    tiles: [
      [9, 150, 190, 3, 100, 'aaaa', -71.6, 41.5, -71.2, 42.0],
      [8, 74, 99, 1, 100, 'bbbb', -77.2, 38.7, -76.9, 39.0],
    ],
    ...extra,
  };
}

const jsonResponse = (value: unknown, status = 200) => response(Buffer.from(JSON.stringify(value)), status);

test('manifest parsing reads the tile table and refuses other schemas', () => {
  const manifest = parseManifest(manifestJson());
  assert.equal(manifest.tiles.length, 2);
  assert.equal(manifest.tiles[0].path, 'tiles/9/150/190.json.gz');
  assert.deepEqual(manifest.excludedStates, ['AR', 'NJ']);
  assert.throws(() => parseManifest({ ...manifestJson(), version: 2 }));
  assert.throws(() => parseManifest({ ...manifestJson(), tile_fields: ['z', 'x'] }));
  assert.throws(() => parseManifest(null));
});

test('tiles are chosen by view, nearest to the centre first, and capped', () => {
  const { tiles } = parseManifest(manifestJson());
  const nearRhodeIsland = selectTiles(tiles, { west: -71.5, east: -71.3, south: 41.6, north: 41.8 }, 24);
  assert.deepEqual(nearRhodeIsland.tiles.map((tile) => tile.z), [9]);
  const everything = selectTiles(tiles, { west: -80, east: -70, south: 38, north: 43 }, 1);
  assert.equal(everything.found, 2);
  assert.equal(everything.tiles.length, 1);
  assert.equal(everything.truncated, true);
  assert.equal(selectTiles(tiles, { west: 10, east: 11, south: 10, north: 11 }, 24).tiles.length, 0);
});

test('a view over the curve budget keeps the sharpest prefix of every tile', () => {
  assert.deepEqual(allocateBudget([10, 20], 100), [10, 20]);
  const cut = allocateBudget([30000, 10000, 5], 20000);
  assert.ok(cut[0] > cut[1] && cut[1] >= 1 && cut[2] >= 1);
  assert.ok(cut.reduce((a, b) => a + b, 0) <= 20000 + 3);
});

test('paths round-trip from the delta form and simplification keeps the ends', () => {
  const coords = [[-7132517, 4175392], [-7132523, 4175393], [-7132529, 4175393], [-7132534, 4175392]];
  const decoded = decodePath(path(coords));
  assert.deepEqual(decoded[0], [-71.32517, 41.75392]);
  assert.deepEqual(decoded.at(-1), [-71.32534, 41.75392]);
  const thin = simplify(decoded, 1);
  assert.deepEqual(thin, [decoded[0], decoded.at(-1)]);
  assert.equal(simplify(decoded, 0), decoded);
  assert.ok(toleranceFor(12) > toleranceFor(13) && toleranceFor(14) === 0);
});

test('lines mode builds both layers, points mode only dots, and a budget takes the first rows', () => {
  const rows = [
    row('44007-1-1', '44007', 80.5, [[-7132517, 4175392], [-7132523, 4175393], [-7132529, 4175394]], 0, 'Main St'),
    row('44007-1-2', '44007', 120, [[-7100000, 4100000], [-7100010, 4100010]], 2),
    row('44007-1-3', '44007', 400, [[-7000000, 4100000], [-7000010, 4100010]], 1),
  ];
  const lines = buildCollections([tileBody(rows)], [2], { mode: 'lines', zoom: 14 });
  assert.equal(lines.count, 2);
  assert.equal(lines.points.features.length, 2);
  assert.equal(lines.lines.features[0].geometry.coordinates.length, 3);
  assert.deepEqual(lines.points.features[0].geometry.coordinates, [-71.32523, 41.75393]);
  assert.deepEqual(lines.points.features[0].properties, { id: '44007-1-1', county: '44007', radius_ft: 80.5, deflection_deg: 40, surface: '', road: 'Main St' });
  assert.equal(lines.points.features[1].properties.surface, 'unpaved');
  const points = buildCollections([tileBody(rows)], [3], { mode: 'points', zoom: 10 });
  assert.equal(points.count, 3);
  assert.equal(points.lines.features.length, 0);
});

test('a tile is fetched, unzipped and checked against the manifest size', async () => {
  const body = gz(tileBody([row('1-1-1', '44007', 90, [[-7100000, 4100000], [-7100010, 4100010]])]));
  const urls: string[][] = [];
  const ok = await fetchTile(async (url, init) => { urls.push([url, init.cache]); return response(body); }, 'u', body.length);
  assert.equal(ok.ok, true);
  assert.equal(ok.tile.c.length, 1);
  assert.equal(urls[0][1], 'default');
  const plain = await fetchTile(async () => response(Buffer.from(JSON.stringify(tileBody([])))), 'u', 123);
  assert.equal(plain.ok, true, 'a tile the server already unzipped is accepted');
  const stale: string[] = [];
  const retried = await fetchTile(async (url, init: { cache: string; }) => { stale.push(init.cache); return response(init.cache === 'default' ? Buffer.concat([body, Buffer.from('x')]) : body); }, 'u', body.length);
  assert.equal(retried.ok, true);
  assert.deepEqual(stale, ['default', 'reload']);
  assert.deepEqual(await fetchTile(async () => response(Buffer.alloc(0), 429), 'u', 1), { ok: false, status: 429 });
  assert.deepEqual(await fetchTile(async () => { throw new TypeError('blocked'); }, 'u', 1), { ok: false, status: 0 });
  const garbage = await fetchTile(async () => response(Buffer.from('not json')), 'u', 1);
  assert.equal(garbage.ok, false);
});

function fakeWorker(handler: (request: RenderRequest) => RenderResult) {
  const calls: RenderRequest[] = [];
  return { calls, render: async (request: RenderRequest) => { calls.push(request); return handler(request); } };
}
const okResult = (request: RenderRequest, extra = {}) => ({ id: request.id, loaded: request.tiles.length, failed: [], count: 3, points: '{"type":"FeatureCollection","features":[]}', lines: '{"type":"FeatureCollection","features":[]}', ...extra });
const view = { bounds: { west: -71.5, east: -71.3, south: 41.6, north: 41.8 }, zoom: 12 };

function controllerWith({ fetchFn, worker = fakeWorker((r) => okResult(r)), now = () => 0, baseUrl = BASE }: Partial<Options> & Pick<Options, "fetchFn">) {
  return createController({ baseUrl, profile: PROFILES.desktop, fetchFn, worker, now });
}

test('with no base URL the hosted layer is off and nothing is requested', async () => {
  let fetched = 0;
  const controller = controllerWith({ baseUrl: '', fetchFn: async () => { fetched += 1; throw new Error("unexpected request"); } });
  assert.equal(controller.state, 'disabled');
  assert.equal((await controller.view(view)).skipped, true);
  assert.equal(fetched, 0);
});

test('a missing dataset (404) or a broken manifest leaves the page on the bundled fallback and asks once', async () => {
  for (const reply of [() => response(Buffer.alloc(0), 404), () => response(Buffer.from('<html>'), 200), () => jsonResponse({ schema: 'other' })]) {
    let fetched = 0;
    const controller = controllerWith({ fetchFn: async () => { fetched += 1; return reply(); } });
    assert.equal((await controller.view(view)).skipped, true);
    assert.equal(controller.state, 'unavailable');
    await controller.view(view);
    await controller.view(view);
    assert.equal(fetched, 1);
  }
});

test('a blocked network or a 429 backs off, keeps quiet, and tries again after the delay', async () => {
  for (const failure of [async () => { throw new TypeError('Failed to fetch'); }, async () => response(Buffer.alloc(0), 429)]) {
    let clock = 0;
    let fetched = 0;
    let healthy = false;
    const controller = controllerWith({
      now: () => clock,
      fetchFn: async () => { fetched += 1; return healthy ? jsonResponse(manifestJson()) : failure(); },
    });
    assert.equal((await controller.view(view)).skipped, true);
    assert.equal(controller.state, 'backoff');
    clock = 10000;
    assert.equal((await controller.view(view)).skipped, true);
    assert.equal(fetched, 1, 'no request while backing off');
    clock = 31000;
    healthy = true;
    const result = await controller.view(view);
    assert.equal(controller.state, 'ready');
    assert.equal(fetched, 2);
    assert.equal(result.skipped, undefined);
  }
});

test('a ready dataset loads only the tiles in view, from the configured base, and not below the minimum zoom', async () => {
  const worker = fakeWorker((r) => okResult(r));
  const controller = controllerWith({ fetchFn: async () => jsonResponse(manifestJson()), worker });
  const low = await controller.view({ ...view, zoom: PROFILES.desktop.minZoom - 1 });
  assert.equal(low.clear, true);
  assert.equal(worker.calls.length, 0);
  const result = await controller.view(view);
  assert.equal(worker.calls.length, 1);
  assert.deepEqual(worker.calls[0].tiles.map((tile) => tile.url), [`${BASE}tiles/9/150/190.json.gz`]);
  assert.equal(worker.calls[0].mode, 'lines');
  assert.equal(result.count, 3);
  assert.equal((await controller.view(view)).skipped, true, 'same view, nothing to redo');
  const points = await controller.view({ ...view, zoom: LINE_MINZOOM - 1 });
  assert.equal(points.mode, 'points');
  assert.equal(worker.calls.length, 2);
});

test('rate limiting on tiles keeps what loaded and backs off; all tiles missing turns the layer off', async () => {
  let clock = 0;
  const limited = fakeWorker((r) => okResult(r, { loaded: 0, count: 0, failed: r.tiles.map((t) => ({ url: t.url, status: 429 })) }));
  const controller = controllerWith({ fetchFn: async () => jsonResponse(manifestJson()), worker: limited, now: () => clock });
  const result = await controller.view(view);
  assert.equal(controller.state, 'backoff');
  assert.equal(result.failed, 1);
  assert.equal((await controller.view({ ...view, zoom: 13 })).skipped, true);
  const gone = fakeWorker((r) => okResult(r, { loaded: 0, count: 0, failed: r.tiles.map((t) => ({ url: t.url, status: 404 })) }));
  const missing = controllerWith({ fetchFn: async () => jsonResponse(manifestJson()), worker: gone });
  await missing.view(view);
  assert.equal(missing.state, 'unavailable');
});

test('only the same-origin curves override is honoured, so a link cannot point the page at another host', () => {
  assert.equal(resolveBaseUrl(''), BASE.replace('example', 'aravhawk'));
  assert.equal(resolveBaseUrl('?curves=/data/curves-hf-sample'), '/data/curves-hf-sample/');
  assert.equal(resolveBaseUrl('?curves=off'), '');
  for (const bad of ['https://evil.example/', '//evil.example/', 'javascript:alert(1)', '/a b']) {
    assert.equal(resolveBaseUrl(`?curves=${encodeURIComponent(bad)}`), resolveBaseUrl(''));
  }
  assert.equal(joinUrl('/x', 'manifest.json'), '/x/manifest.json');
  assert.equal(pickProfile({ narrow: true }), PROFILES.mobile);
  assert.equal(pickProfile({ saveData: true, narrow: true }), PROFILES.saver);
  assert.equal(pickProfile({}), PROFILES.desktop);
});

test('hosted counts replace the published count only where tiles cover the county', () => {
  const county = (fips: string, state: string, curves: number) => ({ properties: { fips, state, curves } });
  const state = (code: string, curves: number) => ({ properties: { code, curves } });
  const counties = [county('44007', 'RI', 900), county('44009', 'RI', 50), county('05007', 'AR', 70)];
  const states = [state('RI', 950), state('AR', 70)];
  const total = applyHostedCounts(counties, states, parseManifest(manifestJson({ counties: { '44007': 1200 }, states: ['RI'] })));
  assert.deepEqual(counties.map((c) => c.properties.curves), [1200, 0, 70]);
  assert.deepEqual(states.map((s) => s.properties.curves), [1200, 70]);
  assert.equal(total, 1270);
});

test('the page loads the hosted layer as an optional module and keeps the bundled chunks as the fallback', async () => {
  const html = await readSiteFile('index.html');
  assert.doesNotMatch(html, /^\s*import .*curves-hf/m, 'a failed import must not stop the map');
  assert.match(html, /import\("\/curves-hf\/hosted-layer\.mjs"\)/);
  assert.match(html, /fetch\(`\/data\/curves\/\$\{code\}\.json\.gz`\)/);
  assert.match(html, /© OpenStreetMap contributors \(ODbL\)/);
  const config = await readFile(`${publicDir}curves-hf/config.mjs`, 'utf8');
  assert.match(config, /CURVES_BASE_URL = "https:\/\/huggingface\.co\/datasets\/[\w-]+\/rydar-curves\/resolve\/main\/"/);
});

test('no security header or meta tag blocks the hosted dataset host', async () => {
  const netlify = await readFile(fileURLToPath(new URL('../../netlify.toml', import.meta.url)), 'utf8');
  const html = await readSiteFile('index.html');
  assert.doesNotMatch(netlify, /Content-Security-Policy/i);
  assert.doesNotMatch(html, /http-equiv="Content-Security-Policy"/i);
});

test('the checked-in real-data sample decodes with the page code and matches its manifest', async () => {
  const dir = `${publicDir}data/curves-hf-sample/`;
  const manifest = parseManifest(JSON.parse(await readFile(`${dir}manifest.json`, 'utf8')));
  assert.ok(manifest.tiles.length > 0);
  const tile = manifest.tiles.find((t: { n: number; }) => t.n > 0);
  assert.ok(tile);
  const result = await fetchTile(async (url) => response(await readFile(`${dir}${url}`)), tile.path, tile.bytes);
  assert.equal(result.ok, true);
  assert.equal(result.tile.c.length, tile.n);
  const built = buildCollections([result.tile], [tile.n], { mode: 'lines', zoom: 13, scale: manifest.scale });
  assert.equal(built.count, tile.n);
  for (const feature of built.lines.features.slice(0, 50)) {
    assert.ok(feature.geometry.coordinates.length >= 2);
    const [lon, lat] = feature.geometry.coordinates[0];
    assert.ok(lon > tile.west - 1e-4 && lon < tile.east + 1e-4 && lat > tile.south - 1e-4 && lat < tile.north + 1e-4);
    assert.match(feature.properties.county, /^\d{5}$/);
  }
  const perCounty = new Map();
  for (const t of manifest.tiles) {
    const loaded = await fetchTile(async (url) => response(await readFile(`${dir}${url}`)), t.path, t.bytes);
    assert.ok(loaded.ok);
    for (const row of loaded.tile.c) perCounty.set(row[1], (perCounty.get(row[1]) ?? 0) + 1);
  }
  assert.deepEqual(Object.fromEntries([...perCounty].sort()), Object.fromEntries(Object.entries(manifest.counties).sort()));
});
