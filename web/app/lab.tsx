import Script from "next/script";
import demo from "../public/lab/demo-v1.json" with { type: "json" };

// The replay for /validation-lab. The controls are static markup; /curves-hf/lab.mjs (browser/lab.mts) draws the scene
// from /lab/demo-v1.json with WebGL, or a 2D overhead drawing without it. The study table below needs no script.
type S = { slug: string; kind: string; profile: string; radius_ft: number | null };
const scenarios = demo.scenarios as S[];
const roads = [...new Map(scenarios.map(s => s.kind === "bend"
  ? [s.slug.split("-").slice(0, 2).join("-"), `${s.radius_ft} ft bend`] : ["straight", "Straight"])).entries()];
const CONDITIONS: [string, string][] = [["clean", "Clean GPS"], ["gauss", "GPS noise"], ["corr", "Drifting GPS"], ["dropout", "Dropouts"], ["reverse", "Other direction"]];

export function Lab() {
  return <section className="lab" id="lab" aria-labelledby="lab-title">
    <link rel="stylesheet" href="/lab.css" />
    <div className="lab-pick">
      <div className="seg" role="group" aria-label="Road">{roads.map(([key, name]) =>
        <button key={key} type="button" data-road={key} aria-pressed="false">{name}</button>)}</div>
      <div className="seg" role="group" aria-label="Condition">{CONDITIONS.map(([key, name]) =>
        <button key={key} type="button" data-cond={key} aria-pressed="false">{name}</button>)}</div>
    </div>
    <div className="lab-stage">
      <canvas id="lab-canvas" tabIndex={0} role="img" aria-label="Replay of a simulated drive on synthetic geometry" />
      <p className="lab-sim">Simulated — synthetic geometry</p>
      <div className="lab-views" role="group" aria-label="Camera">
        <button type="button" data-view="chase" aria-pressed="true">Chase</button>
        <button type="button" data-view="overhead" aria-pressed="false">Overhead</button>
      </div>
      <div className="lab-cue" id="lab-cue" role="status" aria-live="polite" hidden>
        <span className="lab-cue-tag">Engine cue text (no audio)</span>
        <span className="lab-cue-line" id="lab-cue-line" />
        <span className="lab-cue-when" id="lab-cue-when" />
      </div>
      <p className="lab-status" id="lab-status" />
      <noscript><p className="lab-status">The replay needs JavaScript. The study counts are in the table below.</p></noscript>
    </div>
    <div className="lab-bar">
      <button type="button" id="lab-play" className="play" aria-label="Play" data-state="play">
        <svg viewBox="0 0 24 24" aria-hidden="true"><path className="i-play" d="M8 5.5v13l11-6.5z" /><path className="i-pause" d="M7 5h3.5v14H7zM13.5 5H17v14h-3.5z" /></svg>
      </button>
      <div className="lab-track">
        <input id="lab-scrub" type="range" min="0" max="60" step="0.05" defaultValue="0" aria-label="Time in the drive" />
        <div className="lab-marks" id="lab-marks" aria-hidden="true" />
      </div>
      <span className="lab-time" id="lab-time">0.0 s</span>
    </div>
    <div className="lab-sum">
      <span className="lab-badge" id="lab-outcome" data-tone="na">Loading</span>
      <h2 id="lab-title">Loading the replay</h2>
    </div>
    <details className="lab-inspect">
      <summary>Inspect this drive</summary>
      <div className="lab-inspect-body">
        <label className="lab-toggle"><input type="checkbox" id="lab-gps" /> Show the GPS fixes the engine received, the true path, the stored bend and the timing lines</label>
        <dl className="lab-readout">
          <div><dt>Speed</dt><dd id="lab-speed">–</dd></div>
          <div><dt>To bend entry</dt><dd id="lab-entry">–</dd></div>
          <div><dt>GPS error</dt><dd id="lab-err">–</dd></div>
          <div><dt>Engine matched</dt><dd id="lab-match">–</dd></div>
          <div><dt>Fix</dt><dd id="lab-fix">–</dd></div>
        </dl>
        <div id="lab-explain" className="lab-explain" />
        <h3>Engine cue text</h3>
        <ol id="lab-log" className="lab-log" />
        <div className="lab-step">
          <button type="button" id="lab-back">Previous fix</button><button type="button" id="lab-fwd">Next fix</button>
        </div>
        <p className="lab-fine">In the overlay: orange dots are GPS fixes, the white line is the true path, the blue line is the stored bend
          (green while the engine has it matched), the blue bar is the bend entry and the yellow bar is 2 s before it.
          Playback runs at 1.5 times drive time, and the car moves at the recorded speed between recorded fixes. Drag to look around, pinch or scroll to zoom,
          Space plays, arrow keys step one fix.</p>
      </div>
    </details>
    <Script type="module" src="/curves-hf/lab.mjs" strategy="afterInteractive" />
  </section>;
}
