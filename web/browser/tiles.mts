export type Bounds = { west: number; east: number; south: number; north: number };
export type Row = [string, string, number, number, number, string, number[]];
export type Tile = { c: Row[] };
type Feature<T> = { type: string; properties: ReturnType<typeof properties>; geometry: { type: string; coordinates: T } };
type Counts = { states: string[]; counties: Record<string, number> };
type ManifestData = Counts & {
  schema: string; version: number; tile_fields: string[]; tile_path: string; tiles: (number | string)[][];
  excluded_states?: string[]; attribution?: string; totals?: { curves: number; tiles: number }; coordinate_scale?: number;
};
export type Manifest = ReturnType<typeof parseManifest>;
export type FetchData = (url: string, init: RequestInit & { cache: RequestCache }) =>
  Promise<Pick<Response, "ok" | "status" | "arrayBuffer" | "json">>;

export const SURFACES = ["", "paved", "unpaved"];

export function joinUrl(base: string, path: string) {
  return `${base.endsWith("/") ? base : `${base}/`}${path.replace(/^\//, "")}`;
}

export function tilePath(template: string, z: number, x: number, y: number) {
  return template.replace("{z}", String(z)).replace("{x}", String(x)).replace("{y}", String(y));
}

export function parseManifest(raw: ManifestData | null) {
  if (!raw || raw.schema !== "rydar-curves-tiles" || raw.version !== 1) throw new Error("unsupported manifest");
  if (!Array.isArray(raw.tiles) || !Array.isArray(raw.tile_fields) || typeof raw.tile_path !== "string" || !raw.counties) {
    throw new Error("incomplete manifest");
  }
  const at = Object.fromEntries(raw.tile_fields.map((name, index) => [name, index]));
  for (const name of ["z", "x", "y", "n", "bytes", "west", "south", "east", "north"]) {
    if (!(name in at)) throw new Error(`manifest lacks ${name}`);
  }
  const tiles = raw.tiles.map((row) => ({
    z: Number(row[at.z]), x: Number(row[at.x]), y: Number(row[at.y]), n: Number(row[at.n]), bytes: Number(row[at.bytes]),
    west: Number(row[at.west]), south: Number(row[at.south]), east: Number(row[at.east]), north: Number(row[at.north]),
    path: tilePath(raw.tile_path, Number(row[at.z]), Number(row[at.x]), Number(row[at.y])),
  }));
  return {
    tiles,
    counties: raw.counties,
    states: raw.states ?? [],
    excludedStates: raw.excluded_states ?? [],
    attribution: typeof raw.attribution === "string" ? raw.attribution : "",
    totals: raw.totals ?? { curves: tiles.reduce((sum, tile) => sum + tile.n, 0), tiles: tiles.length },
    scale: raw.coordinate_scale ?? 100000,
  };
}

export function selectTiles(tiles: Manifest["tiles"], view: Bounds, maxTiles: number) {
  const hits = tiles.filter((tile: Bounds) => tile.west <= view.east && tile.east >= view.west && tile.south <= view.north && tile.north >= view.south);
  const cx = (view.west + view.east) / 2;
  const cy = (view.south + view.north) / 2;
  const distance = (tile: Bounds) => {
    const dx = Math.max(tile.west - cx, 0, cx - tile.east);
    const dy = Math.max(tile.south - cy, 0, cy - tile.north);
    return dx * dx + dy * dy;
  };
  hits.sort((a, b) => distance(a) - distance(b) || a.z - b.z || a.x - b.x || a.y - b.y);
  return { tiles: hits.slice(0, maxTiles), found: hits.length, truncated: hits.length > maxTiles };
}

export function allocateBudget(counts: number[], maxCurves: number) {
  const total = counts.reduce((sum, n) => sum + n, 0);
  if (total <= maxCurves) return counts.slice();
  const share = maxCurves / total;
  return counts.map((n: number) => Math.min(n, Math.max(1, Math.floor(n * share))));
}

export function decodePath(path: number[], scale = 100000) {
  const coords: number[][] = [];
  let x = 0;
  let y = 0;
  for (let i = 0; i < path.length; i += 2) {
    x = i === 0 ? path[0] : x + path[i];
    y = i === 0 ? path[1] : y + path[i + 1];
    coords[i / 2] = [x / scale, y / scale];
  }
  return coords;
}

export function simplify(coords: number[][], tolerance: number) {
  if (tolerance <= 0 || coords.length <= 2) return coords;
  const squared = tolerance * tolerance;
  const out = [coords[0]];
  let last = coords[0];
  for (let i = 1; i < coords.length - 1; i += 1) {
    const dx = coords[i][0] - last[0];
    const dy = coords[i][1] - last[1];
    if (dx * dx + dy * dy >= squared) {
      out.push(coords[i]);
      last = coords[i];
    }
  }
  out.push(coords[coords.length - 1]);
  return out;
}

export function toleranceFor(zoom: number) {
  return zoom >= 14 ? 0 : (360 / (512 * 2 ** zoom)) * 0.75;
}

export function parseTile(text: string): Tile {
  const tile = JSON.parse(text);
  if (!tile || tile.v !== 1 || !Array.isArray(tile.c)) throw new Error("unsupported tile");
  return tile;
}

function properties(row: Row) {
  return { id: row[0], county: row[1], radius_ft: row[2], deflection_deg: row[3], surface: SURFACES[row[4]] ?? "", road: row[5] };
}

export function buildCollections(tiles: Tile[], budgets: number[], { mode, zoom, scale = 100000 }: {mode: string; zoom: number; scale?: number}) {
  const points: Feature<number[]>[] = [];
  const lines: Feature<number[][]>[] = [];
  const tolerance = mode === "lines" ? toleranceFor(zoom) : 0;
  let count = 0;
  tiles.forEach((tile, index) => {
    const take = Math.min(tile.c.length, budgets[index] ?? tile.c.length);
    for (let i = 0; i < take; i += 1) {
      const row = tile.c[i];
      const coords = decodePath(row[6], scale);
      const props = properties(row);
      const mid = coords[Math.floor(coords.length / 2)];
      points.push({ type: "Feature", properties: props, geometry: { type: "Point", coordinates: mid } });
      if (mode === "lines") lines.push({ type: "Feature", properties: props, geometry: { type: "LineString", coordinates: simplify(coords, tolerance) } });
      count += 1;
    }
  });
  return { points: { type: "FeatureCollection", features: points }, lines: { type: "FeatureCollection", features: lines }, count };
}

export function applyHostedCounts(counties: {properties: {state: string; fips: string; curves: number}}[], states: {properties: {code: string; curves: number}}[], manifest: Counts) {
  const covered = new Set(manifest.states);
  const byState = new Map();
  for (const county of counties) {
    const p = county.properties;
    if (!covered.has(p.state)) continue;
    p.curves = manifest.counties[p.fips] ?? 0;
    byState.set(p.state, (byState.get(p.state) ?? 0) + p.curves);
  }
  for (const state of states) {
    const p = state.properties;
    if (covered.has(p.code)) p.curves = byState.get(p.code) ?? 0;
  }
  return states.reduce((sum, state) => sum + state.properties.curves, 0);
}

export async function gunzipText(buffer: ArrayBuffer) {
  const bytes = new Uint8Array(buffer);
  if (bytes[0] === 0x1f && bytes[1] === 0x8b) {
    return new Response(new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"))).text();
  }
  return new TextDecoder().decode(bytes);
}

export async function fetchTile(fetchFn: FetchData, url: string, expectedBytes: number): Promise<{ ok: true; tile: Tile } | { ok: false; status: number }> {
  for (const cache of ["default", "reload"] as const) {
    let response;
    try {
      response = await fetchFn(url, { cache, credentials: "omit", referrerPolicy: "no-referrer" });
    } catch {
      return { ok: false, status: 0 };
    }
    if (!response.ok) return { ok: false, status: response.status };
    try {
      const buffer = await response.arrayBuffer();
      const gz = new Uint8Array(buffer, 0, 2);
      if (cache === "default" && gz[0] === 0x1f && gz[1] === 0x8b && expectedBytes && buffer.byteLength !== expectedBytes) continue;
      return { ok: true, tile: parseTile(await gunzipText(buffer)) };
    } catch {
      if (cache === "reload") return { ok: false, status: -1 };
    }
  }
  return { ok: false, status: -1 };
}
