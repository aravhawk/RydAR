import type { Metadata } from "next";
import { home, site, type Page } from "../content/pages";
import { fmt } from "../content/stats";
import { datasetCurves, datasetCoverage } from "../content/totals";
import { cardAlt, cardFile, WIDTH, HEIGHT } from "../content/social";

const plain = (html: string) => html.replace(/<[^>]+>/g, '').replace(/\s+/g, ' ').trim();
const url = (path: string) => `${site.origin}${path}`;
const ref = (id: string) => ({ '@id': url(`/#${id}`) });
const logo = { '@type': 'ImageObject', url: url('/apple-touch-icon.png'), width: 180, height: 180 };
const ogImage = { '@type': 'ImageObject', url: url('/og-image.png'), width: WIDTH, height: HEIGHT };
const socialImage = (page: Page) => (page.card
  ? { url: url(`/${cardFile(page)}`), alt: cardAlt(page.card) }
  : { url: ogImage.url, alt: 'RydAR: Safe Driving, with the RydAR logo beside a bending road.' });
const unitedStates = { '@type': 'Country', name: 'United States' };

export function StructuredData({page}: {page: Page}) {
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
      ...(faq ? { mainEntity: faq.items.map(([question, answer, spanish]) => ({
        '@type': 'Question', name: question, acceptedAnswer: { '@type': 'Answer', text: plain(answer + (spanish ?? "")) },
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
      description: 'Estimated advisory speed for a road curve from its radius and surface.',
      offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' }, publisher: ref('org'),
    });
  }
  const json = JSON.stringify({'@context': 'https://schema.org', '@graph': graph}).replaceAll('<', '\\u003c');
  return <script type="application/ld+json" dangerouslySetInnerHTML={{__html: json}} />;
}

export function metadataFor(page: Page): Metadata {
  const {title, description} = page;
  const canonical = url(page.path);
  const image = socialImage(page);
  return {
    title, description, applicationName: site.name,
    robots: 'index, follow, max-image-preview:large, max-snippet:-1, max-video-preview:-1',
    alternates: {canonical},
    itunes: {appId: site.appStoreId},
    other: {'geo.region': 'US', 'apple-mobile-web-app-title': site.name},
    manifest: '/manifest.webmanifest',
    openGraph: {
      title, description, url: canonical, siteName: site.name, locale: 'en_US', type: 'website',
      images: [{...image, width: WIDTH, height: HEIGHT, type: 'image/png'}],
    },
    twitter: {card: 'summary_large_image', title, description, images: [image]},
  };
}
