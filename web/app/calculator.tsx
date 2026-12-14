"use client";

import { useState } from "react";
import { FRICTION } from "../content/counties";

export function Calculator({radius}: {radius: number}) {
  const [value, setValue] = useState(String(radius));
  const [unit, setUnit] = useState("ft");
  const [surface, setSurface] = useState<keyof typeof FRICTION>("paved");
  const feet = Number(value) * (unit === "m" ? 3.28084 : 1);
  const valid = Number.isFinite(feet) && feet > 0;
  const low = Math.sqrt(15 * feet * (FRICTION[surface] - 0.02));
  const high = Math.sqrt(15 * feet * (FRICTION[surface] + 0.02));
  const range = (factor: number) => `${Math.floor(low * factor)}–${Math.floor(high * factor)}`;

  return <section className="card calc" aria-label="Curve speed calculator">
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
    <output className="calc-result" htmlFor="radius unit" aria-live="polite">
      <span id="calc-speed">{valid ? range(1) : "–"}</span><span className="calc-unit">mph</span>
    </output>
    <p className="calc-sub" id="calc-sub">{valid
      ? `About ${range(1.609344)} km/h. RydAR would say “Slow to ${Math.floor(low)} mph for the curve ahead.”`
      : "Enter a radius above zero."}</p>
  </section>;
}
