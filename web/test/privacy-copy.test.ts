import { readPage } from '../scripts/built-site.ts';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';

const read = (p: string|URL) => readFile(new URL(p, import.meta.url), 'utf8');
const text = (html: string) => html.replace(/<[^>]+>/g, ' ').replace(/&[a-z#0-9]+;/g, ' ').replace(/\s+/g, ' ');

test('the privacy page says what deletion does and does not do', async () => {
  const page = text(await readPage('data-and-privacy.html'));
  for (const phrase of ['What Reset all data removes', 'signing key', 'road reports', 'can’t remove', 'deleted one by one', '180 days without use', 'never uploaded', 'Report a wrong or missing curve']) {
    assert.ok(page.includes(phrase), `privacy page is missing "${phrase}"`);
  }
});

test('the privacy page states sharing starts off and teen trips never share', async () => {
  const page = text(await readPage('data-and-privacy.html'));
  assert.match(page, /It starts off/);
  assert.match(page, /Only after you tap Share on the Help map curves step/);
  assert.doesNotMatch(page, /You choose during setup/);
  assert.match(page, /Trips in Teen driver mode are never sent/);
  assert.doesNotMatch(page, /Teen trips follow the same sharing switch/);
  assert.match(page, /It does not request this in Teen driver mode, while paused, or in the background/);
  assert.match(page, /ask Apple to turn your position into a street and town name/);
});

test('the app page is honest about construction and parents', async () => {
  const page = text(await readPage('iphone-app.html'));
  assert.match(page, /construction, closures, detours/);
  assert.match(page, /does not track or report where a teen drives/);
});

test('no copy source still says teen trips share on the same switch or that sharing is pre-set', async () => {
  for (const f of ['../../README.md', '../../SECURITY.md', '../../docs/app-store-copy.md', '../../docs/maintainers/app-store-checklist.md', '../content/pages.ts', '../content/app-store.ts']) {
    const body = await read(f);
    assert.doesNotMatch(body, /Teen trips follow the same sharing switch|follows the same switch as any other trip/i, f);
    assert.doesNotMatch(body, /Teen driver mode never uploads anything/i, f);
  }
});

test('the site says the map loads curve tiles from huggingface.co and what that host sees', async () => {
  const page = text(await readPage('data-and-privacy.html'));
  assert.match(page, /Hugging Face hosts the curve tiles that the map on this site loads from huggingface\.co\. It sees your IP address and the tiles you request\. We set no cookies there and have no accounts\./);
  const map = text(await readPage('index.html'));
  assert.match(map, /Zoomed-in curve tiles load from huggingface\.co, which sees your IP address and the tiles you request\./);
  assert.match(page, /Trips in Teen driver mode are never sent/);
});

test('support email is private and voluntarily sent reports are described separately', async () => {
  const privacy = await readPage('data-and-privacy.html');
  const app = await readPage('iphone-app.html');
  for (const html of [privacy, app]) {
    assert.match(html, /href="mailto:support@rydar\.org"/);
    assert.doesNotMatch(html, /road-reports@rydar\.org/);
  }
  const readable = text(privacy);
  assert.match(readable, /sender email address and the message content/);
  assert.match(readable, /up to 20 recent reports/);
  assert.match(readable, /does not send automatically/);
  assert.match(readable, /precise locations and may be associated with your sender email address/);
  assert.match(readable, /Optional pass counters are not linked to your support messages/);
  assert.match(readable, /does not recall an email you sent/);
  assert.match(readable, /Do not post private messages or road reports to public GitHub Issues/);
});
