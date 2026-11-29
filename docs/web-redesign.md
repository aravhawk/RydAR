# rydar.org web redesign

Status: Phase 1 (audit) is written; Phase 2 (redesign) is in this branch and described at the end of this file.
Baseline commit audited: `3b51e0f` (`conrad/ws4-counts`). Screenshots: `docs/web-redesign/before/`.

## 1. What "AI slop" web design means in 2025-26

"AI slop" is the label designers and developers use for pages that are generic by default: layouts, colors and copy that nobody chose, because they are the statistical average of the training data. The sources below agree closely on the list. None of them claims any single pattern proves a page was machine-made; the point is that stacked defaults make a site interchangeable with every other site.

Sources read for this audit:

- Adam Wathan's August 2025 apology for `bg-indigo-500` in Tailwind UI, and the write-up of why models default to purple: <https://prg.sh/ramblings/Why-Your-AI-Keeps-Building-the-Same-Purple-Gradient-Website>
- Anthropic's `frontend-design` skill, which lists the typographic and structural defaults to avoid (single accented word in a headline, all-caps labels, unnecessary labels above content, numbered markers on content that is not a sequence, "big number with a small label" stat blocks as the default hero): <https://github.com/anthropics/skills/blob/main/skills/frontend-design/SKILL.md>
- Bad HTML, "AI-Slop Website Design: 30 signs": <https://badhtml.com/ai-slop-website-design/>
- Slop Patterns field guide (colour and type, layout, copy categories): <https://sloppatterns.com/>
- Monstric, "What Is AI Slop in Web Design? 8 Tells": <https://monstric.com/blog/what-is-ai-slop-in-web-design>
- Rottoways 15-point checklist: <https://rottoways.com/blog/does-my-website-look-ai-generated>
- Sister Company, "The cardapocalypse": <https://www.sistercompany.ai/blog/signs-your-website-was-designed-by-ai>
- Unslop Kit, AI tells: <https://unslopkit.com/tells>
- Layr, AI slop vs good design (abstract business vocabulary): <https://layr.design/slop>

The patterns, grouped:

| Group | Pattern |
|---|---|
| Colour | Purple or indigo to blue gradients; gradient-filled headline text; glowing blobs and radial halos; neon on dark; permanent dark mode with mid-grey text |
| Surface | Glassmorphism (`backdrop-filter` over a plain background); the same large corner radius and soft shadow on every box |
| Type | Inter, Roboto or the system sans for everything; all-caps eyebrow labels above content; one word of a headline in a different colour |
| Layout | Centred hero, then centred everything; a row of exactly three equal cards, each with an icon, a bold title and two grey lines; every block wrapped in a card ("cardapocalypse"); a stat strip of big number plus small label; identical five-block page for any product |
| Imagery | Emoji or a tinted circle with a stroke icon standing in for pictures; stock illustration; no image of the real subject |
| Copy | "Unlock", "seamless", "empower", "elevate", "supercharge"; sentences true of any product; fake testimonials and "trusted by" logo rows |
| Motion | Fade-in-up on every section; pulsing status dots |

## 2. Audit of rydar.org at `3b51e0f`

Method: read `web/public/information.css`, `web/public/index.html` (the map page), `web/content/pages.mjs`, `web/content/counties.mjs` and the markup templates in `web/scripts/build-pages.mjs`, then looked at screenshots of the home map, how it works, a county page (Benton), the county index, the calculator and the iPhone page at 1280 px and 390 px wide (`docs/web-redesign/before/`). Line numbers below are for that commit.

### 2.1 Patterns the site does not have

The site is not a classic purple-gradient template, and the redesign should not pretend it was. A search of the CSS, templates and copy found none of: gradients or gradient text (`grep -i gradient` finds nothing), glowing blobs, emoji, fake testimonials, "trusted by" rows, ratings, or buzzword copy (`unlock`, `seamless`, `empower`, `elevate`, `supercharge` return no matches in `content/*.mjs`, `index.html` or the templates). There is a dark theme driven by `prefers-color-scheme`, not a permanent one (`information.css:16`), and motion is limited to two 0.15 s transitions behind `prefers-reduced-motion: no-preference` (`information.css:184-187`). Measured quality is already high: Lighthouse 100 for performance, accessibility, best practices and SEO on every information page, and axe reports no violations (section 4). The redesign has to keep all of that.

### 2.2 Patterns the site does have

| # | Pattern (source group) | Evidence | Fix |
|---|---|---|---|
| 1 | **Every block is a rounded white card** ("cardapocalypse", one radius everywhere). The shell sets `border-radius: 28px` on `.card` and 24px on `.stat`; the map sidebar uses 28px and 22px; links, inputs and chips use 14 to 16px. | `information.css:66,109`; `build-pages.mjs:174,199,202,205,209,218,224,231,237` (every block renderer emits `class="card ..."`); `index.html:126,150`; screenshots `how-it-works-desktop.png`, `county-benton-desktop.png` | Remove the card from prose and tables. Structure comes from ruled sections, a column grid and hairlines, like a road plan sheet. One near-square radius (2 px) for controls. Keep a filled surface only where it means something: the suggested-speed readout and the curve plate. |
| 2 | **Icon in a tinted circle, bold title, two grey lines**: the three-feature-card tile. Eight stroke icons (`pin`, `gauge`, `speaker`, `database`, `wheel`, `person`, `camera`, `share`) in a `--tint` circle; `data-count="3"` makes a literal three-equal-column grid on the privacy page. | `build-pages.mjs:128-138,202`; `information.css:78-87`; `pages.mjs:48,72,145`; `data-and-privacy-desktop.png` | Drop the icons. Each tile becomes a labelled row in a definition list (term left, plain sentence right), unequal widths, no circle. Where a picture helps, draw the real thing: a curve from the data. |
| 3 | **Stat strip of big number plus small label in four equal cards** (the Anthropic skill names this the default hero treatment). | `information.css:106-113`; `build-pages.mjs:205`; `county-benton-desktop.png` | Replace with a readout line set like a survey data block: monospaced figures in a ruled row beside the curve drawing of that county's sharpest bend. The `<dt>/<dd>` markup stays because `check-seo.mjs` reads it. |
| 4 | **System font stack only**: `system-ui, -apple-system, "Segoe UI", Roboto, ...` for headings, body and figures. This is the "default font" tell, and it also makes the site look different on every platform. | `information.css:13`; `index.html:82` | Self-host Barlow and Barlow Condensed (SIL OFL), a typeface designed from the lettering on California highway signs, plus IBM Plex Mono for data figures. About 60 KB of WOFF2, preloaded, `font-display: swap`, with metric-matched fallbacks to prevent layout shift. |
| 5 | **All-caps eyebrow labels above content**: "WHERE", "SHOW", "FIND A ROAD" over sections that already have a field label beneath them; uppercase table headers. | `index.html:139-141,335,343,354`; `information.css:123` | Delete the eyebrows. The field label is the heading. Table headers go to sentence case with a bottom rule. |
| 6 | **Glassmorphism on the map sidebar**: translucent `--glass` panel with `backdrop-filter: blur(18px)` and a large soft shadow, over a map that does show through, but only at the page edge. | `index.html:79,125-127` (now `map.css:59`) | Opaque panel, hard 1 px border, no blur. The map does not need to show through a control panel. |
| 7 | **Centred composition for the one "feature" block**: the formula card is `text-align: center`, chips centred beneath. Everything else is left-aligned, which is fine. | `information.css:89-93` | Left-align the equation and set it as a worked example with the variables defined in a ruled list and a drawn curve beside it. |
| 8 | **No imagery of the subject.** The product is a map of real bends in real roads, and the pages show none. Illustration is limited to the logo and to icons in circles (pattern 2). A reader cannot see what a 52 ft radius or a 285 ft radius looks like. | all six `before/` pages; `social cards` are the only drawn road | Render real curves from the shipped data as SVG at build time: road edge, dashed centreline, the radius leader to its centre, the turn angle, a scale bar, and the suggested speed range from the same formula. Used as the hero on county pages, the calculator and how-it-works. |
| 9 | **Generic hero**: breadcrumb, huge two-line headline, grey subhead, one pill button, centred in a 720 px column. Headlines are short and plain, but the template is the same on every page. | `build-pages.mjs:255-270`; `information.css:35-48`; all information pages | Two-column hero where the drawing is half the page; headline stays plain. The pill button becomes a rectangular sign-style button. |
| 10 | **Single accent hue used for everything** (teal on links, chips, step numbers, icon circles, buttons, hover tints), so nothing is emphasised. | `information.css:9-12`; `--tint` used on lines 74, 86, 140 | Colour carries meaning: sign yellow only for the road centreline and the suggested-speed readout, teal for actions and paved, brown for unpaved (the same colours as the map). |
| 11 | **Numbered step circles on content that is a sequence**: acceptable per the Anthropic skill (steps are a true sequence), but the pastel circle is decoration. | `information.css:71-77` | Keep numbers, draw them as route markers on a continuous line down the left edge. |
| 12 | **App-store pill as the primary action on every page**, "Free on the App Store" repeated in the sidebar, hero, FAQ and footer. | `index.html:329`; `pages.mjs:79`; `build-pages.mjs:261` | One App Store link per page in the header and one in the footer; hero actions point at the thing the page is about (the map, a county). |
| 13 | **Arkansas-only framing in titles, taglines and footers**: "Arkansas curve map & iPhone curve warnings", "Curve warnings for Arkansas roads". With RydAR now a US product this reads as Arkansas first, US second. | `index.html:326`; `build-pages.mjs` footer line; `pages.mjs` titles | This is content owned by WS4. The templates are written so that the tagline, nav and region name come from content, not from the template. |

### 2.3 Things that are good and stay

Plain, short headlines with a verb ("Find the bends before you go"); the honesty rule "A guide, not a posted limit"; real numbers from `stats.json` only; exactly one `h1` per page; semantic landmarks (header, main, footer, a labelled footer nav), though there is no skip link and the header has no nav (both added in Phase 2); FAQ as native `<details>`; tables in a labelled, focusable scroll region; no third-party scripts on information pages.

## 3. Phase 2 plan, summarised

Identity: US road signage and road plan sheets. Palette from the road itself (asphalt, white edge line, yellow centreline) instead of an app-store teal. Barlow for lettering. Every hero is a drawing of a real curve from the data. Details are in the last section once built.

## 4. Baseline measurements

Measured with `web/audit` (Lighthouse 12, mobile preset with simulated throttling; axe-core 4.11 with WCAG 2.0, 2.1, 2.2 A and AA and best-practice tags, in light and dark colour schemes), the built `web/public` served locally with gzip. Command:

```
cd web/audit && npm ci
CHROME_PATH=/usr/local/bin/chromium node audit.mjs --out ../../docs/web-redesign/before --label before
```

Raw results: `docs/web-redesign/before/before.json`, table in `before.md`.

| Page | Perf | A11y | Best practices | SEO | LCP (ms) | TBT (ms) | CLS | Transfer (KB) | axe nodes light / dark | axe rules |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| / | 58 | 100 | 96 | 100 | 2110 | 26010 | 0.026 | 13006 | 0 / 0 | none |
| /arkansas-curve-map | 100 | 100 | 100 | 100 | 902 | 0 | 0.000 | 9 | 0 / 0 | none |
| /arkansas-curve-map/benton-county | 100 | 100 | 100 | 100 | 901 | 0 | 0.000 | 7 | 0 / 0 | none |
| /how-it-works | 100 | 100 | 100 | 100 | 901 | 0 | 0.000 | 7 | 0 / 0 | none |
| /curve-speed-calculator | 100 | 100 | 100 | 100 | 751 | 0 | 0.000 | 8 | 0 / 0 | none |
| /iphone-app | 100 | 100 | 100 | 100 | 752 | 0 | 0.000 | 7 | 0 / 0 | none |
| /data-and-privacy | 100 | 100 | 100 | 100 | 751 | 0 | 0.000 | 9 | 0 / 0 | none |

Reading the baseline: every information page is already at 100 in all four categories with no axe violations, so the redesign cannot win on those numbers; the target is "do not regress while adding fonts and drawings". The map page (`/`) scores 58 performance because it downloads about 70 MB of GeoJSON (`web/public/data/curves-arkansas-1..4.geojson`, 18 MB each) as soon as the page loads, which is 13 MB over the wire gzipped and 26 s of total blocking time on the simulated phone. That is a data-format problem owned by the compact-format workstream, not a visual one, and is out of scope here.
