"use client";

import { useEffect, useRef, useState } from "react";
import { speedRange } from "../content/counties";

/* A sample drive toward one 330 ft paved bend, drawn as the app icon: teal ground, petrol road, a white dot for the car.
   The readout copies the Drive screen's labels. Distances, speeds and timing are illustrative, not engine output. */

const RADIUS_FT = 330;
const [LOW, HIGH] = speedRange(RADIUS_FT, "paved");
const START_FT = 1400;          // distance to the bend when the clip starts
const CUE_FT = 790;             // where this sample places the spoken cue
const ARC_FT = (Math.PI / 2) * RADIUS_FT;
const V0 = 45 * 5280 / 3600;    // ft/s
const V1 = LOW * 5280 / 3600;
const DECEL = (V0 * V0 - V1 * V1) / (2 * CUE_FT);
const T_CUE = (START_FT - CUE_FT) / V0;
const T_ENTRY = T_CUE + (V0 - V1) / DECEL;
const T_EXIT = T_ENTRY + ARC_FT / V1;
const T_END = T_EXIT + 6;
const PLAYBACK = 3;             // the clip runs at three times drive time

type State = {along: number; mph: number; toEntry: number};

// Feet travelled since the start, and speed, at time t.
function sample(t: number): State {
  let along: number, v: number;
  if (t <= T_CUE) { along = V0 * t; v = V0; }
  else if (t <= T_ENTRY) { const s = t - T_CUE; along = START_FT - CUE_FT + V0 * s - DECEL * s * s / 2; v = V0 - DECEL * s; }
  else { along = START_FT + V1 * (t - T_ENTRY); v = V1; }
  return {along, mph: v * 3600 / 5280, toEntry: START_FT - along};
}

// Scene geometry, viewBox 0 0 1200 700: up the left, a quarter turn right around (CX, CY), out to the right.
const X0 = 300, Y_START = 580, Y_ENTRY = 180, CX = 440, CY = 180, R = 140;
const yAt = (toEntry: number) => Y_ENTRY + (Y_START - Y_ENTRY) * (toEntry / START_FT);
function carAt(along: number): [number, number] {
  if (along <= START_FT) return [X0, yAt(START_FT - along)];
  const inArc = along - START_FT;
  if (inArc <= ARC_FT) {
    const a = Math.PI - (inArc / ARC_FT) * (Math.PI / 2);
    return [CX + R * Math.cos(a), CY - R * Math.sin(a)];
  }
  return [CX + (inArc - ARC_FT) * 0.5, CY - R];
}

// The Drive screen's distance format: nearest 10 ft below 1,000 ft, tenths of a mile beyond.
const distance = (ft: number) => ft < 1000 ? `${Math.round(ft / 10) * 10} ft` : `${(ft / 5280).toFixed(1)} mi`;
const clock = (t: number) => `0:${String(Math.floor(t)).padStart(2, "0")}`;
const pct = (t: number) => `${(t / T_END) * 100}%`;

export function DriveDemo() {
  const [t, setT] = useState(T_CUE + 0.6);
  const [playing, setPlaying] = useState(false);
  const frame = useRef(0);
  const now = useRef(t);
  now.current = t;

  useEffect(() => {
    if (!playing) return;
    let last = performance.now();
    const step = (time: number) => {
      const next = Math.min(T_END, now.current + (time - last) / 1000 * PLAYBACK);
      last = time;
      now.current = next;
      setT(next);
      if (next >= T_END) setPlaying(false);
      else frame.current = requestAnimationFrame(step);
    };
    frame.current = requestAnimationFrame(step);
    return () => cancelAnimationFrame(frame.current);
  }, [playing]);

  const toggle = () => {
    if (!playing && t >= T_END - 0.05) setT(0);
    setPlaying(!playing);
  };

  const s = sample(t);
  const [x, y] = carAt(s.along);
  const cued = t >= T_CUE && t < T_ENTRY;
  const ahead = s.toEntry > 0;

  return <section className="drive" aria-labelledby="drive-h" data-cued={cued ? "" : undefined}>
    <h2 id="drive-h" className="sr">Sample drive toward a {RADIUS_FT} ft bend</h2>
    <p className="sr">In this sample the car approaches a {RADIUS_FT} foot paved bend at 45 mph. About {CUE_FT} feet before it,
      the screen shows and the app speaks “Slow to {LOW} mph for the curve ahead.” Use the slider to move through the drive.</p>
    <div className="drive-stage">
      <svg className="drive-scene" viewBox="0 0 1200 700" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
        <path className="road" d={`M${X0} 800 V${CY} A${R} ${R} 0 0 1 ${CX} ${CY - R} H1300`} />
        <path className="radius" d={`M${CX} ${CY} L${CX - R * Math.SQRT1_2} ${CY - R * Math.SQRT1_2}`} />
        <circle className="center" cx={CX} cy={CY} r="6" />
        <text className="tag" x={CX + 18} y={CY + 30}>{RADIUS_FT} ft radius</text>
        <path className="mark cue" d={`M${X0 - 60} ${yAt(CUE_FT)} H${X0 + 60}`} />
        <text className="tag" x={X0 - 76} y={yAt(CUE_FT) + 8} textAnchor="end">Cue</text>
        <path className="mark" d={`M${X0 - 60} ${Y_ENTRY} H${X0 + 60}`} />
        <text className="tag" x={X0 - 76} y={Y_ENTRY + 8} textAnchor="end">Bend</text>
        <circle className="wave" cx={x} cy={y} r="44" style={{transformOrigin: `${x}px ${y}px`}} />
        <circle className="car" cx={x} cy={y} r="24" />
      </svg>
      <span />
      <div className="drive-phone">
        <div className="phone" aria-hidden="true">
          <div className="bar"><span>Camera off</span>
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M4 9.5v5h3.5L12 18.5v-13L7.5 9.5H4z"/><path d="M15.5 9a4 4 0 0 1 0 6M18 6.5a7.5 7.5 0 0 1 0 11"/></svg></div>
          <div><div className="label">Next curve</div><div className="big">{ahead ? distance(s.toEntry) : "—"}</div></div>
          <div className="head">{ahead ? "Curve ahead" : "No curve ahead"}</div>
          <div className="warn">{cued ? `Slow to ${LOW} mph for the curve ahead.` : ""}</div>
          {ahead && <div className="chip"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round"><path d="M7 3 4 21M17 3l3 18M12 4v3M12 10.5v3M12 17v3"/></svg>Paved</div>}
          {ahead && <div className="range">{LOW}–{HIGH} mph<small>Suggested speed</small></div>}
          <div className="now">{Math.round(s.mph)} mph <small>now</small></div>
          <div className="pill"><svg viewBox="0 0 24 24"><path d="M7 5h3.5v14H7zM13.5 5H17v14h-3.5z" /></svg>Pause</div>
        </div>
      </div>
    </div>
    <div className="drive-controls glass">
      <button type="button" className="drive-play" onClick={toggle} aria-label={playing ? "Pause the sample drive" : "Play the sample drive"}>
        <svg viewBox="0 0 24 24" aria-hidden="true"><path d={playing ? "M7 5h3.5v14H7zM13.5 5H17v14h-3.5z" : "M8 5.5v13l11-6.5z"} /></svg>
      </button>
      <div className="drive-track">
        <input type="range" min="0" max={T_END.toFixed(1)} step="0.1" value={t.toFixed(1)}
          aria-label="Time in the sample drive" aria-valuetext={`${clock(t)}, ${ahead ? `${distance(s.toEntry)} to the bend` : "past the bend"}`}
          onChange={event => { setPlaying(false); setT(Number(event.target.value)); }} />
        <div className="drive-marks" aria-hidden="true">
          <span className="cue" style={{left: pct(T_CUE)}}>Cue</span>
          <span style={{left: pct(T_ENTRY)}}>Bend</span>
        </div>
      </div>
      <span className="drive-time">{clock(t)}</span>
    </div>
    <p className="drive-note">Sample drive at 45 mph toward a {RADIUS_FT} ft paved bend, drawn for this page and not to scale.
      In the app, lead time varies with speed, position and direction, and some bends get no warning.</p>
  </section>;
}
