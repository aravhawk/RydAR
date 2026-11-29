// Draws real curves from the published curve files as SVG, at build time. No numbers are invented here:
// the geometry is the curve's own coordinates, the radius, turn angle and surface are its own properties,
// and the suggested speed comes from the same formula the app and the calculator use (content/counties.mjs).
//
// What a plate shows, all to one scale: the road centerline polyline as a road of nominal width (edge lines and a
// dashed yellow centerline for paved roads; plain gravel for unpaved), the radius drawn from the curve's tightest
// point to its center of curvature at the length the data reports, a scale bar in feet, and north.
import { readdir, readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';

const dataDir = fileURLToPath(new URL('../public/data/', import.meta.url));
const FT_PER_DEG_LAT = 364567.2;
const ROAD_FT = 24;
const round = (n, digits = 1) => Number(n.toFixed(digits));
const escape = (value) => String(value).replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

// Longitude and latitude to feet east and north of the first point.
function toFeet(coords) {
  const [lon0, lat0] = coords[0];
  const k = FT_PER_DEG_LAT * Math.cos((lat0 * Math.PI) / 180);
  return coords.map(([lon, lat]) => [(lon - lon0) * k, (lat - lat0) * FT_PER_DEG_LAT]);
}

function circle3([ax, ay], [bx, by], [cx, cy]) {
  const d = 2 * (ax * (by - cy) + bx * (cy - ay) + cx * (ay - by));
  if (Math.abs(d) < 1e-9) return null;
  const ux = ((ax * ax + ay * ay) * (by - cy) + (bx * bx + by * by) * (cy - ay) + (cx * cx + cy * cy) * (ay - by)) / d;
  const uy = ((ax * ax + ay * ay) * (cx - bx) + (bx * bx + by * by) * (ax - cx) + (cx * cx + cy * cy) * (bx - ax)) / d;
  return { center: [ux, uy], radius: Math.hypot(ax - ux, ay - uy) };
}

// The curve's geometry in feet, its length, and where it is tightest: the smallest circle through three points spaced
// about 0.9 of the reported radius apart (60 ft when no radius is given), the way a smoothed radius is measured.
export function analyze(coords, radiusFt) {
  const pts = toFeet(coords);
  let length = 0;
  for (let i = 1; i < pts.length; i += 1) length += Math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]);
  const step = length / (pts.length - 1);
  const k = Math.min(6, Math.max(1, Math.round((radiusFt ? 0.9 * radiusFt : 60) / step)));
  let tight = null;
  for (let i = k; i < pts.length - k; i += 1) {
    const fit = circle3(pts[i - k], pts[i], pts[i + k]);
    if (fit && (!tight || fit.radius < tight.radius)) tight = { ...fit, at: pts[i] };
  }
  return { pts, length, tight };
}

// A curve is drawn with its radius only when the shape agrees with the reported radius.
export const agrees = (shape, radiusFt) => Boolean(shape.tight) && Math.abs(shape.tight.radius - radiusFt) / radiusFt <= 0.25;

const niceStep = (target) => [5, 10, 25, 50, 100, 200, 250, 500, 1000].find((n) => n >= target) || 1000;

function frame(curve, { width, height }) {
  const shape = analyze(curve.coords, curve.radius_ft);
  const withRadius = agrees(shape, curve.radius_ft);
  let dir = null;
  let hub = null;
  if (withRadius) {
    const [cx, cy] = shape.tight.center;
    const [px, py] = shape.tight.at;
    const len = Math.hypot(cx - px, cy - py);
    dir = [(cx - px) / len, (cy - py) / len];
    hub = [px + dir[0] * curve.radius_ft, py + dir[1] * curve.radius_ft];
  }
  const extent = [...shape.pts, ...(hub ? [hub] : [])];
  const xs = extent.map((p) => p[0]);
  const ys = extent.map((p) => p[1]);
  const [minX, maxX, minY, maxY] = [Math.min(...xs), Math.max(...xs), Math.min(...ys), Math.max(...ys)];
  const pad = 56;
  const fit = Math.min((width - 2 * pad) / Math.max(maxX - minX, 140), (height - 2 * pad) / Math.max(maxY - minY, 140));
  return { shape, withRadius, hub, minX, maxX, minY, maxY, fit };
}

// The largest scale (px per ft) at which this curve fits a plate of this size; plates drawn together take the smallest.
export const fitScale = (curve, { width = 640, height = 420 } = {}) => frame(curve, { width, height }).fit;

// One plate as an inline SVG. scale (px per ft) is fitted to the curve unless given, so several plates can share one.
export function plate(curve, { width = 640, height = 420, scale, id, grid = true } = {}) {
  const { shape, withRadius, hub, minX, maxX, minY, maxY, fit } = frame(curve, { width, height });
  const s = scale ?? fit;
  const midX = (minX + maxX) / 2;
  const midY = (minY + maxY) / 2;
  const X = (x) => round(width / 2 + (x - midX) * s);
  const Y = (y) => round(height / 2 - (y - midY) * s);
  const path = (list) => list.map(([x, y], i) => `${i ? 'L' : 'M'}${X(x)} ${Y(y)}`).join('');
  const d = path(shape.pts);
  const paved = curve.surface === 'paved';
  const w = Math.max(ROAD_FT * s, 5);
  const gridStep = niceStep(70 / s);
  const lines = [];
  if (grid) {
    const gx0 = Math.floor((midX - width / 2 / s) / gridStep) * gridStep;
    const gy0 = Math.floor((midY - height / 2 / s) / gridStep) * gridStep;
    for (let g = gx0; g <= midX + width / 2 / s; g += gridStep) lines.push(`M${X(g)} 0V${height}`);
    for (let g = gy0; g <= midY + height / 2 / s; g += gridStep) lines.push(`M0 ${Y(g)}H${width}`);
  }
  const bar = niceStep(110 / s);
  const barPx = round(bar * s);
    const [hx, hy] = hub ? [X(hub[0]), Y(hub[1])] : [0, 0];
  const [tx, ty] = withRadius ? [X(shape.tight.at[0]), Y(shape.tight.at[1])] : [0, 0];
  const title = `${curve.road || 'Road'}, ${curve.county} County: a ${curve.surface} curve with a ${curve.radius_ft} ft radius and a ${curve.deflection_deg} degree turn, drawn to scale`;
  const uid = id || `plate-${curve.id}`;
  const labelAt = withRadius ? [(tx + hx) / 2, (ty + hy) / 2] : null;
  return `<svg class="plate-svg" viewBox="0 0 ${width} ${height}" role="img" aria-labelledby="${uid}-t" focusable="false">
  <title id="${uid}-t">${escape(title)}</title>
  ${grid ? `<path class="p-grid" d="${lines.join('')}"/>` : ''}
  <path class="p-edge${paved ? '' : ' gravel'}" d="${d}" stroke-width="${round(w + (paved ? 3 : 0))}"/>
  <path class="p-road${paved ? '' : ' gravel'}" d="${d}" stroke-width="${round(w - (paved ? 1 : 0))}"/>
  ${paved ? `<path class="p-center" d="${d}" stroke-width="${round(Math.max(1.5, 0.5 * s * 2))}" stroke-dasharray="${round(Math.max(8, 12 * s))} ${round(Math.max(8, 12 * s))}"/>` : ''}
  ${withRadius ? `<path class="p-radius" d="M${tx} ${ty}L${hx} ${hy}"/>
  <circle class="p-dot" cx="${tx}" cy="${ty}" r="3.5"/>
  <path class="p-hub" d="M${hx - 6} ${hy}h12M${hx} ${hy - 6}v12"/>
  <text class="p-label" x="${round(labelAt[0] + 8)}" y="${round(labelAt[1] - 8)}">R ${curve.radius_ft} ft</text>` : ''}
  <g class="p-scale" transform="translate(16 ${height - 16})"><path d="M0 0v-8M0 0H${barPx}m0 0v-8"/><text x="0" y="-14">${bar} ft</text></g>
  <g class="p-north" transform="translate(${width - 28} 36)"><path d="M0 14V-10M-5 -3 0 -12 5 -3"/><text x="0" y="30" text-anchor="middle">N</text></g>
</svg>`;
}

// Read the published curve files one at a time and hand each feature to visit; resolves when all are read.
export async function scan(visit) {
  const names = (await readdir(dataDir)).filter((name) => /^curves-.*\.geojson$/.test(name)).sort();
  for (const name of names) {
    for (const feature of JSON.parse(await readFile(`${dataDir}${name}`, 'utf8')).features) visit({ ...feature.properties, coords: feature.geometry.coordinates });
  }
  return names.length;
}

const unnamed = /^(unnamed|private|pvt|access|drive|driveway)\b|\b(private|pvt|unnamed)\b/i;
const deadEnd = /\s(ct|cir|circle|court|pl|place|cv|cove|loop|ter|terrace)\b\.?$/i;

// Everything the pages draw, found in one pass over the data: the curves named by id, and one specimen per target radius.
export async function pickCurves({ ids = [], specimens = [], examples = {} }) {
  const want = new Set(ids);
  const found = new Map();
  const best = new Map();
  const consider = (key, curve, target, score) => {
    const current = best.get(key);
    if (!current || score < current.score || (score === current.score && curve.id < current.curve.id)) best.set(key, { curve, score });
  };
  const files = await scan((curve) => {
    if (want.has(curve.id)) found.set(curve.id, curve);
    if (!curve.road || unnamed.test(curve.road) || deadEnd.test(curve.road) || curve.coords.length < 8) return;
    for (const target of specimens) {
      const miss = Math.abs(curve.radius_ft - target) / target;
      if (curve.surface === 'paved' && miss <= 0.03 && curve.deflection_deg >= 70 && curve.deflection_deg <= 110 && agrees(analyze(curve.coords, curve.radius_ft), curve.radius_ft)) consider(`s${target}`, curve, target, miss);
    }
    for (const [name, target] of Object.entries(examples)) {
      const miss = Math.abs(curve.radius_ft - target) / target;
      if (curve.surface === 'paved' && miss <= 0.03 && curve.deflection_deg >= 45 && curve.deflection_deg <= 90 && agrees(analyze(curve.coords, curve.radius_ft), curve.radius_ft)) consider(name, curve, target, miss);
    }
  });
  if (!files) return { found, specimens: [], examples: {} };
  return {
    found,
    specimens: specimens.map((target) => best.get(`s${target}`)?.curve).filter(Boolean),
    examples: Object.fromEntries(Object.keys(examples).map((name) => [name, best.get(name)?.curve])),
  };
}
