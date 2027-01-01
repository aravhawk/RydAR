import Script from "next/script";
import { home } from "../content/pages";
import { datasetCurves } from "../content/totals";
import { fmt } from "../content/stats";
import { FooterLinks } from "./footer-links";
import { metadataFor, StructuredData } from "./seo";

export const metadata = metadataFor(home);

export default function Home() {
  return <>
    <link rel="stylesheet" href="/vendor/maplibre-gl/maplibre-gl.css" />
    <link rel="stylesheet" href="/map.css" />
    <StructuredData page={home} />
    <aside aria-label="Map controls and notes">
      <header className="brand">
        <div className="title-row">
          <img className="mark" src="/logo.svg" width="40" height="40" alt="" />
          <h1>RydAR</h1>
          <span className="sub">Curve map</span>
        </div>
        <p className="count" id="count" role="status" aria-live="polite">Showing {fmt(datasetCurves)} curves in the United States</p>
        <p className="small muted" id="hosted-note" hidden></p>
      </header>

      <section aria-labelledby="where-h">
        <h2 id="where-h">Where</h2>
        <div className="pair">
          <div>
            <label className="field" htmlFor="state">State</label>
            <select id="state">
              <option value="">All states</option>
            </select>
          </div>
          <div>
            <label className="field" htmlFor="county">County</label>
            <select id="county" disabled>
              <option value="">All counties</option>
            </select>
          </div>
        </div>
        <label className="field" htmlFor="find">Find a county or state</label>
        <input id="find" type="search" autoComplete="off" placeholder="For example, Benton" />
        <ul className="results" id="results"></ul>
      </section>

      <section aria-labelledby="show-h">
        <h2 id="show-h">What the map shows</h2>
        <p className="small muted">Each circle counts the bends tighter than 600 ft in radius. Loops, ramps and corners under 50 ft are left out.</p>
        <p className="small muted" id="show-help">Zoom in to see the 50 sharpest curves in each county, first as dots, then as lines. Tap one for its radius and suggested speed.</p>
        <p className="small muted">Zoomed-in curve tiles load from huggingface.co, which sees your IP address and the tiles you request. <a href="/data-and-privacy">Privacy</a></p>
      </section>

      <a className="get-app" href="https://apps.apple.com/us/app/rydar-safe-driving/id6827042655" target="_blank" rel="noopener">
        <img src="/apple-touch-icon.png" width="44" height="44" alt="" />
        <span className="txt"><strong>Get the iPhone app</strong><small>Spoken warnings before tight curves. Free on the App Store.</small></span>
        <svg className="arrow" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d="M7 17L17 7M8 7h9v9"/></svg>
      </a>

      <footer>
        <nav className="more" aria-label="More about RydAR">
          <a href="/iphone-app">iPhone app</a>
          <a href="/how-it-works">How it works</a>
          <a href="/curve-speed-calculator">Speed calculator</a>
          <a href="/validation-lab">Validation Lab</a>
          <a href="/data-and-privacy">Privacy</a>
          <FooterLinks />
        </nav>
        <p className="small muted foot">This site is powered by <a href="https://www.netlify.com">Netlify</a>.</p>
      </footer>
      <noscript><p className="small muted note">The map needs JavaScript.</p></noscript>
    </aside>

    <main id="map" aria-label="Map of curves across the United States">
      <p className="map-hint" id="hint">Click a county to zoom in.</p>
    </main>
    <Script type="module" src="/curves-hf/map.mjs" strategy="afterInteractive" />
  </>;
}
