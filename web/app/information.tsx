import { pages, site, type Block, type InfoPage } from "../content/pages";
import { Calculator } from "./calculator";
import { Lab } from "./lab";

const icons: Record<string, string> = {
  pin: '<path d="M12 21s7-6.2 7-11a7 7 0 1 0-14 0c0 4.8 7 11 7 11z"/><circle cx="12" cy="10" r="2.5"/>',
  gauge: '<path d="M4 17a8 8 0 1 1 16 0"/><path d="m12 17 4-5"/>',
  speaker: '<path d="M4 9.5v5h3.5L12 18.5v-13L7.5 9.5H4z"/><path d="M15.5 9a4 4 0 0 1 0 6M18 6.5a7.5 7.5 0 0 1 0 11"/>',
  database: '<ellipse cx="12" cy="6" rx="7" ry="3"/><path d="M5 6v12c0 1.7 3.1 3 7 3s7-1.3 7-3V6M5 12c0 1.7 3.1 3 7 3s7-1.3 7-3"/>',
  wheel: '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="2"/><path d="M3 12h7M14 12h7M12 14v7"/>',
  person: '<circle cx="12" cy="8" r="4"/><path d="M4.5 21c1-4 4-6 7.5-6s6.5 2 7.5 6"/>',
  camera: '<path d="M4 8h3l1.5-2h7L17 8h3v11H4z"/><circle cx="12" cy="13" r="3.5"/>',
  share: '<path d="M12 15V4M8 8l4-4 4 4"/><path d="M5 14v6h14v-6"/>',
};

// Rich text and SVG paths come exclusively from the checked-in content.
function Paragraph({html}: {html: string}) {
  return <p dangerouslySetInnerHTML={{__html: html}} />;
}

function Content({block}: {block: Block}) {
  switch (block.type) {
    case "calculator": return <Calculator radius={block.radius} />;
    case "lab": return <Lab />;
    case "steps": return <ol className="card steps">{block.items.map(([title, text]) =>
      <li key={title}><div><h2>{title}</h2><Paragraph html={text} /></div></li>)}</ol>;
    case "tiles": return <div className="tiles" data-count={block.items.length}>
      {block.items.map(([name, title, text]) => <section key={title} className="card tile">
        <span className="icon"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2"
          strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" dangerouslySetInnerHTML={{__html: icons[name]}} /></span>
        <h2>{title}</h2><Paragraph html={text} />
      </section>)}
    </div>;
    case "faq": return <section className="card faq">
      <h2>{block.title || "Questions"}</h2>
      {block.items.map(([question, answer, spanish]) => <details key={question}>
        <summary>{question}<Arrow down /></summary><Paragraph html={answer} />
        {spanish && <p lang="es" dangerouslySetInnerHTML={{__html: spanish}} />}
      </details>)}
    </section>;
    case "formula": return <section className="card formula">
      <p className="equation" aria-label="V equals the square root of 15 times R times e plus f">{block.formula}</p>
      <ul>{block.terms.map(term => <li key={term}>{term}</li>)}</ul><Paragraph html={block.text} />
    </section>;
    case "table": {
      const cell = (index: number) => block.numeric?.includes(index) ? "num" : undefined;
      return <section className="card data">
        <h2>{block.title}</h2><Paragraph html={block.text} />
        <div className="scroll" role="region" aria-label={block.title} tabIndex={0}><table>
          <thead><tr>{block.head.map((head, i) => <th key={head} scope="col" className={cell(i)}>{head}</th>)}</tr></thead>
          <tbody>{block.rows.map(([label, ...values]) => <tr key={label}>
            <th scope="row" className={cell(0)}>{label}</th>
            {values.map((value, i) => <td key={block.head[i+1]} className={cell(i+1)}>{value}</td>)}
          </tr>)}</tbody>
        </table></div>
      </section>;
    }
    case "policy": return <article className="card policy">
      {block.sections.map(([title, entries]) => <section key={title}><h2>{title}</h2>
        {entries.map((part, index) => typeof part === "string" ? <Paragraph key={index} html={part} />
          : <ul key={index}>{part.list.map(line => <li key={line} dangerouslySetInnerHTML={{__html: line}} />)}</ul>)}
      </section>)}
      <p className="updated">Last updated {block.updated}.</p>
    </article>;
    case "note": return <p className="note" dangerouslySetInnerHTML={{__html: block.text}} />;
  }
}

function Arrow({down = false}) {
  return <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.5" strokeLinecap="round"
    strokeLinejoin="round" aria-hidden="true"><path d={down ? "m6 9 6 6 6-6" : "M7 17 17 7M8 7h9v9"} /></svg>;
}

type ContentPage = Pick<InfoPage, "heading" | "intro" | "action" | "blocks"> & Partial<Pick<InfoPage, "path" | "label">>;

// The root not-found page is part of every route's server tree, so a React <link> there makes every page, the map
// included, preload information.css. The not-found page passes hoist={false} and gets a plain, parser-blocking link.
export function Information({page, hoist = true}: {page: ContentPage; hoist?: boolean}) {
  const links = [["/", "Map"], ...pages.map(item => [item.path, item.label])];
  return <>
    {hoist ? <link rel="stylesheet" href="/information.css" />
      : <div hidden dangerouslySetInnerHTML={{__html: '<link rel="stylesheet" href="/information.css">'}} />}
    <header className="top">
      <a className="wordmark" href="/" aria-label="RydAR home"><img src="/logo.svg" width="40" height="40" alt="" />RydAR</a>
    </header>
    <main id="main">
      <header className="hero">
        {page.label && <nav className="crumb" aria-label="Breadcrumb"><a href="/">RydAR</a>
          <span aria-hidden="true">/</span><span aria-current="page">{page.label}</span></nav>}
        <h1>{page.heading}</h1><p className="lede">{page.intro}</p>
        {page.action && <a className="action" href={page.action[1]}>{page.action[0]}<Arrow /></a>}
      </header>
      {page.blocks.map((block, index) => <Content key={index} block={block} />)}
    </main>
    <footer>
      <nav aria-label="Footer">{links.filter(([path]) => path !== page.path).map(([path, label]) =>
        <a key={path} href={path}>{label}</a>)}
        <a href={site.appStore} rel="noopener">RydAR on the App Store</a>
        <a href={`mailto:${site.supportEmail}`}>Support</a>
        <a href={site.source}>GitHub</a>
      </nav>
      <p className="brandline"><strong>RydAR</strong> · {site.tagline} · This site is powered by <a href="https://www.netlify.com">Netlify</a>.</p>
    </footer>
  </>;
}
