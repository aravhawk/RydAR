// Writes web/public/data/curves/AR.json.gz: the 50 sharpest curves in each Arkansas county, from the legacy public map
// files (data/arkansas-public-map/curves-arkansas-*.geojson), in the same shape as the other states' chunks.
// Usage: node tools/site_curves/make_arkansas_chunk.ts
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { gzipSync } from 'node:zlib';

const root = fileURLToPath(new URL('../../', import.meta.url));
const K = 50;
const fipsByName = new Map<string, string>(JSON.parse(readFileSync(`${root}data/county-counts.json`, 'utf8')).states.AR.counties.map((c: {name: string; fips: string}) => [c.name, c.fips]));
type Curve = {id: string; radius_ft: number; county: string; deflection_deg: number; surface: string; road: string; line: number[][]};
const byCounty = new Map<string, Curve[]>();
for (const n of [1, 2, 3, 4]) {
  const file = JSON.parse(readFileSync(`${root}data/arkansas-public-map/curves-arkansas-${n}.geojson`, 'utf8'));
  for (const f of file.features) {
    const p = f.properties;
    const fips = fipsByName.get(p.county);
    if (!fips || f.geometry?.type !== 'LineString' || !(p.radius_ft > 0)) continue;
    if (!byCounty.has(fips)) byCounty.set(fips, []);
    byCounty.get(fips)!.push({ id: String(p.id), county: fips, radius_ft: p.radius_ft, deflection_deg: Math.round(p.deflection_deg), surface: p.surface, road: p.road || '', line: f.geometry.coordinates });
  }
}
const features = [];
for (const [, rows] of [...byCounty].sort(([a], [b]) => a.localeCompare(b))) {
  rows.sort((a, b) => a.radius_ft - b.radius_ft || (a.id < b.id ? -1 : 1));
  for (const { line, ...properties } of rows.slice(0, K)) {
    features.push({ type: 'Feature', properties, geometry: { type: 'LineString', coordinates: line.map(([x, y]) => [Math.round(x * 1e5) / 1e5, Math.round(y * 1e5) / 1e5]) } });
  }
}
mkdirSync(`${root}web/public/data/curves`, { recursive: true });
writeFileSync(`${root}web/public/data/curves/AR.json.gz`, gzipSync(JSON.stringify({ type: 'FeatureCollection', features }), { level: 9 }));
console.log(`${features.length} curves in ${byCounty.size} counties`);
