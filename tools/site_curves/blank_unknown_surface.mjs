// The offline RYDU file records no road surface outside Arkansas (an unrecorded surface is stored as "unpaved" for the
// app's cautious friction), so the website must not label those curves "unpaved". This clears the surface label in
// every state chunk except Arkansas, in place: web/public/data/curves/<ST>.json.gz. Safe to run twice.
// Usage: node tools/site_curves/blank_unknown_surface.mjs
import { readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { gunzipSync, gzipSync } from 'node:zlib';

const dir = fileURLToPath(new URL('../../web/public/data/curves/', import.meta.url));
let changed = 0;
for (const name of readdirSync(dir).filter((file) => file.endsWith('.json.gz') && file !== 'AR.json.gz')) {
  const data = JSON.parse(gunzipSync(readFileSync(dir + name)));
  for (const feature of data.features) feature.properties.surface = '';
  writeFileSync(dir + name, gzipSync(JSON.stringify(data), { level: 9, mtime: 0 }));
  changed += data.features.length;
}
console.log(`${changed} curves cleared of surface labels`);
