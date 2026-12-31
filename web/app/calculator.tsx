"use client";

import { useState } from "react";
import { FRICTION } from "../content/counties";

// The bend drawn at the radius you type, one pixel per foot: up to a half turn, so a tighter radius turns further.
function Bend({feet}: {feet: number}) {
  const px = feet;                         // 1 px per foot in a 600 x 500 drawing
  const length = 380;
  const turn = Math.min(Math.PI, length / px);
  // Center what is drawn: a hairpin sits mid-frame, a gentle bend rises off the top.
  const rise = turn >= Math.PI / 2 ? Math.min(px, 380) : 380;
  const x0 = 150, y0 = 190 + rise / 2, cx = x0 + px, cy = y0;
  const end = [cx + px * Math.cos(Math.PI - turn), cy - px * Math.sin(Math.PI - turn)];
  const heading = [Math.sin(Math.PI - turn), Math.cos(Math.PI - turn)];
  const exit = [end[0] + heading[0] * 1200, end[1] + heading[1] * 1200];
  const road = `M${x0} 1100 V${y0} A${px} ${px} 0 0 1 ${end[0].toFixed(1)} ${end[1].toFixed(1)} L${exit[0].toFixed(1)} ${exit[1].toFixed(1)}`;
  const mid = Math.PI - turn / 2;
  const onArc = [cx + px * Math.cos(mid), cy - px * Math.sin(mid)];
  const centerShown = cx < 580;
  return <svg viewBox="0 0 600 500" preserveAspectRatio="xMidYMid meet" aria-hidden="true">
    <path className="road" d={road} />
    <path className="edge" d={road} />
    {centerShown && <>
      <path className="r" d={`M${cx} ${cy} L${onArc[0].toFixed(1)} ${onArc[1].toFixed(1)}`} />
      <circle className="c" cx={cx} cy={cy} r="5" />
    </>}
    <circle className="car" cx={x0} cy={Math.min(480, y0 + 50)} r="13" />
  </svg>;
}

export function Calculator({radius}: {radius: number}) {
  const [value, setValue] = useState(String(radius));
  const [unit, setUnit] = useState("ft");
  const [surface, setSurface] = useState<keyof typeof FRICTION>("paved");
  const feet = Number(value) * (unit === "m" ? 3.28084 : 1);
  const valid = Number.isFinite(feet) && feet > 0;
  const low = Math.sqrt(15 * feet * (FRICTION[surface] - 0.02));
  const high = Math.sqrt(15 * feet * (FRICTION[surface] + 0.02));
  const range = (factor: number) => `${Math.floor(low * factor)}–${Math.floor(high * factor)}`;
  const [min, max, step] = unit === "m" ? [15, 300, 1] : [50, 1000, 10];
  const slider = Math.min(max, Math.max(min, Number(value) || min));

  return <section className="calc" aria-label="Curve speed calculator">
    <div className="calc-main">
      <form id="calc" className="calc-form" onSubmit={event => event.preventDefault()}>
        <div className="calc-field">
          <label htmlFor="radius">Curve radius</label>
          <div className="calc-input">
            <input id="radius" name="radius" type="number" inputMode="decimal" min="1" max="100000" step="any"
              value={value} onChange={event => setValue(event.target.value)} />
            <select id="unit" name="unit" aria-label="Radius unit" value={unit} onChange={event => setUnit(event.target.value)}>
              <option value="ft">ft</option><option value="m">m</option>
            </select>
          </div>
        </div>
        <fieldset className="calc-field">
          <legend>Road surface</legend>
          <div className="segmented">
            {(["paved", "unpaved"] as const).map(kind => <label key={kind}>
              <input type="radio" name="surface" value={kind} checked={surface === kind} onChange={() => setSurface(kind)} />
              <span>{kind === "paved" ? "Paved" : "Unpaved"}</span>
            </label>)}
          </div>
        </fieldset>
      </form>
      <input className="calc-slider" type="range" min={min} max={max} step={step} value={slider}
        aria-label={`Curve radius in ${unit === "m" ? "meters" : "feet"}`} onChange={event => setValue(event.target.value)} />
      <div className="calc-readout">
        <p className="label">Suggested speed</p>
        <output className="calc-result" htmlFor="radius unit" aria-live="polite">
          <span id="calc-speed">{valid ? range(1) : "–"}</span><span className="calc-unit">mph</span>
        </output>
        <p className="calc-sub" id="calc-sub">{valid
          ? <>About {range(1.609344)} km/h. RydAR would say <q>Slow to {Math.floor(low)} mph for the curve ahead.</q></>
          : "Enter a radius above zero."}</p>
      </div>
    </div>
    <figure className="calc-art">{valid ? <Bend feet={feet} /> : null}
      <figcaption>Every radius is drawn at the same scale{!valid ? "." : feet > 430 ? ", so this bend barely turns." : feet < 40 ? ", so this bend doubles back on itself." : ". The dot is the bend’s center."}</figcaption></figure>
  </section>;
}
