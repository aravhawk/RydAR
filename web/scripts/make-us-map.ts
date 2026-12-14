// Writes the nationwide map layers the home page draws: public/data/us-counties.geojson (county shapes with their
// curve counts) and public/data/us-states.geojson (state shapes and state count points). Counts come from
// content/stats.json; shapes are the U.S. Census Bureau 2023 cartographic boundary files cb_2023_us_county_20m and
// cb_2023_us_state_20m (public domain, https://www2.census.gov/geo/tiger/GENZ2023/shp/).
// Run by hand when stats.json changes:
//   node scripts/make-us-map.ts cb_2023_us_county_20m.shp cb_2023_us_state_20m.shp
import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { open } from 'shapefile';
import { stats } from '../content/stats.ts';

const [countyShp, stateShp] = process.argv.slice(2);
if (!countyShp || !stateShp) throw new Error('usage: node scripts/make-us-map.ts <county .shp> <state .shp>');
type Shape = {properties: {GEOID: string; NAME: string}; geometry:
  {type: 'Polygon'; coordinates: number[][][]} | {type: 'MultiPolygon'; coordinates: number[][][][]}};
const readAll = async (path: string) => {
  const rows = [];
  const source = await open(path);
  for (let row = await source.read(); !row.done; row = await source.read()) rows.push(row.value as unknown as Shape);
  return rows;
};
const out = (name: string) => fileURLToPath(new URL(`../public/data/${name}`, import.meta.url));
const countyFile: {states: Record<string, {counties: {name: string; fips: string}[]}>} = JSON.parse(readFileSync(fileURLToPath(new URL('../../data/county-counts.json', import.meta.url)), 'utf8'));

const fipsByName = new Map();
for (const [code, state] of Object.entries(countyFile.states)) {
  for (const county of state.counties) fipsByName.set(`${code}:${county.name}`, county.fips);
}
const counts = new Map();
const stateOfFips = new Map(Object.entries(stats.states).map(([code, state]) => [state.fips, code]));
for (const [code, state] of Object.entries(stats.states)) {
  for (const [name, row] of Object.entries(state.counties)) {
    const fips = /^\d{5}$/.test(name) ? name : fipsByName.get(`${code}:${name}`);
    if (!fips) throw new Error(`no FIPS for ${name}, ${code}`);
    counts.set(fips, row.curves);
  }
}

const round = (n: number) => Math.round(n * 1000) / 1000;
type Coordinates = number[] | Coordinates[];
function roundCoords(coords: Coordinates): Coordinates {
  return coords.map(value => typeof value === "number" ? round(value) : roundCoords(value)) as Coordinates;
}
function ringCentroid(ring: number[][]) {
  let area = 0;
  let cx = 0;
  let cy = 0;
  for (let i = 0, n = ring.length - 1; i < n; i += 1) {
    const [x0, y0] = ring[i];
    const [x1, y1] = ring[i + 1];
    const cross = x0 * y1 - x1 * y0;
    area += cross;
    cx += (x0 + x1) * cross;
    cy += (y0 + y1) * cross;
  }
  area /= 2;
  return { area: Math.abs(area), point: area ? [cx / (6 * area), cy / (6 * area)] : ring[0] };
}
function anchor(geometry: Shape["geometry"]) {
  const polygons = geometry.type === 'Polygon' ? [geometry.coordinates] : geometry.coordinates;
  const best = polygons.map((polygon) => ringCentroid(polygon[0])).sort((a: { area: number; }, b: { area: number; }) => b.area - a.area)[0];
  return [round(best.point[0]), round(best.point[1])];
}

const countyShapes = await readAll(countyShp);
const features = [];
let total = 0;
for (const shape of countyShapes) {
  const fips = shape.properties.GEOID;
  const state = stateOfFips.get(fips.slice(0, 2));
  if (!state) continue;
  const curves = counts.get(fips) ?? 0;
  total += curves;
  features.push({
    type: 'Feature',
    properties: { fips, name: shape.properties.NAME, state, curves, at: anchor(shape.geometry) },
    geometry: { type: shape.geometry.type, coordinates: roundCoords(shape.geometry.coordinates) },
  });
}
if (total !== stats.total.curves) throw new Error(`county counts add to ${total}; stats.json says ${stats.total.curves}`);
writeFileSync(out('us-counties.geojson'), JSON.stringify({ type: 'FeatureCollection', features }));

const stateShapes = await readAll(stateShp);
const stateFeatures = [];
for (const shape of stateShapes) {
  const code = stateOfFips.get(shape.properties.GEOID);
  if (!code) continue;
  const state = stats.states[code as keyof typeof stats.states];
  stateFeatures.push({
    type: 'Feature',
    properties: { code, name: state.name, curves: state.curves, at: anchor(shape.geometry) },
    geometry: { type: shape.geometry.type, coordinates: roundCoords(shape.geometry.coordinates) },
  });
}
writeFileSync(out('us-states.geojson'), JSON.stringify({ type: 'FeatureCollection', features: stateFeatures }));
console.log(`${features.length} counties, ${stateFeatures.length} states, ${total} curves`);
