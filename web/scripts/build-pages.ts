import type { Page } from '../content/pages.ts';
import { readFile, writeFile, mkdir, readdir, rm } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { home, pages, site } from '../content/pages.ts';
import { stats, fmt } from '../content/stats.ts';
import { datasetCurves, datasetCoverage } from '../content/totals.ts';
import { appStoreCopy } from '../content/app-store.ts';
import { renderCard, cardAlt, WIDTH, HEIGHT } from './og-card.ts';
import { ICONS, renderIcon } from './icons.ts';
import { shell } from './templates.ts';

const publicDir = fileURLToPath(new URL('../public/', import.meta.url));
const escape = (value: string) => value.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
const plain = (html: string) => html.replace(/<[^>]+>/g, '').replace(/\s+/g, ' ').trim();
const url = (path: string) => `${site.origin}${path}`;
const ref = (id: string) => ({ '@id': url(`/#${id}`) });
const logo = { '@type': 'ImageObject', url: url('/apple-touch-icon.png'), width: 180, height: 180 };
const ogImage = { '@type': 'ImageObject', url: url('/og-image.png'), width: WIDTH, height: HEIGHT };
// Pages with a `card` get their own social image (/og/<last path segment>.png, drawn by og-card.ts);
// the homepage keeps the brand image, og-image.png.
const cardFile = (page: Page) => `og/${page.path.slice(1).replaceAll('/', '-')}.png`;
const socialImage = (page: Page) => (page.card
  ? { url: url(`/${cardFile(page)}`), alt: cardAlt(page.card) }
  : { url: ogImage.url, alt: 'RydAR: Safe Driving, with the RydAR logo beside a bending road.' });
const unitedStates = { '@type': 'Country', name: 'United States' };

function metadata(page: Page) {
  const faq = page.blocks?.find((item) => item.type === 'faq');
  const social = socialImage(page);
  const graph: Record<string, unknown>[] = [
    {
      '@type': 'Organization', ...ref('org'), name: site.name, alternateName: site.alternateNames,
      url: url('/'), logo, image: logo, slogan: site.slogan, sameAs: [site.source, site.appStore],
      description: 'RydAR makes a free U.S. curve map and an iPhone app that speaks a suggested speed before tight curves.',
    },
    {
      '@type': 'WebSite', ...ref('website'), name: site.name, alternateName: site.alternateNames,
      url: url('/'), description: home.description, inLanguage: 'en-US', publisher: ref('org'),
    },
    {
      '@type': faq ? ['WebPage', 'FAQPage'] : 'WebPage', '@id': `${url(page.path)}#webpage`, url: url(page.path),
      name: page.title, description: page.description, inLanguage: 'en-US',
      isPartOf: ref('website'), publisher: ref('org'),
      about: ref(page.path === '/iphone-app' ? 'app' : 'org'),
      primaryImageOfPage: { '@type': 'ImageObject', url: social.url, width: WIDTH, height: HEIGHT },
      ...(page.path === '/' ? { mainEntity: ref('map') } : { breadcrumb: { '@id': `${url(page.path)}#breadcrumb` } }),
      ...(faq ? { mainEntity: faq.items.map(([question, answer]) => ({
        '@type': 'Question', name: question, acceptedAnswer: { '@type': 'Answer', text: plain(answer) },
      })) } : {}),
    },
  ];
  if (page.path !== '/') {
    const trail = [['/', site.name], ...(page.parents || []), [page.path, page.label]];
    graph.push({
      '@type': 'BreadcrumbList', '@id': `${url(page.path)}#breadcrumb`,
      itemListElement: trail.map(([path, name], index) => ({ '@type': 'ListItem', position: index + 1, name, item: url(path) })),
    });
  }
  if (page.path === '/' || page.path === '/iphone-app') {
    graph.push({
      '@type': 'MobileApplication', ...ref('app'), name: site.name, alternateName: 'RydAR: Safe Driving',
      url: url('/iphone-app'), description: 'An iPhone app that speaks a suggested speed before tight curves on roads across the United States, available as a free download on the App Store.',
      applicationCategory: 'TravelApplication', operatingSystem: 'iOS 17.0 or later', isAccessibleForFree: true,
      contentRating: '4+', datePublished: '2026-11-11', sameAs: site.appStore, countriesSupported: 'US',
      featureList: ['Spoken curve warnings', 'Suggested curve speeds', 'Curve data stored on the phone', 'Teen driver mode', 'Optional camera road-surface check'],
      installUrl: site.appStore, downloadUrl: site.appStore, image: ogImage, publisher: ref('org'),
      offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' },
    });
  }
  if (page.path === '/') {
    graph.push({
      '@type': 'WebApplication', ...ref('map'), name: 'RydAR Curve Map',
      url: url('/'), applicationCategory: 'TravelApplication', operatingSystem: 'Any',
      browserRequirements: 'Requires JavaScript', isAccessibleForFree: true,
      description: `Free map of the ${fmt(datasetCurves)} curves in the RydAR dataset, on roads across the United States, with a county count for every county in ${datasetCoverage}.`,
      offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' }, image: ogImage, publisher: ref('org'), isPartOf: ref('website'),
      spatialCoverage: unitedStates,
    });
  }
  if (page.path === '/curve-speed-calculator') {
    graph.push({
      '@type': 'WebApplication', '@id': `${url(page.path)}#calculator`, name: 'RydAR Curve Speed Calculator',
      url: url(page.path), applicationCategory: 'UtilitiesApplication', operatingSystem: 'Any', isAccessibleForFree: true,
      description: 'Suggested safe speed for a road curve from its radius and surface.',
      offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' }, publisher: ref('org'),
    });
  }
  return `<!-- seo:head:start -->
  <title>${escape(page.title)}</title>
  <meta name="description" content="${escape(page.description)}">
  <meta name="robots" content="index, follow, max-image-preview:large, max-snippet:-1, max-video-preview:-1">
  <meta name="application-name" content="RydAR">
  <meta name="apple-mobile-web-app-title" content="RydAR">
  <meta name="theme-color" content="#062e38">
  <meta name="apple-itunes-app" content="app-id=${site.appStoreId}">
  <meta name="geo.region" content="US">
  <link rel="canonical" href="${url(page.path)}">
  <link rel="manifest" href="/manifest.webmanifest">
  <meta property="og:type" content="website">
  <meta property="og:site_name" content="RydAR">
  <meta property="og:locale" content="en_US">
  <meta property="og:title" content="${escape(page.title)}">
  <meta property="og:description" content="${escape(page.description)}">
  <meta property="og:url" content="${url(page.path)}">
  <meta property="og:image" content="${social.url}">
  <meta property="og:image:type" content="image/png">
  <meta property="og:image:width" content="${WIDTH}">
  <meta property="og:image:height" content="${HEIGHT}">
  <meta property="og:image:alt" content="${escape(social.alt)}">
  <meta name="twitter:card" content="summary_large_image">
  <meta name="twitter:title" content="${escape(page.title)}">
  <meta name="twitter:description" content="${escape(page.description)}">
  <meta name="twitter:image" content="${social.url}">
  <meta name="twitter:image:alt" content="${escape(social.alt)}">
  <script type="application/ld+json">${JSON.stringify({ '@context': 'https://schema.org', '@graph': graph }).replaceAll('<', '\\u003c')}</script>
  <!-- seo:head:end -->`;
}

const write = (name: string, html: string) => writeFile(`${publicDir}${name}`, html.replace(/[ \t]+$/gm, ''));
const indexed = pages;

await mkdir(`${publicDir}og`, { recursive: true });
for (const page of indexed) {
  await write(`${page.path.slice(1)}.html`, shell({
    head: metadata(page), current: page.path, crumb: page.label,
    heading: page.heading, intro: page.intro, action: page.action, blocks: page.blocks,
  }));
}
// The homepage is the map (public/index.html, written by hand); the build only refreshes its SEO head.
const homeHtml = await readFile(`${publicDir}index.html`, 'utf8');
await write('index.html', homeHtml
  .replace(/<!-- seo:head:start -->[\s\S]*?<!-- seo:head:end -->/, () => metadata(home))
  .replace(/(<p class="count"[^>]*>)[^<]*/, `$1Showing ${fmt(datasetCurves)} curves in the United States`));

// One social card per page that has one. Cards for pages that no longer exist are removed.
const cards = indexed.filter((page) => page.card);
for (const page of cards) await writeFile(`${publicDir}${cardFile(page)}`, renderCard(page.card));
const current = new Set(cards.map((page) => cardFile(page).slice(3)));
for (const name of await readdir(`${publicDir}og`)) if (!current.has(name)) await rm(`${publicDir}og/${name}`);

// The manifest's PNG icons, drawn from the logo.
const logoSVG = await readFile(`${publicDir}logo.svg`, 'utf8');
await mkdir(`${publicDir}icons`, { recursive: true });
for (const [name, size, maskable] of ICONS) await writeFile(`${publicDir}icons/${name}`, renderIcon(logoSVG, size, maskable));

await write('404.html', shell({
  head: '<title>Page Not Found | RydAR</title>\n  <meta name="robots" content="noindex">',
  current: null, heading: 'Page not found.', intro: 'That address doesn’t lead anywhere.',
  action: ['Open the map', '/'], blocks: [],
}));

const clean = pages.map(({ path }) => path);
// Every address earlier versions of the site used still works. The old per-state and per-county pages open the map
// on that state or county.
type Place = {name: string; state: string; fips: string};
const places: Place[] = JSON.parse(await readFile(`${publicDir}data/us-counties.geojson`, 'utf8')).features.map((feature: {properties: Place}) => feature.properties);
const countySlug = (name: string) => `${name.toLowerCase().replaceAll('.', '').replaceAll(' ', '-')}-county`;
const legacy = [
  ['/states', '/'],
  ['/map', '/'],
  ['/map/arkansas', '/?state=AR'],
  ['/arkansas-curve-map', '/?state=AR'],
  ...Object.entries(stats.states).map(([code, state]) => [`/states/${state.slug}`, `/?state=${code}`]),
  ...places.filter((place: { state: string; }) => place.state === 'AR').flatMap((place) => [
    [`/states/arkansas/${countySlug(place.name)}`, `/?county=${place.fips}`],
    [`/arkansas-curve-map/${countySlug(place.name)}`, `/?county=${place.fips}`],
  ]),
];
const redirects = [
  '/index / 301!',
  '/index.html / 301!',
  ...legacy.flatMap(([old, path]) => [`${old} ${path} 301!`, `${old}.html ${path} 301!`]),
  ...clean.flatMap((path) => [`${path}.html ${path} 301!`, `${path} ${path}.html 200`]),
];
await write('_redirects', redirects.join('\n') + '\n');

// Modification dates come from real history: the last commit that touched a page (and, for the
// map pages, the curve data), or today for files with uncommitted changes. Where git history is
// unavailable (a source upload or a shallow clone), keep the dates already in the committed sitemap.
const git = (...args: string[]) => execFileSync('git', args, { cwd: publicDir, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
let history = true;
try { history = git('rev-parse', '--is-shallow-repository') === 'false'; } catch { history = false; }
const previous = new Map();
try {
  for (const [, loc, date] of (await readFile(`${publicDir}sitemap.xml`, 'utf8')).matchAll(/<loc>(.*?)<\/loc>(?:<lastmod>(.*?)<\/lastmod>)?/g)) if (date) previous.set(loc, date);
} catch {}
const today = new Date().toISOString().slice(0, 10);
const pageFile = (page: Page) => `${page.path === '/' ? 'index' : page.path.slice(1)}.html`;
const lastmod = (page: Page) => {
  if (!history) return previous.get(url(page.path));
  const files = [pageFile(page), ...(page.path === '/' ? ['data'] : [])];
  try {
    if (git('status', '--porcelain', '--', ...files)) return today;
    return git('log', '-1', '--format=%cs', '--', ...files) || previous.get(url(page.path));
  } catch { return previous.get(url(page.path)); }
};
const entry = (page: Page) => { const date = lastmod(page); return `  <url><loc>${url(page.path)}</loc>${date ? `<lastmod>${date}</lastmod>` : ''}</url>`; };
await writeFile(`${publicDir}sitemap.xml`, `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${[home, ...indexed].map(entry).join('\n')}
</urlset>
`);

await writeFile(new URL('../../docs/app-store-copy.md', import.meta.url), appStoreCopy());

// A plain-text summary for AI search and answer engines (llmstxt.org).
await writeFile(`${publicDir}llms.txt`, `# RydAR

> RydAR (rydar.org) is a free map of the ${fmt(datasetCurves)} curves in the RydAR dataset, on roads across the United States, in ${datasetCoverage}, and an iPhone app that speaks a suggested speed before tight curves ("Slow to 25 mph for the curve ahead."). The suggested speed comes from V = √(15 · R · (e + f)) and is separate from posted speed limits. The app works across the United States (50 states and DC) offline, with the curve data built in.

- Map: works in any browser, no account. Opens on the whole United States with a curve count for every county; zoom in for individual curves.
- iPhone app: free on the App Store (${site.appStore}). The curve data is stored on the phone. Driver mode and Teen driver mode.
- Source code: ${site.source}

## Pages

${[home, ...pages].map((page) => `- [${page.title}](${url(page.path)}): ${page.description}`).join('\n')}
`);
console.log(`Built the map page, ${pages.length} information pages, ${cards.length} social cards, sitemap, llms.txt, and routes.`);
