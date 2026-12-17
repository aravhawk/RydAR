import assert from 'node:assert/strict';
import { access, readFile } from 'node:fs/promises';
import test from 'node:test';

test('Netlify runs the managed Next adapter alongside the Hono function', async () => {
  const config = await readFile(new URL('../../netlify.toml', import.meta.url), 'utf8');
  assert.match(config, /^\[\[plugins\]\]\s+package = "@netlify\/plugin-nextjs"$/m);
  const base = new URL('../../' + config.match(/^  base = "([^"]+)"/m)?.[1] + '/', import.meta.url);
  const functions = config.match(/^\[functions\]\s+directory = "([^"]+)"/m)?.[1];
  await access(new URL('next.config.ts', base));
  await access(new URL(`${functions}/api.ts`, base));
});
