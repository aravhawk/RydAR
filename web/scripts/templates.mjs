// Page markup for the generated pages: the shell (header, footer, landmarks) and one renderer per content block.
// build-pages.mjs owns metadata and files; content/*.mjs owns the words and numbers. This file owns what they look like.
import { readFile } from 'node:fs/promises';
import { pages, site } from '../content/pages.mjs';
import { FRICTION } from '../content/counties.mjs';
import { states, countedStates, fmt } from '../content/stats.mjs';

const usMap = JSON.parse(await readFile(new URL('../content/us-map.json', import.meta.url), 'utf8'));
const escape = (value) => value.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

const icons = {
  pin: '<path d="M12 21s7-6.2 7-11a7 7 0 1 0-14 0c0 4.8 7 11 7 11z"/><circle cx="12" cy="10" r="2.5"/>',
  gauge: '<path d="M4 17a8 8 0 1 1 16 0"/><path d="m12 17 4-5"/>',
  speaker: '<path d="M4 9.5v5h3.5L12 18.5v-13L7.5 9.5H4z"/><path d="M15.5 9a4 4 0 0 1 0 6M18 6.5a7.5 7.5 0 0 1 0 11"/>',
  database: '<ellipse cx="12" cy="6" rx="7" ry="3"/><path d="M5 6v12c0 1.7 3.1 3 7 3s7-1.3 7-3V6M5 12c0 1.7 3.1 3 7 3s7-1.3 7-3"/>',
  wheel: '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="2"/><path d="M3 12h7M14 12h7M12 14v7"/>',
  person: '<circle cx="12" cy="8" r="4"/><path d="M4.5 21c1-4 4-6 7.5-6s6.5 2 7.5 6"/>',
  camera: '<path d="M4 8h3l1.5-2h7L17 8h3v11H4z"/><circle cx="12" cy="13" r="3.5"/>',
  share: '<path d="M12 15V4M8 8l4-4 4 4"/><path d="M5 14v6h14v-6"/>',
};
const icon = (name) => `<span class="icon"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${icons[name]}</svg></span>`;
const arrow = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7 17 17 7M8 7h9v9"/></svg>';
const chevron = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m6 9 6 6 6-6"/></svg>';

// The calculator works out the default radius at build time, so the page reads right before (or without) the script.
const calcScript = `<script>
(() => {
  const form = document.getElementById('calc');
  const speed = document.getElementById('calc-speed');
  const sub = document.getElementById('calc-sub');
  const friction = ${JSON.stringify(FRICTION)};
  const mph = (r, e, f) => Math.sqrt(Math.max(0, 15 * r * (e + f)));
  const update = () => {
    const value = Number(form.radius.value);
    const feet = form.unit.value === 'm' ? value * 3.28084 : value;
    if (!Number.isFinite(feet) || feet <= 0) {
      speed.textContent = '–';
      sub.textContent = 'Enter a radius above zero.';
      return;
    }
    const f = friction[form.surface.value];
    const low = mph(feet, -0.02, f);
    const high = mph(feet, 0.02, f);
    speed.textContent = Math.floor(low) + '–' + Math.floor(high);
    sub.textContent = 'About ' + Math.floor(low * 1.609344) + '–' + Math.floor(high * 1.609344) + ' km/h. RydAR would say “Slow to ' + Math.floor(low) + ' mph for the curve ahead.”';
  };
  form.addEventListener('input', update);
  form.addEventListener('change', update);
  form.addEventListener('submit', (event) => { event.preventDefault(); update(); });
  update();
})();
</script>`;

function calculator({ radius }) {
  const low = Math.sqrt(15 * radius * (FRICTION.paved - 0.02));
  const high = Math.sqrt(15 * radius * (FRICTION.paved + 0.02));
  return `<section class="card calc" aria-label="Curve speed calculator">
      <form id="calc" class="calc-form">
        <div class="calc-field">
          <label for="radius">Curve radius</label>
          <div class="calc-input">
            <input id="radius" name="radius" type="number" inputmode="decimal" min="1" max="100000" step="any" value="${radius}">
            <select id="unit" name="unit" aria-label="Radius unit"><option value="ft" selected>ft</option><option value="m">m</option></select>
          </div>
        </div>
        <fieldset class="calc-field">
          <legend>Road surface</legend>
          <div class="segmented">
            <label><input type="radio" name="surface" value="paved" checked><span>Paved</span></label>
            <label><input type="radio" name="surface" value="unpaved"><span>Unpaved</span></label>
          </div>
        </fieldset>
      </form>
      <output class="calc-result" for="radius unit" aria-live="polite"><span id="calc-speed">${Math.floor(low)}–${Math.floor(high)}</span><span class="calc-unit">mph</span></output>
      <p class="calc-sub" id="calc-sub">About ${Math.floor(low * 1.609344)}–${Math.floor(high * 1.609344)} km/h. RydAR would say “Slow to ${Math.floor(low)} mph for the curve ahead.”</p>
    </section>
    ${calcScript}`;
}

const block = (item) => {
  if (item.type === 'steps') {
    return `<ol class="card steps">${item.items.map(([title, text]) => `<li><div><h2>${title}</h2><p>${text}</p></div></li>`).join('')}</ol>`;
  }
  if (item.type === 'tiles') {
    return `<div class="tiles" data-count="${item.items.length}">${item.items.map(([name, title, text]) => `<section class="card tile">${icon(name)}<h2>${title}</h2><p>${text}</p></section>`).join('')}</div>`;
  }
  if (item.type === 'stats') {
    return `<dl class="stats">${item.items.map(([value, label]) => `<div class="card stat"><dt>${label}</dt><dd>${value}</dd></div>`).join('')}</dl>`;
  }
  if (item.type === 'table') {
    const cell = (index) => (item.numeric?.includes(index) ? ' class="num"' : '');
    return `<section class="card data">
      <h2>${item.title}</h2>${item.text ? `<p>${item.text}</p>` : ''}
      <div class="scroll" role="region" aria-label="${escape(item.title)}" tabindex="0"><table>
        <thead><tr>${item.head.map((head, i) => `<th scope="col"${cell(i)}>${head}</th>`).join('')}</tr></thead>
        <tbody>${item.rows.map((row) => `<tr>${row.map((value, i) => (i === 0 ? `<th scope="row"${cell(i)}>${value}</th>` : `<td${cell(i)}>${value}</td>`)).join('')}</tr>`).join('')}</tbody>
      </table></div>
    </section>`;
  }
  if (item.type === 'links') {
    return `<section class="card links"${item.id ? ` id="${item.id}"` : ''}>
      <h2>${item.title}</h2>
      <ul class="link-grid${item.columns ? ' wide' : ''}">${item.items.map(([href, label, meta]) => `<li><a href="${href}"><span>${label}</span><small>${meta}</small></a></li>`).join('')}</ul>
    </section>`;
  }
  if (item.type === 'faq') {
    return `<section class="card faq">
      <h2>${item.title || 'Questions'}</h2>
      ${item.items.map(([question, answer]) => `<details><summary>${question}${chevron}</summary><p>${answer}</p></details>`).join('')}
    </section>`;
  }
  if (item.type === 'usmap') {
    const counts = countedStates.map((state) => state.curves).sort((a, b) => a - b);
    const level = (value) => (value === null ? 0 : 1 + Math.min(4, Math.floor((5 * counts.filter((count) => count < value).length) / counts.length)));
    const paint = ['#e5e5ea', '#d5eef3', '#9fd8e3', '#5fbfd1', '#30b0c7', '#1b7f94'];
    const shapes = states.map((state) => {
      const tip = state.curves === null ? `${state.name}: not built yet` : `${state.name}: ${fmt(state.curves)} curves`;
      return `<a href="${state.path}" class="us-state" data-state="${state.code}" data-level="${level(state.curves)}"><title>${tip}</title><path d="${usMap.states[state.code]}" fill="${paint[level(state.curves)]}" stroke="#ffffff" stroke-width="1" stroke-linejoin="round"/></a>`;
    });
    const legend = paint.slice(1).map((color) => `<i style="background:${color}"></i>`).join('');
    return `<figure class="us-map"><svg viewBox="${usMap.viewBox}" role="group" aria-label="Map of the United States with each state linked to its curve count">${shapes.join('')}</svg><figcaption>Darker states have more mapped curves. Each state is counted from one road source, so <a href="/states">read how the counts were made</a> before comparing them. <span class="us-legend" aria-hidden="true">Fewer ${legend} More</span></figcaption></figure>`;
  }
  if (item.type === 'calculator') return calculator(item);
  if (item.type === 'formula') {
    return `<section class="card formula"><p class="equation" aria-label="V equals the square root of 15 times R times e plus f">${item.formula}</p><ul>${item.terms.map((term) => `<li>${term}</li>`).join('')}</ul><p>${item.text}</p></section>`;
  }
  if (item.type === 'policy') {
    const part = (entry) => typeof entry === 'string'
      ? `<p>${entry}</p>`
      : `<ul>${entry.list.map((line) => `<li>${line}</li>`).join('')}</ul>`;
    return `<article class="card policy">${item.sections.map(([title, entries]) => `<section><h2>${title}</h2>${entries.map(part).join('')}</section>`).join('')}<p class="updated">Last updated ${item.updated}.</p></article>`;
  }
  return `<p class="note">${item.text}</p>`;
};

const nav = (current) => [['/', 'Home'], ['/states', 'States'], ...pages.map((page) => [page.path, page.nav || page.label])]
  .map(([path, label]) => `<a href="${path}"${path === current ? ' aria-current="page"' : ''}>${label}</a>`)
  .join('');

const footerLinks = (current) => [['/', 'Home'], ['/states', 'States'], ...pages.map((page) => [page.path, page.label])]
  .filter(([path]) => path !== current)
  .map(([path, label]) => `<a href="${path}">${label}</a>`)
  .concat(`<a href="${site.appStore}" rel="noopener">RydAR on the App Store</a>`, `<a href="${site.source}">GitHub</a>`)
  .join('');

export const shell = ({ head, current, parents = [], crumb, heading, intro, action, blocks }) => `<!DOCTYPE html>
<!-- Generated by scripts/build-pages.mjs from content/pages.mjs and content/counties.mjs. -->
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  ${head}
  <link rel="icon" href="/favicon.ico" sizes="32x32">
  <link rel="icon" href="/logo.svg" type="image/svg+xml">
  <link rel="apple-touch-icon" href="/apple-touch-icon.png">
  <link rel="stylesheet" href="/information.css">
</head>
<body>
  <a class="skip" href="#main">Skip to content</a>
  <header class="top">
    <a class="wordmark" href="/" aria-label="RydAR home"><img src="/logo.svg" width="40" height="40" alt="">RydAR</a>
    <nav aria-label="Main">${nav(current)}</nav>
  </header>
  <main id="main">
    <header class="hero">
      ${crumb ? `<nav class="crumb" aria-label="Breadcrumb"><a href="/">RydAR</a>${parents.map(([path, label]) => `<span aria-hidden="true">/</span><a href="${path}">${label}</a>`).join('')}<span aria-hidden="true">/</span><span aria-current="page">${crumb}</span></nav>` : ''}
      <h1>${heading}</h1>
      <p class="lede">${intro}</p>
      ${action ? `<a class="action" href="${action[1]}">${action[0]}${arrow}</a>` : ''}
    </header>
    ${blocks.map(block).join('\n    ')}
  </main>
  <footer>
    <nav aria-label="Footer">${footerLinks(current)}</nav>
    <p class="brandline"><strong>RydAR</strong> ${site.tagline}</p>
    <p class="brandline">A guide, not a posted limit.</p>
  </footer>
</body>
</html>
`;
