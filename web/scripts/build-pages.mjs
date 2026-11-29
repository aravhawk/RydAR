import { readFile, writeFile, mkdir, readdir, rm } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { home, pages, site } from '../content/pages.mjs';
import { countyPages, counties, statewide, FRICTION } from '../content/counties.mjs';
import { renderCard, cardAlt, WIDTH, HEIGHT } from './og-card.mjs';
import { ICONS, renderIcon } from './icons.mjs';
import { shell } from './templates.mjs';
import { buildArt } from './plates.mjs';

const publicDir = fileURLToPath(new URL('../public/', import.meta.url));
const escape = (value) => value.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
const plain = (html) => html.replace(/<[^>]+>/g, '').replace(/\s+/g, ' ').trim();
const url = (path) => `${site.origin}${path}`;
const ref = (id) => ({ '@id': url(`/#${id}`) });
const logo = { '@type': 'ImageObject', url: url('/apple-touch-icon.png'), width: 180, height: 180 };
const ogImage = { '@type': 'ImageObject', url: url('/og-image.png'), width: WIDTH, height: HEIGHT };
// Pages with a `card` get their own social image (/og/<last path segment>.png, drawn by og-card.mjs);
// the homepage keeps the brand image, og-image.png.
const cardFile = (page) => `og/${page.path.split('/').pop()}.png`;
const socialImage = (page) => (page.card
  ? { url: url(`/${cardFile(page)}`), alt: cardAlt(page.card) }
  : { url: ogImage.url, alt: 'RydAR: Safe Driving, with the RydAR logo beside a bending road.' });
const arkansas = { '@type': 'State', name: 'Arkansas', containedInPlace: { '@type': 'Country', name: 'United States' } };
const countyPlace = (name) => ({ '@type': 'AdministrativeArea', name: `${name} County, Arkansas`, containedInPlace: arkansas });

function metadata(page) {
  const faq = page.blocks?.find((item) => item.type === 'faq');
  const social = socialImage(page);
  const graph = [
    {
      '@type': 'Organization', ...ref('org'), name: site.name, alternateName: site.alternateNames,
      url: url('/'), logo, image: logo, slogan: site.slogan, sameAs: [site.source, site.appStore],
      description: 'RydAR makes a free Arkansas curve map and an iPhone app that speaks a suggested speed before tight curves.',
    },
    {
      '@type': 'WebSite', ...ref('website'), name: site.name, alternateName: site.alternateNames,
      url: url('/'), description: home.description, inLanguage: 'en-US', publisher: ref('org'),
    },
    {
      '@type': faq ? ['WebPage', 'FAQPage'] : 'WebPage', '@id': `${url(page.path)}#webpage`, url: url(page.path),
      name: page.title, description: page.description, inLanguage: 'en-US',
      isPartOf: ref('website'), publisher: ref('org'),
      about: page.county ? countyPlace(page.county) : ref(page.path === '/iphone-app' ? 'app' : 'org'),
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
  if (page.path === '/' || page.path === '/arkansas-curve-map') {
    graph.push({
      '@type': 'WebApplication', ...ref('map'), name: 'RydAR Arkansas Curve Map',
      url: url('/'), applicationCategory: 'TravelApplication', operatingSystem: 'Any',
      browserRequirements: 'Requires JavaScript', isAccessibleForFree: true,
      description: `Free map of ${statewide.total.toLocaleString('en-US')} curves on Arkansas roads in all 75 counties, with road surfaces and a suggested speed for each.`,
      offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' },
      image: ogImage, publisher: ref('org'), isPartOf: ref('website'), spatialCoverage: arkansas,
    });
  }
  if (page.path === '/' || page.path === '/iphone-app') {
    graph.push({
      '@type': 'MobileApplication', ...ref('app'), name: site.name, alternateName: 'RydAR: Safe Driving',
      url: url('/iphone-app'), description: 'An iPhone app that speaks a suggested speed before tight curves on Arkansas roads, available as a free download on the App Store.',
      applicationCategory: 'TravelApplication', operatingSystem: 'iOS 17.0 or later', isAccessibleForFree: true,
      contentRating: '4+', datePublished: '2026-11-11', sameAs: site.appStore, countriesSupported: 'US',
      featureList: ['Spoken curve warnings', 'Suggested curve speeds', 'Built-in Arkansas curve database', 'Teen driver mode', 'Optional camera road-surface check'],
      installUrl: site.appStore, downloadUrl: site.appStore, image: ogImage, publisher: ref('org'),
      offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' },
    });
  }
  if (page.dataset) {
    graph.push({
      '@type': 'Dataset', '@id': url('/arkansas-curve-map#dataset'), name: 'Arkansas road curves',
      description: `Every bend tighter than 600 ft in radius on Arkansas roads that the RydAR app can warn about, ${statewide.total.toLocaleString('en-US')} in all, measured from Arkansas GIS Office road centerlines. Each curve has its county, road name, surface, radius in feet, and turn angle in degrees.`,
      url: url('/arkansas-curve-map'), creator: ref('org'), publisher: ref('org'), isAccessibleForFree: true,
      isBasedOn: 'https://gis.arkansas.gov/arcgis/rest/services/FEATURESERVICES/Transportation/MapServer/18',
      spatialCoverage: arkansas, keywords: ['Arkansas', 'road curves', 'horizontal curves', 'curve radius', 'road safety'],
      variableMeasured: ['radius_ft', 'deflection_deg', 'surface'],
      distribution: [1, 2, 3, 4].map((n) => ({ '@type': 'DataDownload', encodingFormat: 'application/geo+json', contentUrl: url(`/data/curves-arkansas-${n}.geojson`) })),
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
  <meta name="geo.region" content="US-AR">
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

const write = (name, html) => writeFile(`${publicDir}${name}`, html.replace(/[ \t]+$/gm, ''));
const generated = countyPages();
const indexed = [...pages, ...generated];

const art = await buildArt(indexed);
await mkdir(`${publicDir}arkansas-curve-map`, { recursive: true });
await mkdir(`${publicDir}og`, { recursive: true });
for (const page of indexed) {
  await write(`${page.path.slice(1)}.html`, shell({
    head: metadata(page), current: page.path, parents: page.parents, crumb: page.label,
    heading: page.heading, intro: page.intro, action: page.action, art: art.get(page.path), blocks: page.blocks,
  }));
}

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

const homePath = `${publicDir}index.html`;
const original = await readFile(homePath, 'utf8');
if (!original.includes('<!-- seo:head:start -->') || !original.includes('<!-- seo:head:end -->')) {
  throw new Error('Homepage is missing its metadata generation markers');
}
await writeFile(homePath, original.replace(/<!-- seo:head:start -->[\s\S]*?<!-- seo:head:end -->/, metadata(home)));

// Modification dates come from real history: the last commit that touched a page (and, for the
// map pages, the curve data), or today for files with uncommitted changes. Where git history is
// unavailable (a source upload or a shallow clone), keep the dates already in the committed sitemap.
const git = (...args) => execFileSync('git', args, { cwd: publicDir, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
let history = true;
try { history = git('rev-parse', '--is-shallow-repository') === 'false'; } catch { history = false; }
const previous = new Map();
try {
  for (const [, loc, date] of (await readFile(`${publicDir}sitemap.xml`, 'utf8')).matchAll(/<loc>(.*?)<\/loc>(?:<lastmod>(.*?)<\/lastmod>)?/g)) if (date) previous.set(loc, date);
} catch {}
const today = new Date().toISOString().slice(0, 10);
const pageFile = (page) => `${page.path === '/' ? 'index' : page.path.slice(1)}.html`;
const lastmod = (page) => {
  if (!history) return previous.get(url(page.path));
  const files = [pageFile(page), ...(page.path === '/' || page.path === '/arkansas-curve-map' ? ['data'] : [])];
  try {
    if (git('status', '--porcelain', '--', ...files)) return today;
    return git('log', '-1', '--format=%cs', '--', ...files) || previous.get(url(page.path));
  } catch { return previous.get(url(page.path)); }
};
const entry = (page) => { const date = lastmod(page); return `  <url><loc>${url(page.path)}</loc>${date ? `<lastmod>${date}</lastmod>` : ''}</url>`; };
await writeFile(`${publicDir}sitemap.xml`, `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${[home, ...indexed].map(entry).join('\n')}
</urlset>
`);

// A plain-text summary for AI search and answer engines (llmstxt.org).
await writeFile(`${publicDir}llms.txt`, `# RydAR

> RydAR (rydar.org) is a free map of ${statewide.total.toLocaleString('en-US')} curves on Arkansas roads in all ${statewide.counties} counties, and an iPhone app that speaks a suggested speed before tight curves ("Slow to 25 mph for the curve ahead."). The suggested speed comes from V = √(15 · R · (e + f)) and is separate from posted speed limits.

- Map: works in any browser, no account. Pick a county, search a road, tap a curve for its radius, turn angle, and suggested speed.
- iPhone app: free on the App Store (${site.appStore}). The curve database is built in. Driver mode and Teen driver mode.
- Source code: ${site.source}

## Pages

${[home, ...pages].map((page) => `- [${page.title}](${url(page.path)}): ${page.description}`).join('\n')}

## Curvy roads by county

${counties.map((county) => `- [${county.name} County](${url(county.path)}): ${county.total.toLocaleString('en-US')} curves`).join('\n')}
`);
console.log(`Built ${pages.length} information pages, ${generated.length} county pages, ${cards.length} social cards, homepage metadata, sitemap, and llms.txt.`);
