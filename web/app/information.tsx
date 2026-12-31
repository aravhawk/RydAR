import { pages, site, type Block, type InfoPage } from "../content/pages";
import { speedRange, speedText } from "../content/counties";
import { Calculator } from "./calculator";
import { DriveDemo } from "./drive-demo";
import { Lab } from "./lab";
import { Speak } from "./speak";

const icons: Record<string, string> = {
  pin: '<path d="M12 21s7-6.2 7-11a7 7 0 1 0-14 0c0 4.8 7 11 7 11z"/><circle cx="12" cy="10" r="2.5"/>',
  gauge: '<path d="M4 17a8 8 0 1 1 16 0"/><path d="m12 17 4-5"/>',
  speaker: '<path d="M4 9.5v5h3.5L12 18.5v-13L7.5 9.5H4z"/><path d="M15.5 9a4 4 0 0 1 0 6M18 6.5a7.5 7.5 0 0 1 0 11"/>',
  database: '<ellipse cx="12" cy="6" rx="7" ry="3"/><path d="M5 6v12c0 1.7 3.1 3 7 3s7-1.3 7-3V6M5 12c0 1.7 3.1 3 7 3s7-1.3 7-3"/>',
  wheel: '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="2"/><path d="M3 12h7M14 12h7M12 14v7"/>',
  person: '<circle cx="12" cy="8" r="4"/><path d="M4.5 21c1-4 4-6 7.5-6s6.5 2 7.5 6"/>',
  camera: '<path d="M4 8h3l1.5-2h7L17 8h3v11H4z"/><circle cx="12" cy="13" r="3.5"/>',
  share: '<path d="M12 15V4M8 8l4-4 4 4"/><path d="M5 14v6h14v-6"/>',
  phone: '<rect x="7" y="2.5" width="10" height="19" rx="2.5"/><path d="M11 18.5h2"/>',
};

function Icon({name}: {name: string}) {
  return <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round"
    strokeLinejoin="round" aria-hidden="true" dangerouslySetInnerHTML={{__html: icons[name]}} />;
}

// Rich text and SVG paths come exclusively from the checked-in content.
function Paragraph({html, className}: {html: string; className?: string}) {
  return <p className={className} dangerouslySetInnerHTML={{__html: html}} />;
}

function Arrow({down = false}) {
  return <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.5" strokeLinecap="round"
    strokeLinejoin="round" aria-hidden="true"><path d={down ? "m6 9 6 6 6-6" : "M7 17 17 7M8 7h9v9"} /></svg>;
}

const slug = (text: string) => text.toLowerCase().replace(/[’']/g, "").replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");

// The speaker and road glyphs the app's Drive screen uses (SF Symbols speaker.wave.2 and road.lanes), drawn as one-color paths.
export const Speaker = () => <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round"
  strokeLinejoin="round" aria-hidden="true"><path d="M4 9.5v5h3.5L12 18.5v-13L7.5 9.5H4z"/><path d="M15.5 9a4 4 0 0 1 0 6M18 6.5a7.5 7.5 0 0 1 0 11"/></svg>;
export const Road = () => <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round"
  aria-hidden="true"><path d="M7 3 4 21M17 3l3 18M12 4v3M12 10.5v3M12 17v3"/></svg>;

/* Drawings for the three steps on /how-it-works. */
const stepArt: Record<string, React.ReactNode> = {
  points: <svg className="art" viewBox="0 0 360 200" aria-hidden="true">
    <path className="road" d="M30 170 L120 170 Q200 170 230 110 Q255 60 330 40" />
    <path className="line" d="M30 170 L120 170 Q200 170 230 110 Q255 60 330 40" />
    {[[30, 170], [75, 170], [120, 170], [165, 160], [205, 137], [230, 110], [255, 76], [292, 50], [330, 40]].map(([x, y]) =>
      <circle key={x} className="dot" cx={x} cy={y} r="6" />)}
    <text x="30" y="40">Public road line</text>
  </svg>,
  formula: <svg className="art" viewBox="0 0 360 200" aria-hidden="true">
    <path className="road" d="M40 180 A150 150 0 0 1 190 30" />
    <path className="line" d="M40 180 A150 150 0 0 1 190 30" />
    <circle className="ink" cx="190" cy="180" r="5" />
    <path className="dash" d="M190 180 L84 74" />
    <text x="160" y="140" textAnchor="end">R</text>
    <text className="num" x="330" y="110" textAnchor="end">√15R(e+f)</text>
  </svg>,
  timing: <svg className="art" viewBox="0 0 360 200" aria-hidden="true">
    <path className="road" d="M30 150 H210 Q300 150 320 60" />
    <path className="line" d="M30 150 H210 Q300 150 320 60" />
    <circle className="car" cx="70" cy="150" r="11" />
    <path className="dash" d="M70 110 H210" />
    <path className="dash" d="M210 100 V120" />
    <text x="140" y="96" textAnchor="middle">Distance to the bend</text>
  </svg>,
};

/* A measured bend, the opening figure on /how-it-works. 330 ft is the example radius used across the site. */
function CurveFigure() {
  const radius = 330;
  const [low] = speedRange(radius, "paved");
  const cx = 230, cy = 120, r = 260;
  const arc = Array.from({length: 7}, (_, i) => {
    const a = (Math.PI / 2) * (i / 6);
    return [cx + r * Math.sin(a), cy + r * Math.cos(a)];
  });
  return <figure className="figure-curve">
    <div className="figure-grid">
      <svg viewBox="0 0 640 440" role="img" aria-label={`A ${radius} ft radius bend, measured from points along the road line`}>
        <path className="road" d={`M-40 ${cy + r} H${cx} A${r} ${r} 0 0 0 ${cx + r} ${cy} V-40`} />
        <path className="line" d={`M-40 ${cy + r} H${cx} A${r} ${r} 0 0 0 ${cx + r} ${cy} V-40`} />
        <path className="r" d={`M${cx} ${cy} L${cx + r * Math.SQRT1_2} ${cy + r * Math.SQRT1_2}`} />
        <circle className="c" cx={cx} cy={cy} r="6" />
        {[[40, cy + r], [140, cy + r], ...arc, [cx + r, 60], [cx + r, -10]].map(([x, y], i) =>
          <circle key={i} className="pt" cx={x} cy={y} r="8" />)}
        <text className="t ink" x={cx + 40} y={cy + 92}>R = {radius} ft</text>
        <text className="t" x={cx - 16} y={cy - 18} textAnchor="end">Center of the bend</text>
      </svg>
      <div className="figure-read">
        <p className="label">Suggested speed, paved</p>
        <p className="value">{speedText(radius, "paved")}</p>
        <p className="label">RydAR says</p>
        <p className="say">“Slow to {low} mph for the curve ahead.”</p>
      </div>
    </div>
    <figcaption>A {radius} ft bend, drawn for this page. Dots mark points on the road line that the radius is measured from.</figcaption>
  </figure>;
}

function Content({block}: {block: Block}) {
  switch (block.type) {
    case "calculator": return <div className="band"><Calculator radius={block.radius} /></div>;
    case "lab": return <Lab />;
    case "steps": return <div className="band"><ol className="steps">{block.items.map(([title, text], i) =>
      <li key={title}>{block.art?.[i] && stepArt[block.art[i]]}<h2>{title}</h2><Paragraph html={text} /></li>)}</ol></div>;
    case "tiles": return <div className="band"><div className="ledger">
      {block.items.map(([name, title, text]) => <section key={title}>
        <h3><Icon name={name} />{title}</h3><Paragraph html={text} />
      </section>)}
    </div></div>;
    case "sentence": return <section className="band sentence" aria-labelledby="hear-h">
      <h2 id="hear-h">{block.title}</h2>
      <blockquote dangerouslySetInnerHTML={{__html: block.line}} />
      <div className="after"><p>{block.text}</p><Speak text={block.speak} /></div>
    </section>;
    case "modes": return <section className="band" aria-labelledby="modes-h">
      <h2 id="modes-h">{block.title}</h2><p>{block.text}</p>
      <div className="modes">
        <figure className="mode">
          <div className="phone" aria-hidden="true">
            <div className="bar"><span>Camera on</span><Speaker /></div>
            <div><div className="label">Next curve</div><div className="big">420 ft</div></div>
            <div className="head">Curve ahead</div>
            <div className="chip"><Road />Paved</div>
            <div className="range">{speedText(330, "paved")}<small>Suggested speed</small></div>
            <div className="pill"><svg viewBox="0 0 24 24"><path d="M7 5h3.5v14H7zM13.5 5H17v14h-3.5z" /></svg>Pause</div>
          </div>
          <figcaption><h3>{block.items[0][0]}</h3><p>{block.items[0][1]}</p></figcaption>
        </figure>
        <figure className="mode">
          <div className="phone" aria-hidden="true">
            <div className="bar"><span>Teen driver</span><Speaker /></div>
            <svg className="moon" viewBox="0 0 24 24" fill="currentColor"><path d="M14.5 3.2a8.8 8.8 0 1 0 6.3 12.6A7.4 7.4 0 0 1 14.5 3.2z" /></svg>
            <div className="away">Put the phone away.</div>
            <div className="status">Warnings are on.</div>
          </div>
          <figcaption><h3>{block.items[1][0]}</h3><p>{block.items[1][1]}</p></figcaption>
        </figure>
      </div>
      <p className="redrawn">Screens redrawn for this page from the app’s layout. Sample values.</p>
    </section>;
    case "measure": return <section className="band measure" aria-label={`${block.value} ${block.unit}`}>
      <p className="value">{block.value}<span className="unit">{block.unit}</span></p>
      <div>{block.text.map(text => <Paragraph key={text} html={text} />)}
        <p><a className="link" href={block.link[1]}>{block.link[0]} →</a></p></div>
    </section>;
    case "brief": {
      const rows: [string, number, string][] = [[ "Hill Road", 120, "Cued, as forecast"], ["River Bend Road", 210, "Cued, as forecast"], ["Hill Road", 330, "Quiet, as forecast"]];
      return <section className="band brief" aria-labelledby="brief-h">
        <div className="brief-copy">
          <h2 id="brief-h" className="section-title">{block.title}</h2>
          <p className="since">{block.since}</p>
          {block.text.map(text => <Paragraph key={text} html={text} />)}</div>
        <div className="brief-sheet glass" aria-label="Sample Curve Brief with Trip Recap results">
          <h3>Curve Brief</h3>
          <p className="meta">Sample route · Bends: {rows.length}</p>
          <ol>{rows.map(([road, radius, recap], i) => <li key={radius}>
            <span className="rank">{i + 1}</span>
            <span className="bend">{road}<small>Radius {radius} ft</small></span>
            <span className="advice">{speedRange(radius, "paved")[0]}<small>mph advice</small></span>
            <span className="recap">Trip Recap: {recap}</span>
          </li>)}</ol>
          <p className="sample">Made-up route and road names. Advice from the same formula the app uses, paved roads.</p>
        </div>
      </section>;
    }
    case "limits": return <section className="band limits" aria-labelledby="limits-h">
      <h2 id="limits-h">{block.title}</h2>
      <ul>{block.items.map(([title, text]) => <li key={title}><strong>{title}</strong>{text}</li>)}</ul>
      <p className="close" dangerouslySetInnerHTML={{__html: block.close}} />
    </section>;
    case "ledger": return <section className="band" aria-labelledby={`${slug(block.title)}-h`}>
      <h2 id={`${slug(block.title)}-h`}>{block.title}</h2><p>{block.text}</p>
      <div className="ledger">{block.items.map(([icon, title, lines]) => <section key={title}>
        <h3><Icon name={icon} />{title}</h3>
        <ul>{lines.map(line => <li key={line} dangerouslySetInnerHTML={{__html: line}} />)}</ul>
      </section>)}</div>
      {block.link && <p className="more-link"><a href={block.link[1]}>{block.link[0]} →</a></p>}
    </section>;
    case "cta": return <section className="band cta" aria-labelledby="cta-h">
      <img src="/apple-touch-icon.png" width="88" height="88" alt="" />
      <h2 id="cta-h">{block.title}</h2><p>{block.text}</p>
      <a className="button" href={block.action[1]} rel="noopener">{block.action[0]}<Arrow /></a>
    </section>;
    case "faq": {
      const title = block.title || "Questions";
      return <section className="band faq-wrap" aria-labelledby={`${slug(title)}-h`}>
        <h2 id={`${slug(title)}-h`}>{title}</h2>
        <div className="card faq">
          {block.items.map(([question, answer, spanish]) => <details key={question}>
            <summary>{question}<Arrow down /></summary><Paragraph html={answer} />
            {spanish && <p lang="es" dangerouslySetInnerHTML={{__html: spanish}} />}
          </details>)}
        </div>
      </section>;
    }
    case "formula": return <section className="band formula" aria-label="The formula">
      <p className="equation" aria-label="V equals the square root of 15 times R times e plus f">{block.formula}</p>
      <ul>{block.terms.map(term => {
        const [symbol, ...rest] = term.split(" ");
        return <li key={term}><b>{symbol}</b>{rest.join(" ")}</li>;
      })}</ul><Paragraph html={block.text} />
    </section>;
    case "table": {
      const cell = (index: number) => block.numeric?.includes(index) ? "num" : undefined;
      const top = (value: string) => Number(value.split("–")[1]?.replace(/\D/g, "") || 0);
      const max = block.bars ? Math.max(...block.rows.flatMap(([, ...values]) => values.map(top))) : 0;
      return <div className="band"><section className="card data">
        <h2>{block.title}</h2><Paragraph html={block.text} />
        <div className="scroll" role="region" aria-label={block.title} tabIndex={0}><table>
          <thead><tr>{block.head.map((head, i) => <th key={head} scope="col" className={cell(i)}>{head}</th>)}</tr></thead>
          <tbody>{block.rows.map(([label, ...values]) => <tr key={label}>
            <th scope="row" className={cell(0)}>{label}</th>
            {values.map((value, i) => block.bars
              ? <td key={block.head[i+1]} className={`num bar ${i ? "unpaved" : ""}`} style={{"--w": (top(value) / max).toFixed(3)} as React.CSSProperties}><span>{value}</span></td>
              : <td key={block.head[i+1]} className={cell(i+1)}>{value}</td>)}
          </tr>)}</tbody>
        </table></div>
      </section></div>;
    }
    case "policy": return <div className="band policy-wrap">
      <nav className="toc" aria-labelledby="toc-h"><h2 id="toc-h">On this page</h2>
        <ol>{block.sections.map(([title]) => <li key={title}><a href={`#${slug(title)}`}>{title}</a></li>)}</ol>
      </nav>
      <article className="card policy">
        {block.sections.map(([title, entries]) => <section key={title} id={slug(title)}><h2>{title}</h2>
          {entries.map((part, index) => typeof part === "string" ? <Paragraph key={index} html={part} />
            : <ul key={index}>{part.list.map(line => <li key={line} dangerouslySetInnerHTML={{__html: line}} />)}</ul>)}
        </section>)}
        <p className="updated">Last updated {block.updated}.</p>
      </article>
    </div>;
    case "note": return <div className="band read note"><p dangerouslySetInnerHTML={{__html: block.text}} /></div>;
  }
}

type ContentPage = Pick<InfoPage, "heading" | "intro" | "action" | "blocks">
  & Partial<Pick<InfoPage, "path" | "label" | "secondary" | "hero">>;

// The root not-found page is part of every route's server tree, so a React <link> there makes every page, the map
// included, preload information.css. The not-found page passes hoist={false} and gets a plain, parser-blocking link.
export function Information({page, hoist = true}: {page: ContentPage; hoist?: boolean}) {
  const links = [["/", "Map"], ...pages.map(item => [item.path, item.label])];
  const external = page.action?.[1].startsWith("http");
  return <>
    {hoist ? <link rel="stylesheet" href="/information.css" />
      : <div hidden dangerouslySetInnerHTML={{__html: '<link rel="stylesheet" href="/information.css">'}} />}
    <header className="top">
      <a className="wordmark" href="/" aria-label="RydAR home"><img src="/logo.svg" width="40" height="40" alt="" />RydAR</a>
      {page.path !== "/iphone-app" && <a className="top-get" href={site.appStore} rel="noopener"><Icon name="phone" /><span>Get the iPhone app</span></a>}
    </header>
    <main id="main" data-page={page.path?.slice(1) || "missing"}>
      <header className={`hero${page.hero ? ` has-${page.hero}` : ""}`}>
        <div className="hero-text">
          {page.label && <nav className="crumb" aria-label="Breadcrumb"><a href="/">RydAR</a>
            <span aria-hidden="true">/</span><span aria-current="page">{page.label}</span></nav>}
          <h1>{page.heading}</h1>
          <div className="hero-aside">
            <p className="lede">{page.intro}</p>
            {(page.action || page.secondary) && <div className="actions">
              {page.action && <a className="button" href={page.action[1]} rel={external ? "noopener" : undefined}>{page.action[0]}<Arrow /></a>}
              {page.secondary && <a className="link" href={page.secondary[1]}>{page.secondary[0]} →</a>}
            </div>}
          </div>
        </div>
        {page.hero === "curve" && <CurveFigure />}
      </header>
      {page.hero === "drive" && <DriveDemo />}
      {page.blocks.map((block, index) => <Content key={index} block={block} />)}
    </main>
    <footer>
      <div className="foot-top">
        <div className="foot-brand">
          <a className="wordmark" href="/"><img src="/logo.svg" width="32" height="32" alt="" />RydAR</a>
          <p>{site.tagline} A guide, not a posted limit.</p>
        </div>
        <nav aria-label="Footer">{links.filter(([path]) => path !== page.path).map(([path, label]) =>
          <a key={path} href={path}>{label}</a>)}
          <a href={site.appStore} rel="noopener">RydAR on the App Store</a>
          <a href={`mailto:${site.supportEmail}`}>Support</a>
          <a href={site.source}>GitHub</a>
        </nav>
      </div>
      <p className="brandline"><strong>RydAR</strong> · Source code under Apache 2.0 · This site is powered by <a href="https://www.netlify.com">Netlify</a>.</p>
    </footer>
  </>;
}
