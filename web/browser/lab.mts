// Validation Lab replay for /validation-lab: a small WebGL scene, with a 2D fallback.
//
// Data: one static file, /lab/demo-v1.json, written by tools/validation-lab/synth_demo.py after two pinned builds of
// the real RydAR warning engine replayed invented roads (quarter-circle bends and a straight road). Positions are
// relative metres; there are no coordinates, curve IDs, map tiles, keys or network services. Every cue shown is the
// engine's own output at the fix where it was produced. Between recorded fixes the car moves at constant speed along
// the generated road, which is how the generator moved it, so motion only interpolates the recorded timestamps.

type XY = [number, number];
type Fix = { t: number; v: number; course: number; gps: XY; true: XY; to_entry_m: number | null; in_curve: boolean;
  matched: string | null; dist_m: number | null; spoke: string | null };
type Cue = { fix: number; t: number; line: string; curves: (string | null)[] };
type Bend = { role: string; radius_ft: number; eligible: boolean; line: XY[] };
type Scenario = { slug: string; kind: "bend" | "straight"; profile: string; radius_ft: number | null; base_speed_mps: number;
  road: XY[]; curves: Bend[]; fixes: Fix[]; cues: Cue[] };
type Data = { schema: string; scenarios: Scenario[] };
type V3 = [number, number, number];

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;
let canvas = $<HTMLCanvasElement>("lab-canvas");
const reduce = matchMedia("(prefers-reduced-motion: reduce)");
const MPH = 2.236936;
const PROFILE: Record<string, string> = { clean: "clean GPS", gauss: "GPS noise", corr: "drifting GPS and heading",
  dropout: "GPS dropouts", reverse: "driven the other way" };
const title = (s: Scenario) => `${s.kind === "bend" ? `${s.radius_ft} ft bend` : "Straight road"}, ${PROFILE[s.profile]}`;

let data: Data, sc: Scenario;
let rafId: number | null = null;
let t = 0, playing = false, rate = 1.5, last = 0, lastFix = -1;
let view: "chase" | "overhead" = reduce.matches ? "overhead" : "chase";
let showGps = false;
let yawOffset = 0, pitchOffset = 0, zoom = 1;
let along: number[] = [], road: XY[] = [], roadCum: number[] = [];

// ---------- path helpers ----------
const lerp = (a: number, b: number, f: number) => a + (b - a) * f;
const end = () => sc.fixes[sc.fixes.length - 1].t;
function fixAt(time: number) { let i = 0; while (i + 1 < sc.fixes.length && sc.fixes[i + 1].t <= time) i++; return i; }
function densify(pts: XY[], step: number): XY[] {
  const out: XY[] = [];
  for (let i = 0; i + 1 < pts.length; i++) {
    const [ax, ay] = pts[i], [bx, by] = pts[i + 1], n = Math.max(1, Math.ceil(Math.hypot(bx - ax, by - ay) / step));
    for (let k = 0; k < n; k++) out.push([lerp(ax, bx, k / n), lerp(ay, by, k / n)]);
  }
  out.push(pts[pts.length - 1]);
  return out;
}
function prepareRoad() {
  road = densify(sc.road, 3);
  roadCum = [0];
  for (let i = 1; i < road.length; i++) roadCum.push(roadCum[i - 1] + Math.hypot(road[i][0] - road[i - 1][0], road[i][1] - road[i - 1][1]));
  // distance along the road of each recorded true position (monotone search)
  along = []; let seg = 0;
  for (const f of sc.fixes) {
    let best = Infinity, bs = 0;
    for (let i = seg; i < Math.min(road.length - 1, seg + 400); i++) {
      const [ax, ay] = road[i], [bx, by] = road[i + 1], dx = bx - ax, dy = by - ay, L = dx * dx + dy * dy || 1;
      const k = Math.max(0, Math.min(1, ((f.true[0] - ax) * dx + (f.true[1] - ay) * dy) / L));
      const d = Math.hypot(f.true[0] - ax - dx * k, f.true[1] - ay - dy * k);
      if (d < best) { best = d; bs = roadCum[i] + k * Math.sqrt(L); seg = i; }
    }
    along.push(bs);
  }
}
function pointAt(s: number): [XY, number] {
  s = Math.max(0, Math.min(roadCum[roadCum.length - 1], s));
  let i = 0; while (i + 2 < roadCum.length && roadCum[i + 1] < s) i++;
  const k = (s - roadCum[i]) / ((roadCum[i + 1] - roadCum[i]) || 1), a = road[i], b = road[i + 1];
  return [[lerp(a[0], b[0], k), lerp(a[1], b[1], k)], Math.atan2(b[0] - a[0], b[1] - a[1])];
}
function sAt(time: number) {
  const i = fixAt(time), j = Math.min(i + 1, sc.fixes.length - 1), span = sc.fixes[j].t - sc.fixes[i].t;
  return span > 0 ? lerp(along[i], along[j], Math.min(1, Math.max(0, (time - sc.fixes[i].t) / span))) : along[i];
}
function sOfEntry(d: number) { // road distance where the generator's distance-to-entry equals d
  const f = sc.fixes;
  for (let i = 0; i + 1 < f.length; i++) {
    const a = f[i].to_entry_m, b = f[i + 1].to_entry_m;
    if (a != null && b != null && (a - d) * (b - d) <= 0 && a !== b) return lerp(along[i], along[i + 1], (a - d) / (a - b));
  }
  return null;
}
function hash(a: number, b: number) {
  let h = (a * 374761393 + b * 668265263) | 0;
  h = Math.imul(h ^ (h >>> 13), 1274126177);
  return ((h ^ (h >>> 16)) >>> 0) / 4294967296;
}
function noise(x: number, y: number) { // smooth value noise for terrain
  const xi = Math.floor(x), yi = Math.floor(y), xf = x - xi, yf = y - yi, s = (v: number) => v * v * (3 - 2 * v);
  const a = hash(xi, yi), b = hash(xi + 1, yi), c = hash(xi, yi + 1), d = hash(xi + 1, yi + 1);
  return lerp(lerp(a, b, s(xf)), lerp(c, d, s(xf)), s(yf));
}
function roadDist(x: number, y: number) {
  let best = Infinity;
  for (let i = 0; i + 1 < sc.road.length; i++) {
    const [ax, ay] = sc.road[i], [bx, by] = sc.road[i + 1], dx = bx - ax, dy = by - ay, L = dx * dx + dy * dy || 1;
    const k = Math.max(0, Math.min(1, ((x - ax) * dx + (y - ay) * dy) / L));
    best = Math.min(best, Math.hypot(x - ax - dx * k, y - ay - dy * k));
  }
  return best;
}
const fmtM = (m: number) => `${Math.round(Math.abs(m))} m`;
const rel = (d: number) => d >= 0 ? `${fmtM(d)} before the bend` : `${fmtM(d)} past the bend entry`;
const esc = (s: string) => s.replace(/[&<>"]/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]!));

// ---------- meshes ----------
class Mesh {
  p: number[] = []; n: number[] = []; c: number[] = [];
  tri(a: V3, b: V3, d: V3, col: V3, nrm?: V3) {
    const u = [b[0] - a[0], b[1] - a[1], b[2] - a[2]], v = [d[0] - a[0], d[1] - a[1], d[2] - a[2]];
    let nn = nrm ?? [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]] as V3;
    const l = Math.hypot(...nn) || 1; nn = [nn[0] / l, nn[1] / l, nn[2] / l];
    for (const q of [a, b, d]) { this.p.push(...q); this.n.push(...nn); this.c.push(...col); }
  }
  quad(a: V3, b: V3, c: V3, d: V3, col: V3, nrm?: V3) { this.tri(a, b, c, col, nrm); this.tri(a, c, d, col, nrm); }
  box(cx: number, cy: number, z0: number, l: number, w: number, h: number, col: V3) {
    const x0 = cx - w / 2, x1 = cx + w / 2, y0 = cy - l / 2, y1 = cy + l / 2, z1 = z0 + h;
    this.quad([x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1], col);
    this.quad([x0, y0, z0], [x0, y1, z0], [x1, y1, z0], [x1, y0, z0], col);
    this.quad([x0, y0, z0], [x1, y0, z0], [x1, y0, z1], [x0, y0, z1], col);
    this.quad([x1, y1, z0], [x0, y1, z0], [x0, y1, z1], [x1, y1, z1], col);
    this.quad([x0, y1, z0], [x0, y0, z0], [x0, y0, z1], [x0, y1, z1], col);
    this.quad([x1, y0, z0], [x1, y1, z0], [x1, y1, z1], [x1, y0, z1], col);
  }
  /** A wheel: cylinder along x. */
  wheel(cx: number, cy: number, r: number, w: number, col: V3, hub: V3) {
    const n = 14, x0 = cx - w / 2, x1 = cx + w / 2;
    for (let k = 0; k < n; k++) {
      const a = k / n * Math.PI * 2, b = (k + 1) / n * Math.PI * 2;
      const p = (x: number, ang: number): V3 => [x, cy + Math.cos(ang) * r, r + Math.sin(ang) * r];
      this.quad(p(x0, a), p(x1, a), p(x1, b), p(x0, b), col, [0, Math.cos((a + b) / 2), Math.sin((a + b) / 2)]);
      for (const [x, s] of [[x0, -1], [x1, 1]] as [number, number][]) {
        const q = (ang: number, rr: number): V3 => [x, cy + Math.cos(ang) * rr, r + Math.sin(ang) * rr];
        this.tri([x, cy, r], s > 0 ? q(a, r * 0.6) : q(b, r * 0.6), s > 0 ? q(b, r * 0.6) : q(a, r * 0.6), hub, [s, 0, 0]);
        this.quad(q(a, r * 0.6), q(a, r), q(b, r), q(b, r * 0.6), col, [s, 0, 0]);
      }
    }
  }
  cone(x: number, y: number, z0: number, r: number, h: number, col: V3, seg = 7) {
    for (let k = 0; k < seg; k++) {
      const a = k / seg * Math.PI * 2, b = (k + 1) / seg * Math.PI * 2;
      this.tri([x + Math.cos(a) * r, y + Math.sin(a) * r, z0], [x + Math.cos(b) * r, y + Math.sin(b) * r, z0], [x, y, z0 + h], col);
    }
  }
}
const rgb = (h: string): V3 => [parseInt(h.slice(1, 3), 16) / 255, parseInt(h.slice(3, 5), 16) / 255, parseInt(h.slice(5, 7), 16) / 255];

function ribbonMesh(m: Mesh, pts: XY[], left: number, right: number, z: number, col: V3, dash?: [number, number]) {
  const nrm = pts.map((p, k) => { const a = pts[Math.max(0, k - 1)], b = pts[Math.min(pts.length - 1, k + 1)], d = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1; return [(b[1] - a[1]) / d, -(b[0] - a[0]) / d] as XY; });
  let s = 0;
  for (let k = 0; k + 1 < pts.length; k++) {
    const L = Math.hypot(pts[k + 1][0] - pts[k][0], pts[k + 1][1] - pts[k][1]);
    const on = !dash || (s % (dash[0] + dash[1])) < dash[0];
    s += L;
    if (!on) continue;
    const P = (i: number, o: number): V3 => [pts[i][0] + nrm[i][0] * o, pts[i][1] + nrm[i][1] * o, z];
    m.quad(P(k, left), P(k + 1, left), P(k + 1, right), P(k, right), col, [0, 0, 1]);
  }
}
function sceneMesh(): Mesh {
  const m = new Mesh();
  const xs = sc.road.map(p => p[0]), ys = sc.road.map(p => p[1]);
  const cx = (Math.min(...xs) + Math.max(...xs)) / 2, cy = (Math.min(...ys) + Math.max(...ys)) / 2, half = 1700, N = 70;
  // terrain: gentle hills that flatten to the road's level near it
  const hgt = (x: number, y: number) => {
    const d = roadDist(x, y), k = Math.max(0, Math.min(1, (d - 25) / 160));
    return k * k * (noise(x / 180, y / 180) * 22 + noise(x / 55, y / 55) * 4 - 6);
  };
  const g: V3[][] = [];
  for (let i = 0; i <= N; i++) { g.push([]); for (let j = 0; j <= N; j++) { const x = cx - half + 2 * half * i / N, y = cy - half + 2 * half * j / N; g[i].push([x, y, hgt(x, y) - 0.05]); } }
  const g1 = rgb("#4f7a3e"), g2 = rgb("#6d8f45"), g3 = rgb("#3f6a39");
  for (let i = 0; i < N; i++) for (let j = 0; j < N; j++) {
    const v = noise(i / 6, j / 6), col: V3 = v < 0.4 ? g3 : v < 0.75 ? g1 : g2;
    m.quad(g[i][j], g[i + 1][j], g[i + 1][j + 1], g[i][j + 1], col);
  }
  const R = densify(sc.road, 3);
  ribbonMesh(m, R, -6.2, 6.2, 0.0, rgb("#6c6a5e"));          // gravel shoulder
  ribbonMesh(m, R, -3.75, 3.75, 0.03, rgb("#34383c"));       // asphalt, two 3.6 m lanes
  ribbonMesh(m, R, -3.55, -3.4, 0.05, rgb("#e9ecec"));       // edge lines
  ribbonMesh(m, R, 3.4, 3.55, 0.05, rgb("#e9ecec"));
  ribbonMesh(m, R, -0.08, 0.08, 0.05, rgb("#e7b53a"), [3, 9]); // dashed centre line
  // trees and roadside posts, deterministic
  const trunk = rgb("#5a4632"), leaf = [rgb("#2f5a33"), rgb("#3c6b38"), rgb("#264d2e")];
  for (let gx = Math.floor((cx - 700) / 16); gx <= (cx + 700) / 16; gx++) for (let gy = Math.floor((cy - 700) / 16); gy <= (cy + 700) / 16; gy++) {
    const r = hash(gx, gy);
    if (r > 0.3) continue;
    const x = gx * 16 + hash(gy, gx) * 14, y = gy * 16 + hash(gx + 9, gy) * 14, d = roadDist(x, y);
    if (d < 16 || (d < 40 && r > 0.12)) continue;
    const z = hgt(x, y) - 0.1, h = 6 + hash(gx, gy + 5) * 8, col = leaf[Math.floor(hash(gy + 2, gx) * 3)];
    m.box(x, y, z, 0.5, 0.5, h * 0.35, trunk);
    m.cone(x, y, z + h * 0.25, h * 0.26, h * 0.6, col);
    m.cone(x, y, z + h * 0.5, h * 0.19, h * 0.5, col);
  }
  for (let k = 0; k < R.length; k += 14) {
    const a = R[Math.max(0, k - 1)], b = R[Math.min(R.length - 1, k + 1)], d = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1, nx = (b[1] - a[1]) / d, ny = -(b[0] - a[0]) / d;
    for (const side of [-1, 1]) {
      const x = R[k][0] + nx * 7 * side, y = R[k][1] + ny * 7 * side;
      m.box(x, y, 0, 0.12, 0.12, 1.0, rgb("#f2f2f2")); m.box(x, y, 0.8, 0.13, 0.13, 0.14, rgb("#ff9f0a"));
    }
  }
  return m;
}
function carMesh(): Mesh { // local frame: +y forward, +x right, z up; a compact hatchback, 4.3 m
  const m = new Mesh(), paint = rgb("#2b9fb6"), dark = rgb("#1d2326"), glass = rgb("#22343c"), tyre = rgb("#151718"), hub = rgb("#b8c0c4");
  m.box(0, 0, 0.38, 4.3, 1.78, 0.5, paint);              // lower body
  m.box(0, 0, 0.22, 3.2, 1.6, 0.16, dark);               // sills between the wheels
  m.box(0, 1.55, 0.87, 1.2, 1.7, 0.08, paint);           // bonnet line
  m.box(0, -0.25, 0.87, 2.5, 1.62, 0.52, glass);         // glasshouse
  m.box(0, -0.3, 1.39, 2.2, 1.56, 0.07, paint);          // roof
  m.box(0, 2.16, 0.42, 0.04, 1.6, 0.18, dark);           // grille
  m.box(0, -2.16, 0.36, 0.05, 1.7, 0.16, dark);          // rear bumper
  for (const x of [-0.62, 0.62]) { m.box(x, 2.16, 0.66, 0.05, 0.36, 0.12, rgb("#fff4cf")); m.box(x, -2.16, 0.62, 0.05, 0.36, 0.14, rgb("#ff2d2d")); }
  for (const [x, y] of [[-0.9, 1.35], [0.9, 1.35], [-0.9, -1.35], [0.9, -1.35]]) m.wheel(x, y, 0.34, 0.26, tyre, hub);
  m.quad([-1.05, -2.35, 0.005], [1.05, -2.35, 0.005], [1.05, 2.35, 0.005], [-1.05, 2.35, 0.005], rgb("#25292c"), [0, 0, 1]); // contact shadow
  return m;
}
function ringMesh(r0: number, r1: number): Mesh {
  const m = new Mesh(), n = 40, c = rgb("#ff375f");
  for (let k = 0; k < n; k++) {
    const a = k / n * Math.PI * 2, b = (k + 1) / n * Math.PI * 2;
    m.quad([Math.cos(a) * r0, Math.sin(a) * r0, 0], [Math.cos(a) * r1, Math.sin(a) * r1, 0], [Math.cos(b) * r1, Math.sin(b) * r1, 0], [Math.cos(b) * r0, Math.sin(b) * r0, 0], c, [0, 0, 1]);
  }
  return m;
}

// ---------- WebGL ----------
type Buf = { vao: WebGLVertexArrayObject; bufs: WebGLBuffer[]; count: number };
let gl: WebGL2RenderingContext | null = null;
let prog: WebGLProgram, skyProg: WebGLProgram, U: Record<string, WebGLUniformLocation | null> = {};
let scene: Buf | null = null, carBuf: Buf, ringBuf: Buf;
const VS = `#version 300 es
in vec3 aP; in vec3 aN; in vec3 aC; uniform mat4 uVP; uniform mat4 uM; out vec3 vN; out vec3 vC; out vec3 vW;
void main(){ vec4 w = uM * vec4(aP,1.0); vW = w.xyz; vN = mat3(uM) * aN; vC = aC; gl_Position = uVP * w; }`;
const FS = `#version 300 es
precision highp float; in vec3 vN; in vec3 vC; in vec3 vW; uniform vec3 uEye; uniform vec3 uSun; uniform vec3 uFog; uniform float uA; uniform float uFlat;
out vec4 o;
void main(){ vec3 n = normalize(vN); float d = max(dot(n, uSun), 0.0); float hemi = 0.5 + 0.5 * n.z;
  vec3 c = vC * mix(vec3(0.34,0.32,0.30), vec3(0.62,0.70,0.78), hemi) + vC * vec3(1.0,0.95,0.85) * d * 0.85;
  c = mix(c, vC, uFlat);
  float dist = length(vW - uEye); float f = 1.0 - exp(-pow(dist * 0.0016, 1.6));
  o = vec4(mix(c, uFog, f), uA); }`;
const SKY_VS = `#version 300 es
in vec2 aP; out vec2 vP; void main(){ vP = aP; gl_Position = vec4(aP, 0.999, 1.0); }`;
const SKY_FS = `#version 300 es
precision highp float; in vec2 vP; uniform float uHz; uniform vec3 uFog; out vec4 o;
void main(){ float k = clamp((vP.y - uHz) / (1.0 - uHz), 0.0, 1.0); o = vec4(mix(uFog, vec3(0.33,0.55,0.74), pow(k, 0.7)), 1.0); }`;
function compile(vs: string, fs: string) {
  const g = gl!, p = g.createProgram()!;
  for (const [type, src] of [[g.VERTEX_SHADER, vs], [g.FRAGMENT_SHADER, fs]] as [number, string][]) {
    const s = g.createShader(type)!; g.shaderSource(s, src); g.compileShader(s);
    if (!g.getShaderParameter(s, g.COMPILE_STATUS)) throw new Error(g.getShaderInfoLog(s) ?? "shader");
    g.attachShader(p, s);
  }
  g.linkProgram(p);
  if (!g.getProgramParameter(p, g.LINK_STATUS)) throw new Error(g.getProgramInfoLog(p) ?? "link");
  return p;
}
// Re-uploading into an existing Buf reuses its vertex array and buffers, so a per-frame overlay or a new scenario
// never allocates new GL objects (deleting only the vertex array used to leave its three buffers behind).
function upload(m: Mesh, old?: Buf | null, usage: number = WebGL2RenderingContext.STATIC_DRAW): Buf {
  const g = gl!;
  const vao = old?.vao ?? g.createVertexArray()!, bufs = old?.bufs ?? [];
  g.bindVertexArray(vao);
  ([["aP", m.p], ["aN", m.n], ["aC", m.c]] as [string, number[]][]).forEach(([name, arr], i) => {
    const b = bufs[i] ??= g.createBuffer()!; g.bindBuffer(g.ARRAY_BUFFER, b); g.bufferData(g.ARRAY_BUFFER, new Float32Array(arr), usage);
    if (!old) { const loc = g.getAttribLocation(prog, name); g.enableVertexAttribArray(loc); g.vertexAttribPointer(loc, 3, g.FLOAT, false, 0, 0); }
  });
  g.bindVertexArray(null);
  return { vao, bufs, count: m.p.length / 3 };
}
let skyVao: WebGLVertexArrayObject, skyHz: WebGLUniformLocation | null, skyFog: WebGLUniformLocation | null;
function initGL() {
  gl = canvas.getContext("webgl2", { antialias: true });
  if (!gl) return false;
  prog = compile(VS, FS); skyProg = compile(SKY_VS, SKY_FS);
  for (const u of ["uVP", "uM", "uEye", "uSun", "uFog", "uA", "uFlat"]) U[u] = gl.getUniformLocation(prog, u);
  skyHz = gl.getUniformLocation(skyProg, "uHz"); skyFog = gl.getUniformLocation(skyProg, "uFog");
  carBuf = upload(carMesh()); ringBuf = upload(ringMesh(0.85, 1.0));
  skyVao = gl.createVertexArray()!; gl.bindVertexArray(skyVao);
  const b = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, b); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  const loc = gl.getAttribLocation(skyProg, "aP"); gl.enableVertexAttribArray(loc); gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);
  gl.bindVertexArray(null);
  return true;
}
// column-major 4x4 helpers
function persp(fovy: number, asp: number, n: number, f: number) { const k = 1 / Math.tan(fovy / 2); return [k / asp, 0, 0, 0, 0, k, 0, 0, 0, 0, (f + n) / (n - f), -1, 0, 0, 2 * f * n / (n - f), 0]; }
function look(e: V3, c: V3): number[] {
  const f = norm([c[0] - e[0], c[1] - e[1], c[2] - e[2]]), s = norm(cross(f, [0, 0, 1])), u = cross(s, f);
  return [s[0], u[0], -f[0], 0, s[1], u[1], -f[1], 0, s[2], u[2], -f[2], 0, -dot(s, e), -dot(u, e), dot(f, e), 1];
}
const cross = (a: V3, b: V3): V3 => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const dot = (a: V3, b: V3) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const norm = (a: V3): V3 => { const l = Math.hypot(...a) || 1; return [a[0] / l, a[1] / l, a[2] / l]; };
function mul(a: number[], b: number[]) { const o: number[] = Array.from({ length: 16 }, () => 0); for (let i = 0; i < 4; i++) for (let j = 0; j < 4; j++) for (let k = 0; k < 4; k++) o[j * 4 + i] += a[k * 4 + i] * b[j * 4 + k]; return o; }
function model(x: number, y: number, z: number, hd: number, s = 1) { const c = Math.cos(hd) * s, n = Math.sin(hd) * s; return [c, -n, 0, 0, n, c, 0, 0, 0, 0, s, 0, x, y, z, 1]; }
const I = model(0, 0, 0, 0);

let camHead: number | null = null;
function camera(car: XY, hd: number, asp: number): { vp: number[]; eye: V3; hz: number } {
  if (camHead == null || reduce.matches) camHead = hd;
  else { let d = hd - camHead; d = Math.atan2(Math.sin(d), Math.cos(d)); camHead += d * 0.08; }
  const yaw = camHead + yawOffset;
  let eye: V3, at: V3;
  if (view === "chase") {
    const back = 13 * zoom, up = Math.max(1.2, (3.6 + pitchOffset * 10) * zoom);
    eye = [car[0] - Math.sin(yaw) * back, car[1] - Math.cos(yaw) * back, up];
    at = [car[0] + Math.sin(yaw) * 18, car[1] + Math.cos(yaw) * 18, 1.2];
  } else {
    const back = 12 * zoom, up = (60 + pitchOffset * 80) * zoom;
    eye = [car[0] - Math.sin(yaw) * back, car[1] - Math.cos(yaw) * back, up];
    at = [car[0] + Math.sin(yaw) * 6, car[1] + Math.cos(yaw) * 6, 0];
  }
  const fov = view === "chase" ? 0.95 : 0.8, P = persp(fov, asp, 1.0, 4000), V = look(eye, at);
  // horizon height in clip space for the sky gradient
  const dir = norm([at[0] - eye[0], at[1] - eye[1], at[2] - eye[2]]), pitch = Math.asin(dir[2]);
  return { vp: mul(P, V), eye, hz: Math.max(-1, Math.min(1, Math.tan(-pitch) / Math.tan(fov / 2))) };
}
let dyn: Buf | null = null;
function drawGL(w: number, h: number) {
  const g = gl!, dpr = Math.min(devicePixelRatio || 1, 2);
  if (canvas.width !== Math.round(w * dpr) || canvas.height !== Math.round(h * dpr)) { canvas.width = Math.round(w * dpr); canvas.height = Math.round(h * dpr); }
  g.viewport(0, 0, canvas.width, canvas.height);
  g.clearColor(0.72, 0.80, 0.84, 1); g.clear(g.COLOR_BUFFER_BIT | g.DEPTH_BUFFER_BIT);
  const s = sAt(t), [car, hd] = pointAt(s), cam = camera(car, hd, w / h), fog: V3 = [0.72, 0.80, 0.84];
  g.disable(g.DEPTH_TEST); g.useProgram(skyProg); g.uniform1f(skyHz, cam.hz); g.uniform3fv(skyFog, fog);
  g.bindVertexArray(skyVao); g.drawArrays(g.TRIANGLES, 0, 3);
  g.enable(g.DEPTH_TEST); g.useProgram(prog);
  g.uniformMatrix4fv(U.uVP, false, cam.vp); g.uniform3fv(U.uEye, cam.eye); g.uniform3fv(U.uSun, norm([-0.45, -0.55, 0.7])); g.uniform3fv(U.uFog, fog);
  g.uniform1f(U.uA, 1); g.uniform1f(U.uFlat, 0);
  const drawBuf = (b: Buf, m: number[]) => { g.uniformMatrix4fv(U.uM, false, m); g.bindVertexArray(b.vao); g.drawArrays(g.TRIANGLES, 0, b.count); };
  drawBuf(scene!, I);
  drawBuf(carBuf, model(car[0], car[1], 0.03, hd));
  // inspection overlay: recorded GPS fixes, true path and the stored bend, drawn flat on top of the road
  if (showGps) {
    const m = new Mesh(), fx = sc.fixes.filter(f => f.t <= t), orange = rgb("#ff9f0a"), white = rgb("#ffffff");
    for (const b of sc.curves) ribbonMesh(m, densify(b.line, 1.5), -0.25, 0.25, 0.09, sc.fixes[fixAt(t)].matched === "bend" ? rgb("#34c759") : rgb("#4fd1e8"));
    const tp = [...fx.map(f => f.true), car]; if (tp.length > 1) ribbonMesh(m, densify(tp, 2), -0.12, 0.12, 0.1, white);
    for (const f of fx) for (let k = 0; k < 8; k++) {
      const a = k / 8 * Math.PI * 2, b = (k + 1) / 8 * Math.PI * 2, r = 0.9;
      m.tri([f.gps[0], f.gps[1], 0.12], [f.gps[0] + Math.cos(a) * r, f.gps[1] + Math.sin(a) * r, 0.12], [f.gps[0] + Math.cos(b) * r, f.gps[1] + Math.sin(b) * r, 0.12], orange, [0, 0, 1]);
    }
    const e = sOfEntry(0), l = sOfEntry(2 * sc.base_speed_mps);
    for (const [sv, col] of [[e, rgb("#4fd1e8")], [l, rgb("#ffd166")]] as [number | null, V3][]) if (sv != null) {
      const [p, h2] = pointAt(sv), nx = Math.cos(h2), ny = -Math.sin(h2), tx = Math.sin(h2) * 0.4, ty = Math.cos(h2) * 0.4;
      m.quad([p[0] - nx * 3.7 - tx, p[1] - ny * 3.7 - ty, 0.11], [p[0] + nx * 3.7 - tx, p[1] + ny * 3.7 - ty, 0.11], [p[0] + nx * 3.7 + tx, p[1] + ny * 3.7 + ty, 0.11], [p[0] - nx * 3.7 + tx, p[1] - ny * 3.7 + ty, 0.11], col, [0, 0, 1]);
    }
    if (m.p.length) { dyn = upload(m, dyn, g.DYNAMIC_DRAW); g.uniform1f(U.uFlat, 1); drawBuf(dyn, I); g.uniform1f(U.uFlat, 0); }
  }
  // the moment a cue is produced: a ring that spreads on the road for 2.5 s
  const cue = sc.cues.filter(c => sc.fixes[c.fix].t <= t).at(-1);
  if (cue && !reduce.matches) {
    const age = t - sc.fixes[cue.fix].t;
    if (age < 2.5) {
      const [p] = pointAt(along[cue.fix]);
      g.enable(g.BLEND); g.blendFunc(g.SRC_ALPHA, g.ONE_MINUS_SRC_ALPHA); g.depthMask(false);
      g.uniform1f(U.uA, 1 - age / 2.5); g.uniform1f(U.uFlat, 1);
      drawBuf(ringBuf, model(p[0], p[1], 0.12, 0, 3 + age * 9));
      g.uniform1f(U.uA, 1); g.uniform1f(U.uFlat, 0); g.depthMask(true); g.disable(g.BLEND);
    }
  }
}

// ---------- 2D fallback (no WebGL): overhead line drawing ----------
function draw2D(w: number, h: number) {
  const c = canvas.getContext("2d")!, dpr = Math.min(devicePixelRatio || 1, 2);
  if (canvas.width !== Math.round(w * dpr) || canvas.height !== Math.round(h * dpr)) { canvas.width = Math.round(w * dpr); canvas.height = Math.round(h * dpr); }
  c.setTransform(dpr, 0, 0, dpr, 0, 0); c.fillStyle = "#5d7f48"; c.fillRect(0, 0, w, h);
  const [car] = pointAt(sAt(t)), k = Math.min(w, h) / 220, P = (p: XY): XY => [w / 2 + (p[0] - car[0]) * k, h / 2 - (p[1] - car[1]) * k];
  c.lineCap = "round"; c.lineJoin = "round";
  for (const [wd, col] of [[12.4, "#6c6a5e"], [7.5, "#34383c"]] as [number, string][]) {
    c.strokeStyle = col; c.lineWidth = wd * k; c.beginPath(); sc.road.forEach((p, i) => i ? c.lineTo(...P(p)) : c.moveTo(...P(p))); c.stroke();
  }
  if (showGps) for (const f of sc.fixes.filter(f => f.t <= t)) { c.fillStyle = "#ff9f0a"; c.beginPath(); c.arc(...P(f.gps), 3, 0, 7); c.fill(); }
  c.fillStyle = "#2b9fb6"; c.beginPath(); c.arc(...P(car), 6, 0, 7); c.fill(); c.strokeStyle = "#fff"; c.lineWidth = 2; c.stroke();
}

// ---------- page ----------
function verdict(s: Scenario): [string, string] {
  const first = s.cues.find(c => c.curves.includes("bend"));
  if (s.kind === "straight") return s.cues.length ? ["Cue with no bend", "bad"] : ["Silent: no bend", "ok"];
  if (!first) return ["No cue", "bad"];
  return s.fixes[first.fix].to_entry_m! >= 2 * s.base_speed_mps ? ["Cue before the bend", "ok"] : ["Cue under 2 s before entry", "bad"];
}
// Input, resize and toggles ask for a redraw; at most one runs per animation frame. Playback draws from tick().
let redrawId: number | null = null, onScreen = true, stale = false;
function requestDraw() {
  if (redrawId === null) redrawId = requestAnimationFrame(() => { redrawId = null; if (sc) draw(); });
}
function draw() {
  // Off screen, only the timeline and the text readouts advance; the scene is drawn again when it scrolls back in.
  if (!onScreen) { stale = true; hud(); return; }
  stale = false;
  const w = canvas.clientWidth, h = canvas.clientHeight;
  if (gl) drawGL(w, h); else draw2D(w, h);
  hud();
}
function hud() {
  const i = fixAt(t), f = sc.fixes[i];
  $("lab-time").textContent = `${t.toFixed(1)} s`;
  ($("lab-scrub") as HTMLInputElement).value = String(t);
  const shown = sc.cues.filter(c => c.t <= t && t - c.t < 6).at(-1), strip = $("lab-cue");
  if (strip.hidden !== !shown) strip.hidden = !shown;
  if (shown && strip.dataset.fix !== String(shown.fix)) {
    const d = sc.fixes[shown.fix].to_entry_m;
    strip.dataset.fix = String(shown.fix);
    $("lab-cue-line").textContent = `“${shown.line}”`;
    $("lab-cue-when").textContent = d != null ? rel(d) : `at ${shown.t} s`;
  }
  if (i === lastFix) return;
  lastFix = i;
  $("lab-speed").textContent = `${Math.round(f.v * MPH)} mph`;
  $("lab-entry").textContent = f.to_entry_m == null ? "no bend" : f.in_curve ? "in the bend" : f.to_entry_m < 0 ? "past it" : fmtM(f.to_entry_m);
  $("lab-err").textContent = `${Math.hypot(f.gps[0] - f.true[0], f.gps[1] - f.true[1]).toFixed(1)} m`;
  $("lab-match").textContent = f.matched === "bend" ? `the ${sc.radius_ft} ft bend` : "nothing";
  $("lab-fix").textContent = `${i + 1} of ${sc.fixes.length}`;
  document.querySelectorAll<HTMLElement>("#lab-log li").forEach((li) => li.classList.toggle("past", Number(li.dataset.fix) <= i));
}
function explain() {
  const s = sc, [v, tone] = verdict(s), mph = Math.round(s.base_speed_mps * MPH);
  const errs = s.fixes.map(f => Math.hypot(f.gps[0] - f.true[0], f.gps[1] - f.true[1]));
  const first = s.cues[0], d = first ? s.fixes[first.fix].to_entry_m : null;
  const lines = [
    s.kind === "bend" ? `An invented ${s.radius_ft} ft quarter-circle bend at ${mph} mph with ${PROFILE[s.profile]}${s.profile === "reverse" ? ", entered from the short exit side" : ""}.`
      : `An invented straight road at ${mph} mph with ${PROFILE[s.profile]}.`,
    first ? `The engine produced “${first.line}” at ${first.t} s${d != null ? `, ${rel(d)}, about ${(d / s.base_speed_mps).toFixed(1)} s ahead` : ""}.`
      : s.kind === "straight" ? "The engine produced no cue; there is no bend." : "The engine produced no cue for this bend.",
    `GPS error averaged ${(errs.reduce((a, b) => a + b, 0) / errs.length).toFixed(1)} m (at most ${Math.max(...errs).toFixed(1)} m) over ${s.fixes.length} fixes. Both pinned engine builds gave identical output at every fix.`,
  ];
  $("lab-outcome").textContent = v; $("lab-outcome").dataset.tone = tone;
  $("lab-title").textContent = title(s);
  $("lab-explain").innerHTML = lines.map(l => `<p>${esc(l)}</p>`).join("");
  $("lab-log").innerHTML = s.cues.length ? s.cues.map(c => `<li data-fix="${c.fix}"><button type="button" data-t="${c.t}">${c.t.toFixed(0)} s</button> “${esc(c.line)}”</li>`).join("") : "<li>No cue on this drive.</li>";
  canvas.setAttribute("aria-label", `Simulated drive on synthetic geometry: ${title(s)}. ${v}. ${lines[1]}`);
  const T = end();
  $("lab-marks").innerHTML = s.cues.map(c => `<span class="tick" style="left:${c.t / T * 100}%"></span>`).join("");
}
function select(slug: string, autoplay: boolean) {
  sc = data.scenarios.find(s => s.slug === slug) ?? data.scenarios[0];
  prepareRoad();
  if (gl) scene = upload(sceneMesh(), scene);
  t = 0; camHead = null; lastFix = -1; yawOffset = 0; pitchOffset = 0; delete $("lab-cue").dataset.fix;
  const scrub = $<HTMLInputElement>("lab-scrub"); scrub.max = String(end()); scrub.step = "0.05";
  const [road, cond] = sc.slug.startsWith("straight") ? ["straight", sc.profile] : [sc.slug.split("-").slice(0, 2).join("-"), sc.profile];
  document.querySelectorAll<HTMLButtonElement>("[data-road]").forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.road === road)));
  document.querySelectorAll<HTMLButtonElement>("[data-cond]").forEach((b) => {
    b.setAttribute("aria-pressed", String(b.dataset.cond === cond));
    b.disabled = !data.scenarios.some(s => s.slug === (road === "straight" ? `straight-${b.dataset.cond}` : `${road}-${b.dataset.cond}`));
  });
  history.replaceState(null, "", `#${sc.slug}`);
  explain(); setPlaying(autoplay); draw();
}
function pick(road?: string, cond?: string) {
  const [r0, c0] = sc.slug.startsWith("straight") ? ["straight", sc.profile] : [sc.slug.split("-").slice(0, 2).join("-"), sc.profile];
  const r = road ?? r0;
  let c = cond ?? c0;
  const slug = (cc: string) => r === "straight" ? `straight-${cc}` : `${r}-${cc}`;
  if (!data.scenarios.some(s => s.slug === slug(c))) c = "clean";
  select(slug(c), !reduce.matches);
}
function setPlaying(p: boolean) {
  if (rafId !== null) cancelAnimationFrame(rafId);
  rafId = null;
  playing = p;
  const b = $("lab-play"); b.setAttribute("aria-label", p ? "Pause" : "Play"); b.dataset.state = p ? "pause" : "play";
  if (p) { if (t >= end()) t = 0; last = performance.now(); rafId = requestAnimationFrame(tick); }
}
function tick(now: number) {
  rafId = null;
  if (!playing) return;
  t = Math.min(end(), t + (now - last) / 1000 * rate); last = now; draw();
  if (t >= end()) { setPlaying(false); return; }
  rafId = requestAnimationFrame(tick);
}
function seek(v: number) { t = Math.max(0, Math.min(end(), v)); camHead = null; draw(); }
function step(d: number) { setPlaying(false); seek(sc.fixes[Math.max(0, Math.min(sc.fixes.length - 1, fixAt(t) + d))].t); }
function setView(v: "chase" | "overhead") {
  view = v; camHead = null; zoom = 1; pitchOffset = 0;
  document.querySelectorAll<HTMLButtonElement>("[data-view]").forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.view === v)));
  if (sc) draw();
}

async function main() {
  const ok = (() => { try { return initGL(); } catch { gl = null; return false; } })();
  // A canvas that already handed out a WebGL context can never give a 2D one. If WebGL started and then failed
  // (shader compile or link), swap in a fresh copy of the canvas, with the same id and attributes, for the 2D drawing.
  if (!ok && canvas.getContext("2d") === null) {
    const fresh = canvas.cloneNode(false) as HTMLCanvasElement;
    canvas.replaceWith(fresh); canvas = fresh;
  }
  if (!ok) { view = "overhead"; document.documentElement.classList.add("lab-2d"); }
  data = await (await fetch("/lab/demo-v1.json")).json();
  if (data.schema !== "rydar-validation-lab/synthetic-demo-v1") throw new Error(`unknown schema ${data.schema}`);
  $("lab-play").addEventListener("click", () => setPlaying(!playing));
  $("lab-back").addEventListener("click", () => step(-1));
  $("lab-fwd").addEventListener("click", () => step(1));
  $("lab-scrub").addEventListener("input", e => { setPlaying(false); seek(Number((e.target as HTMLInputElement).value)); });
  $("lab-gps").addEventListener("change", e => { showGps = (e.target as HTMLInputElement).checked; requestDraw(); });
  document.querySelectorAll<HTMLButtonElement>("[data-road]").forEach((b) => b.addEventListener("click", () => pick(b.dataset.road)));
  document.querySelectorAll<HTMLButtonElement>("[data-cond]").forEach((b) => b.addEventListener("click", () => pick(undefined, b.dataset.cond)));
  document.querySelectorAll<HTMLButtonElement>("[data-view]").forEach((b) => b.addEventListener("click", () => setView(b.dataset.view as "chase" | "overhead")));
  $("lab-log").addEventListener("click", e => { const b = (e.target as HTMLElement).closest("button"); if (b) { setPlaying(false); seek(Number(b.dataset.t)); } });
  canvas.addEventListener("keydown", e => {
    if (e.key === " ") { e.preventDefault(); setPlaying(!playing); }
    else if (e.key === "ArrowRight") { e.preventDefault(); step(1); }
    else if (e.key === "ArrowLeft") { e.preventDefault(); step(-1); }
  });
  const pts = new Map<number, XY>();
  let pinch = 0;
  canvas.addEventListener("pointerdown", e => { pts.set(e.pointerId, [e.clientX, e.clientY]); canvas.setPointerCapture(e.pointerId); });
  canvas.addEventListener("pointermove", e => {
    const p = pts.get(e.pointerId);
    if (!p) return;
    if (pts.size === 2) {
      const [a, b] = [...pts.values()], d = Math.hypot(a[0] - b[0], a[1] - b[1]);
      pts.set(e.pointerId, [e.clientX, e.clientY]);
      const [a2, b2] = [...pts.values()], d2 = Math.hypot(a2[0] - b2[0], a2[1] - b2[1]);
      if (pinch) zoom = Math.max(0.5, Math.min(3, zoom * d / d2));
      pinch = d2; requestDraw(); return;
    }
    yawOffset -= (e.clientX - p[0]) * 0.006;
    pitchOffset = Math.max(-0.2, Math.min(1, pitchOffset + (e.clientY - p[1]) * 0.003));
    pts.set(e.pointerId, [e.clientX, e.clientY]); requestDraw();
  });
  const up = (e: PointerEvent) => { pts.delete(e.pointerId); pinch = 0; };
  canvas.addEventListener("pointerup", up); canvas.addEventListener("pointercancel", up);
  canvas.addEventListener("wheel", e => { e.preventDefault(); zoom = Math.max(0.5, Math.min(3, zoom * (1 + e.deltaY * 0.001))); requestDraw(); }, { passive: false });
  new ResizeObserver(() => requestDraw()).observe(canvas);
  new IntersectionObserver(([entry]) => { onScreen = entry.isIntersecting; if (onScreen && stale) requestDraw(); }).observe(canvas);
  setView(view);
  const start = location.hash.slice(1);
  select(data.scenarios.some(s => s.slug === start) ? start : "bend-b-clean", !reduce.matches);
  reduce.addEventListener("change", ({ matches }) => {
    if (matches) { setPlaying(false); setView("overhead"); }
  });
}
main().catch(err => { $("lab-status").textContent = `The replay could not load: ${err}. The study counts below do not need it.`; });
