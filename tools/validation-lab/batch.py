#!/usr/bin/env python3
"""Headless batch replay of the real RydAR warning engine, sharded, resumable and fail-closed.

  batch.py plan     RUN --ref BIN --cand BIN [--geometries 10000] [--shard-size 1000] [--seed 1]
                        [--source synthetic | --source curves-sqlite --store-sqlite F --candidates F]
  batch.py run      RUN [--workers N] [--limit-shards K] [--quarantine-corrupt] [--keep-raw]
  batch.py verify   RUN                       # every receipt; exit 1 on any corrupt, failed or missing shard
  batch.py report   RUN --out aggregate.json  # public aggregate: counts only, no coordinates or record IDs
  batch.py capacity INVENTORY.jsonl --floor 50 [--seed 1] [--out selection.json]

The design is ordinal: episode o (0 <= o < geometries * 100) is geometry o // 100, direction, speed and regime from
o % 100 (2 directions x 5 speeds x 10 regimes). Its seed is sha256(seed | o), so an episode is the same bytes no matter
which shard, worker or run makes it. Shard k is ordinals [k * shard_size, (k + 1) * shard_size).

Each shard runs both pinned native harness binaries (tools/validation-lab/harness, built by build_arm.sh from clean
source trees). One harness process per arm per shard opens the curve store once, read-only, and gives every episode a
fresh TripEngine and PassLog. The shard is sealed only if both outputs hold exactly the expected episodes (no missing,
extra, duplicate or malformed records); the receipt then records counts, canonical sorted output hashes and its own
sha256, and is written atomically. Parity (reference vs candidate) is measured; warning accuracy is not, because these
episodes carry no independent labels.
"""
import argparse, hashlib, json, math, os, random, shutil, sqlite3, subprocess, sys, tempfile, time
from concurrent.futures import ThreadPoolExecutor

SCHEMA = "rydar-validation-lab/batch-v1"
DIRECTIONS = ["forward", "reverse"]
SPEEDS = [12.0, 16.0, 20.0, 24.0, 28.0]
REGIMES = ["clean", "gauss3", "gauss6", "drift", "heading", "dropout", "drift_dropout", "speed_jitter", "sparse2s", "time_jitter"]
PER_GEOMETRY = len(DIRECTIONS) * len(SPEEDS) * len(REGIMES)   # 100
M_LAT = 111_320.0
FT = 0.3048
RUNUP_M, EXIT_M = 650.0, 220.0
SAMPLES_K = 8
LEAD_BINS = [0, 50, 100, 150, 200, 300, 450, 1e9]
CURVES_DDL = """CREATE TABLE curves (
  id TEXT PRIMARY KEY, county TEXT NOT NULL, road_name TEXT, surface TEXT NOT NULL, radius_ft REAL NOT NULL,
  deflection_deg REAL, length_m REAL, rd_class TEXT, rd_design TEXT, turn_dir TEXT,
  closed_loop INTEGER NOT NULL DEFAULT 0, quality_flags TEXT NOT NULL DEFAULT '', osm_maxspeed TEXT,
  lat REAL NOT NULL, lon REAL NOT NULL, min_lat REAL NOT NULL, max_lat REAL NOT NULL,
  min_lon REAL NOT NULL, max_lon REAL NOT NULL, coordinates_json TEXT NOT NULL);
CREATE INDEX curves_bbox ON curves (min_lat, max_lat, min_lon, max_lon);"""


class Blocker(SystemExit):
    def __init__(self, msg):
        super().__init__("BLOCKER: " + msg)


# ---------- hashing and atomic files ----------
def sha_bytes(b):
    return hashlib.sha256(b).hexdigest()


def sha_file(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def jload(path):
    with open(path) as f:
        return json.load(f)


def canon(obj):
    return json.dumps(obj, sort_keys=True, separators=(",", ":"))


def h64(*parts):
    return int.from_bytes(hashlib.sha256("|".join(map(str, parts)).encode()).digest()[:8], "big")


def write_atomic(path, text):
    tmp = f"{path}.tmp-{os.getpid()}"
    with open(tmp, "w") as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)
    fd = os.open(os.path.dirname(path) or ".", os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def sealed_receipt(body):
    body = dict(body)
    body.pop("receipt_sha256", None)
    body["receipt_sha256"] = sha_bytes(canon(body).encode())
    return body


def check_receipt(r):
    body = dict(r)
    claimed = body.pop("receipt_sha256", None)
    return claimed is not None and claimed == sha_bytes(canon(body).encode())


# ---------- geometry ----------
def to_ll(x, y, a):
    return (a[0] + y / M_LAT, a[1] + x / (M_LAT * math.cos(math.radians(a[0]))))


def to_xy(lat, lon, a):
    return ((lon - a[1]) * M_LAT * math.cos(math.radians(a[0])), (lat - a[0]) * M_LAT)


def synthetic_geometry(seed, g):
    """Invented bend g: radius 60-1200 ft (log-uniform), deflection 40-140 degrees, left or right, starting north at
    its own anchor on a 0.05-degree grid in the open South Pacific (about 5.5 km apart, beyond the engine's search)."""
    r = random.Random(h64(seed, "geometry", g))
    radius_ft = round(math.exp(r.uniform(math.log(60), math.log(1200))), 1)
    defl = round(r.uniform(40, 140), 1)
    turn = r.choice(["L", "R"])
    anchor = (-40.0 + (g // 100) * 0.05, -130.0 + (g % 100) * 0.05)
    rad = radius_ft * FT
    n = max(12, int(math.radians(defl) * rad / 2))
    sign = 1 if turn == "R" else -1
    xy = [(sign * (rad - rad * math.cos(math.radians(defl) * k / n)), rad * math.sin(math.radians(defl) * k / n)) for k in range(n + 1)]
    return {"key": f"SYN-{g:05d}", "radius_ft": radius_ft, "deflection_deg": defl, "turn": turn, "anchor": anchor,
            "line": [to_ll(x, y, anchor) for x, y in xy]}


def build_synthetic_store(path, seed, n):
    if os.path.exists(path):
        os.remove(path)
    con = sqlite3.connect(path)
    con.executescript(CURVES_DDL)
    for g in range(n):
        geo = synthetic_geometry(seed, g)
        lats, lons = [p[0] for p in geo["line"]], [p[1] for p in geo["line"]]
        con.execute("INSERT INTO curves VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)", (
            geo["key"], "SYN", "Synthetic bend", "paved", geo["radius_ft"], geo["deflection_deg"], None, "Local",
            "Single Carriageway", geo["turn"], 0, "", None, sum(lats) / len(lats), sum(lons) / len(lons),
            min(lats), max(lats), min(lons), max(lons), json.dumps([[round(lo, 7), round(la, 7)] for la, lo in geo["line"]])))
    con.commit()
    con.close()


class Geometries:
    """Geometry g as a lat/lon polyline. Synthetic: generated. curves-sqlite: the curve rows named in a private
    candidates file, in sha256(seed | key) order; the run never copies them anywhere public."""

    def __init__(self, cfg):
        self.cfg = cfg
        self.order = None
        if cfg["source"] == "curves-sqlite":
            with open(cfg["candidates"]) as f:
                keys = [k.strip() for k in f if k.strip()]
            self.order = sorted(set(keys), key=lambda k: hashlib.sha256(f"{cfg['seed']}|{k}".encode()).hexdigest())
            self.con = sqlite3.connect(f"file:{cfg['store_files'][0]}?mode=ro", uri=True)

    def get(self, g):
        if self.order is None:
            return synthetic_geometry(self.cfg["seed"], g)
        row = self.con.execute("select coordinates_json from curves where id = ?", (self.order[g],)).fetchone()
        if not row:
            raise Blocker(f"candidate {g} not in the store")
        line = [(la, lo) for lo, la in json.loads(row[0])]
        return {"key": self.order[g], "line": line, "anchor": line[0]}


# ---------- episodes ----------
def decode(o):
    g, r = divmod(o, PER_GEOMETRY)
    return g, DIRECTIONS[r // 50], SPEEDS[(r // 10) % 5], REGIMES[r % 10]


def drive_path(line_ll, anchor, reverse):
    xy = [to_xy(la, lo, anchor) for la, lo in line_ll]
    (x0, y0), (x1, y1) = xy[0], xy[1]
    d0 = math.hypot(x1 - x0, y1 - y0) or 1
    (xa, ya), (xb, yb) = xy[-2], xy[-1]
    d1 = math.hypot(xb - xa, yb - ya) or 1
    path = [(x0 - (x1 - x0) / d0 * RUNUP_M, y0 - (y1 - y0) / d0 * RUNUP_M)] + xy + [(xb + (xb - xa) / d1 * EXIT_M, yb + (yb - ya) / d1 * EXIT_M)]
    if reverse:   # the far side of the bend gets the long approach too
        path = list(reversed(path))
    return path


def episode(seed, o, geo):
    """Fixes [lat, lon, speed, course, t] the engines get, plus the noise-free relative XY and distance to entry."""
    g, direction, speed, regime = decode(o)
    rng = random.Random(h64(seed, "episode", o))
    path = drive_path(geo["line"], geo["anchor"], direction == "reverse")
    cum = [0.0]
    for (ax, ay), (bx, by) in zip(path, path[1:]):
        cum.append(cum[-1] + math.hypot(bx - ax, by - ay))
    entry = cum[1]
    fixes, truth, to_entry = [], [], []
    s = t = 0.0
    seg = 0
    ex = ey = hd = 0.0
    gap = 0
    step = 2.0 if regime == "sparse2s" else 1.0
    while s <= cum[-1]:
        while seg < len(path) - 2 and cum[seg + 1] < s:
            seg += 1
        (ax, ay), (bx, by) = path[seg], path[seg + 1]
        f = (s - cum[seg]) / max(cum[seg + 1] - cum[seg], 1e-9)
        tx, ty = ax + (bx - ax) * f, ay + (by - ay) * f
        course = (math.degrees(math.atan2(bx - ax, by - ay)) + 360) % 360
        x, y, v, tt, keep = tx, ty, speed, t, True
        if regime == "gauss3":
            x += max(-8, min(8, rng.gauss(0, 3))); y += max(-8, min(8, rng.gauss(0, 3)))
        elif regime == "gauss6":
            x += max(-15, min(15, rng.gauss(0, 6))); y += max(-15, min(15, rng.gauss(0, 6)))
        elif regime in ("drift", "drift_dropout"):
            ex = 0.95 * ex + rng.gauss(0, 1.56); ey = 0.95 * ey + rng.gauss(0, 1.56); hd = 0.7 * hd + rng.gauss(0, 7.1)
            x += ex; y += ey; course = (course + hd) % 360
        elif regime == "heading":
            course = (course + rng.gauss(0, 15)) % 360
        elif regime == "speed_jitter":
            v = max(0.5, speed * (1 + rng.gauss(0, 0.1)))
        elif regime == "time_jitter":
            tt = t + rng.uniform(-0.3, 0.3)
        if regime in ("dropout", "drift_dropout"):
            if gap > 0:
                gap -= 1; keep = False
            elif rng.random() < 0.06:
                gap = rng.randint(1, 5) - 1; keep = False
        if keep:
            lat, lon = to_ll(x, y, geo["anchor"])
            fixes.append([round(lat, 9), round(lon, 9), round(v, 3), round(course, 3), round(tt, 3)])
            truth.append((tx - path[0][0], ty - path[0][1]))
            to_entry.append(entry - s)
        s += speed * step
        t += step
    return fixes, truth, to_entry


# ---------- shard compare (canonical, sorted) ----------
def read_arm(path, expected):
    """id -> canonical record, plus counts of missing, extra, duplicate and malformed records."""
    recs, c = {}, {"missing": 0, "extra": 0, "duplicate": 0, "malformed": 0}
    with open(path) as f:
        for line in f:
            if not line.strip():
                continue
            try:
                r = json.loads(line)
                rid = r["id"]
            except (ValueError, KeyError, TypeError):
                c["malformed"] += 1
                continue
            if rid not in expected:
                c["extra"] += 1
            elif rid in recs:
                c["duplicate"] += 1
            else:
                recs[rid] = canon(r)
    c["missing"] = len(expected) - len(recs)
    return recs, c


def compare(ids, ref_path, cand_path):
    expected = set(ids)
    ref, rc = read_arm(ref_path, expected)
    cand, cc = read_arm(cand_path, expected)
    h = {"ref": hashlib.sha256(), "cand": hashlib.sha256()}
    mismatch, first = 0, None
    for i in sorted(expected):
        for arm, d in (("ref", ref), ("cand", cand)):
            h[arm].update((d.get(i, "<missing>") + "\n").encode())
        if i in ref and i in cand and ref[i] != cand[i]:
            mismatch += 1
            if first is None:
                first = i
    return {"ref": rc, "cand": cc, "parity_mismatch": mismatch, "ref_canonical_sha256": h["ref"].hexdigest(),
            "cand_canonical_sha256": h["cand"].hexdigest()}, ref, first


# ---------- config ----------
def run_paths(run):
    return {"config": os.path.join(run, "config.json"), "receipts": os.path.join(run, "receipts"),
            "scratch": os.path.join(run, "scratch"), "private": os.path.join(run, "private")}


def swift_version():
    try:
        return subprocess.run(["swift", "--version"], capture_output=True, text=True, timeout=60).stdout.splitlines()[0]
    except Exception:
        return "unknown"


def cmd_plan(a):
    P = run_paths(a.run)
    if os.path.exists(P["config"]):
        raise Blocker(f"{P['config']} exists; a frozen plan is never rewritten")
    for p in (P["receipts"], P["scratch"], P["private"]):
        os.makedirs(p, exist_ok=True)
    if a.source == "synthetic":
        store = os.path.join(P["private"], "synthetic-curves.sqlite")
        build_synthetic_store(store, a.seed, a.geometries)
        store_args, store_files, public_samples = ["--store", "sqlite", "--sqlite", store], [store], True
        geo_hash = sha_bytes(canon([synthetic_geometry(a.seed, g) for g in range(a.geometries)]).encode())
    else:
        with open(a.candidates) as f:
            keys = sorted({k.strip() for k in f if k.strip()})
        if len(keys) < a.geometries:
            raise Blocker(f"{len(keys)} candidate geometries for {a.geometries} requested; run `capacity` and add candidates")
        store_files = [os.path.abspath(a.store_sqlite)] + [os.path.abspath(f) for f in (a.rydu, a.outline) if f]
        store_args = (["--store", "ship", "--sqlite", store_files[0], "--rydu", store_files[1], "--outline", store_files[2]]
                      if a.rydu else ["--store", "sqlite", "--sqlite", store_files[0]])
        geo_hash = sha_bytes("\n".join(keys).encode())
        public_samples = False   # traces of real curves are never sampled: no rights are declared or implied
    episodes = a.geometries * PER_GEOMETRY
    cfg = {
        "schema": SCHEMA, "created_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "seed": a.seed,
        "source": a.source, "candidates": os.path.abspath(a.candidates) if a.candidates else None,
        "geometries": a.geometries, "geometry_sha256": geo_hash, "episodes": episodes, "shard_size": a.shard_size,
        "shards": math.ceil(episodes / a.shard_size),
        "design": {"directions": DIRECTIONS, "speeds_mps": SPEEDS, "regimes": REGIMES, "per_geometry": PER_GEOMETRY},
        "arms": {arm: {"binary": os.path.abspath(b), "binary_sha256": sha_file(b), "source_commit": c}
                 for arm, b, c in (("ref", a.ref, a.ref_commit), ("cand", a.cand, a.cand_commit))},
        "store_args": store_args, "store_files": store_files, "store_sha256": [sha_file(f) for f in store_files],
        "toolchain": swift_version(), "public_samples": public_samples,
        "labels": "none: parity only, no independent warning labels",
    }
    cfg["config_sha256"] = sha_bytes(canon(cfg).encode())
    write_atomic(P["config"], json.dumps(cfg, indent=1, sort_keys=True) + "\n")
    print(json.dumps({"config_sha256": cfg["config_sha256"], "episodes": episodes, "shards": cfg["shards"]}))


def load_config(run, check_inputs=True):
    cfg = jload(run_paths(run)["config"])
    body = {k: v for k, v in cfg.items() if k != "config_sha256"}
    if sha_bytes(canon(body).encode()) != cfg["config_sha256"]:
        raise Blocker("config.json does not match its frozen sha256")
    if check_inputs:
        for arm, x in cfg["arms"].items():
            if sha_file(x["binary"]) != x["binary_sha256"]:
                raise Blocker(f"{arm} harness binary changed since the plan was frozen")
        for f, s in zip(cfg["store_files"], cfg["store_sha256"]):
            if sha_file(f) != s:
                raise Blocker(f"store file {f} changed since the plan was frozen")
    return cfg


# ---------- shards ----------
def receipt_path(run, k):
    return os.path.join(run_paths(run)["receipts"], f"shard-{k:06d}.json")


def shard_state(run, cfg, k):
    p = receipt_path(run, k)
    if not os.path.exists(p):
        return "missing", None
    try:
        r = jload(p)
    except ValueError:
        return "corrupt", None
    if not check_receipt(r) or r.get("config_sha256") != cfg["config_sha256"] or r.get("shard") != k:
        return "corrupt", r
    return ("sealed" if r.get("sealed") else "failed"), r


def run_harness(binary, cfg, episodes, out, scratch):
    t0 = time.time()
    with open(out + ".stderr", "w") as log:
        p = subprocess.Popen([binary] + cfg["store_args"] + ["--episodes", episodes, "--out", out, "--scratch", scratch,
                                                             "--progress", "1000000"], stdout=subprocess.DEVNULL, stderr=log)
        # ru_maxrss of a forked child can include the parent's pages, so the harness's own peak comes from VmHWM
        hwm_kb = 0
        while True:
            try:
                with open(f"/proc/{p.pid}/status") as st:
                    hwm_kb = max(hwm_kb, next((int(x.split()[1]) for x in st if x.startswith("VmHWM:")), 0))
            except OSError:
                pass
            pid, status, ru = os.wait4(p.pid, os.WNOHANG)
            if pid:
                break
            time.sleep(0.05)
    p.returncode = code = os.waitstatus_to_exitcode(status)
    with open(out + ".stderr", errors="replace") as f:
        err = f.read()[-400:]
    return {"exit": code, "wall_s": round(time.time() - t0, 3), "cpu_s": round(ru.ru_utime + ru.ru_stime, 3),
            "peak_rss_mb": round(hwm_kb / 1024, 1), "stderr_tail": err if code else ""}


def process_shard(run, cfg, k, keep_raw=False, mutate=None):
    lo, hi = k * cfg["shard_size"], min(cfg["episodes"], (k + 1) * cfg["shard_size"])
    sd = os.path.join(run_paths(run)["scratch"], f"shard-{k:06d}")
    shutil.rmtree(sd, ignore_errors=True)        # never trust leftovers of an unsealed shard
    os.makedirs(sd)
    geos, ids, meta, cache = Geometries(cfg), [], {}, {}
    t0 = time.time()
    with open(os.path.join(sd, "episodes.jsonl"), "w") as f:
        for o in range(lo, hi):
            g = o // PER_GEOMETRY
            if g not in cache:
                cache.clear(); cache[g] = geos.get(g)
            fixes, truth, to_entry = episode(cfg["seed"], o, cache[g])
            rid = f"e{o:09d}"
            ids.append(rid)
            meta[rid] = (truth, to_entry)
            f.write(canon({"id": rid, "fixes": fixes}) + "\n")
    gen_s = time.time() - t0
    ep = os.path.join(sd, "episodes.jsonl")
    tmp_scr = os.path.join(tempfile.gettempdir() if not os.path.isdir("/dev/shm") else "/dev/shm", f"rydar-batch-{os.getpid()}-{k}")
    arms = {}
    for arm in ("ref", "cand"):
        out = os.path.join(sd, f"{arm}.jsonl")
        arms[arm] = run_harness(cfg["arms"][arm]["binary"], cfg, ep, out, tmp_scr)
        shutil.rmtree(tmp_scr, ignore_errors=True)
    if mutate:
        mutate(sd)
    cmp, ref, first = compare(ids, os.path.join(sd, "ref.jsonl"), os.path.join(sd, "cand.jsonl"))
    errors = sum(cmp["ref"].values()) + sum(cmp["cand"].values()) + sum(a["exit"] != 0 for a in arms.values())
    # descriptive engine behaviour from the reference arm (not accuracy: there are no independent labels)
    agg = {"episodes": hi - lo, "fixes": 0, "cues": 0, "episodes_with_cue": 0, "first_cue_lead_m_bins": [0] * (len(LEAD_BINS) - 1),
           "first_cue_after_entry": 0, "by_regime_with_cue": {r: 0 for r in REGIMES}}
    samples = []
    for rid in ids:
        if rid not in ref:
            continue
        r = json.loads(ref[rid])
        truth, to_entry = meta[rid]
        agg["fixes"] += r["n"]
        agg["cues"] += len(r["cues"])
        if r["cues"]:
            agg["episodes_with_cue"] += 1
            agg["by_regime_with_cue"][decode(int(rid[1:]))[3]] += 1
            lead = to_entry[r["cues"][0]["fix"]]
            if lead < 0:
                agg["first_cue_after_entry"] += 1
            else:
                agg["first_cue_lead_m_bins"][next(i for i in range(len(LEAD_BINS) - 1) if lead < LEAD_BINS[i + 1])] += 1
        if cfg["public_samples"] and cfg["source"] == "synthetic":
            key = hashlib.sha256(f"{cfg['seed']}|sample|{rid}".encode()).hexdigest()
            g, d, v, reg = decode(int(rid[1:]))
            samples.append({"rank": key, "direction": d, "speed_mps": v, "regime": reg,
                            "true_xy": [[round(x, 1), round(y, 1)] for x, y in truth],
                            "cues": [{"fix": c["fix"], "line": c["line"], "m_to_entry": round(to_entry[c["fix"]], 1)} for c in r["cues"]]})
    samples = sorted(samples, key=lambda s: s["rank"])[:SAMPLES_K]
    sealed = errors == 0
    body = {"schema": SCHEMA, "config_sha256": cfg["config_sha256"], "shard": k, "ordinals": [lo, hi], "sealed": sealed,
            "episodes_sha256": sha_file(ep), "compare": cmp, "arms": arms, "generate_s": round(gen_s, 3),
            "aggregate": agg, "samples": samples, "finished_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}
    if first is not None:   # the record name stays in the private scratch notes, not the receipt
        with open(os.path.join(run_paths(run)["private"], f"shard-{k:06d}.first-mismatch.txt"), "w") as f:
            f.write(first + "\n")
    write_atomic(receipt_path(run, k), json.dumps(sealed_receipt(body), sort_keys=True) + "\n")
    if not keep_raw and sealed:
        shutil.rmtree(sd, ignore_errors=True)
    return sealed


def cmd_run(a, mutate=None):
    cfg = load_config(a.run)
    P = run_paths(a.run)
    for f in os.listdir(P["receipts"]):        # half-written receipts from an interrupted run
        if ".tmp-" in f:
            os.remove(os.path.join(P["receipts"], f))
    todo, corrupt = [], []
    for k in range(cfg["shards"]):
        st, _ = shard_state(a.run, cfg, k)
        if st == "corrupt":
            corrupt.append(k)
        elif st != "sealed":
            todo.append(k)
    if corrupt:
        if not a.quarantine_corrupt:
            raise Blocker(f"{len(corrupt)} corrupt receipt(s), first shard {corrupt[0]}; inspect, or rerun with --quarantine-corrupt")
        q = os.path.join(P["receipts"], "quarantine")
        os.makedirs(q, exist_ok=True)
        for k in corrupt:
            os.replace(receipt_path(a.run, k), os.path.join(q, f"shard-{k:06d}.{int(time.time())}.json"))
        todo = sorted(todo + corrupt)
    if a.limit_shards:
        todo = todo[: a.limit_shards]
    t0 = time.time()
    with ThreadPoolExecutor(max_workers=a.workers) as pool:
        ok = list(pool.map(lambda k: process_shard(a.run, cfg, k, a.keep_raw, mutate), todo))
    print(json.dumps({"ran": len(todo), "sealed": sum(ok), "failed": len(ok) - sum(ok), "wall_s": round(time.time() - t0, 2),
                      "workers": a.workers}))
    return 0 if all(ok) else 1


def collect(run):
    """Stream receipts in shard order; return (cfg, aggregate, problems)."""
    cfg = load_config(run, check_inputs=False)
    tot = {"episodes": 0, "fixes": 0, "cues": 0, "episodes_with_cue": 0, "first_cue_lead_m_bins": [0] * (len(LEAD_BINS) - 1),
           "first_cue_after_entry": 0, "by_regime_with_cue": {r: 0 for r in REGIMES}}
    integrity = {k: 0 for k in ("missing", "extra", "duplicate", "malformed")}
    parity = {"identical": 0, "mismatch": 0}
    states = {"sealed": 0, "failed": 0, "corrupt": 0, "missing": 0}
    chain, samples, wall, cpu, rss = hashlib.sha256(), [], 0.0, 0.0, 0.0
    for k in range(cfg["shards"]):
        st, r = shard_state(run, cfg, k)
        states[st] += 1
        if st not in ("sealed", "failed"):
            continue
        chain.update((r["receipt_sha256"] + "\n").encode())
        for arm in ("ref", "cand"):
            for c, n in r["compare"][arm].items():
                integrity[c] += n
            wall += r["arms"][arm]["wall_s"]; cpu += r["arms"][arm]["cpu_s"]; rss = max(rss, r["arms"][arm]["peak_rss_mb"])
        if st != "sealed":
            continue
        a = r["aggregate"]
        parity["mismatch"] += r["compare"]["parity_mismatch"]
        parity["identical"] += a["episodes"] - r["compare"]["parity_mismatch"]
        for key in ("episodes", "fixes", "cues", "episodes_with_cue", "first_cue_after_entry"):
            tot[key] += a[key]
        tot["first_cue_lead_m_bins"] = [x + y for x, y in zip(tot["first_cue_lead_m_bins"], a["first_cue_lead_m_bins"])]
        for reg, n in a["by_regime_with_cue"].items():
            tot["by_regime_with_cue"][reg] += n
        samples = sorted(samples + r["samples"], key=lambda s: s["rank"])[:SAMPLES_K]   # bottom-K merges exactly
    problems = states["failed"] + states["corrupt"] + states["missing"] + sum(integrity.values())
    out = {
        "schema": SCHEMA + "/aggregate", "config_sha256": cfg["config_sha256"], "seed": cfg["seed"], "source": cfg["source"],
        "arms": {k: {"source_commit": v["source_commit"], "binary_sha256": v["binary_sha256"]} for k, v in cfg["arms"].items()},
        "store_sha256": cfg["store_sha256"], "toolchain": cfg["toolchain"], "geometry_sha256": cfg["geometry_sha256"],
        "planned": {"geometries": cfg["geometries"], "episodes": cfg["episodes"], "shards": cfg["shards"]},
        "completed": {"shards_sealed": states["sealed"], "episodes": tot["episodes"],
                      "distinct_geometries": tot["episodes"] // PER_GEOMETRY if cfg["shard_size"] % PER_GEOMETRY == 0 else None},
        "complete": states["sealed"] == cfg["shards"],
        "shard_states": states, "integrity": integrity, "parity": parity,
        "warning_accuracy": "not measured: these episodes carry no independent warning labels",
        "engine_behaviour_ref_arm": tot,
        "throughput": {"harness_wall_s_sum": round(wall, 2), "harness_cpu_s_sum": round(cpu, 2), "peak_rss_mb_max": rss,
                       "fixes_per_harness_s": round(2 * tot["fixes"] / wall, 1) if wall else None},
        "receipts_chain_sha256": chain.hexdigest(),
    }
    if cfg["public_samples"] and cfg["source"] == "synthetic":
        out["samples_bottom_k"] = [{k: v for k, v in s.items() if k != "rank"} for s in samples]
    return cfg, out, problems


def cmd_verify(a):
    _, out, problems = collect(a.run)
    print(json.dumps({k: out[k] for k in ("complete", "shard_states", "integrity", "parity", "receipts_chain_sha256")}))
    return 0 if problems == 0 and out["parity"]["mismatch"] == 0 and out["complete"] else 1


def cmd_report(a):
    _, out, problems = collect(a.run)
    write_atomic(os.path.abspath(a.out), json.dumps(out, indent=1, sort_keys=True) + "\n")
    print(json.dumps({"complete": out["complete"], "episodes": out["completed"]["episodes"], "problems": problems}))
    return 0


def cmd_capacity(a):
    """Fail-closed sample capacity. Inventory lines: {"stratum", "key", "eligible", "prior"}. A stratum passes only if its
    prior selection plus eligible extras reach the floor; extras are taken in sha256(seed | key) order."""
    strata = {}
    with open(a.inventory) as f:
        for line in f:
            if line.strip():
                r = json.loads(line)
                strata.setdefault(r["stratum"], []).append(r)
    report, ok = {}, True
    for s in sorted(strata):
        rows = strata[s]
        prior = sorted({r["key"] for r in rows if r.get("prior") and r.get("eligible")})
        pool = sorted({r["key"] for r in rows if r.get("eligible") and not r.get("prior")} - set(prior),
                      key=lambda k: hashlib.sha256(f"{a.seed}|{k}".encode()).hexdigest())
        need = max(0, a.floor - len(prior))
        extra = pool[:need]
        passed = len(prior) + len(extra) >= a.floor
        ok &= passed
        report[s] = {"floor": a.floor, "prior": len(prior), "eligible_extra_available": len(pool), "extra_taken": len(extra),
                     "selected": len(prior) + len(extra), "pass": passed, "shortfall": max(0, a.floor - len(prior) - len(extra)),
                     "extra_keys": extra}
    if a.out:
        write_atomic(os.path.abspath(a.out), json.dumps(report, indent=1, sort_keys=True) + "\n")
    print(json.dumps({s: {k: v for k, v in r.items() if k != "extra_keys"} for s, r in report.items()}))
    return 0 if ok else 1


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("plan"); p.add_argument("run")
    p.add_argument("--ref", required=True); p.add_argument("--cand", required=True)
    p.add_argument("--ref-commit", default="a9086bf556146c132175d6be822bd8a03828044c")
    p.add_argument("--cand-commit", default="298a5075c07bbf8537f087c65cc6a74dc869bfe5")
    p.add_argument("--geometries", type=int, default=10000); p.add_argument("--shard-size", type=int, default=1000)
    p.add_argument("--seed", type=int, default=1); p.add_argument("--source", choices=["synthetic", "curves-sqlite"], default="synthetic")
    p.add_argument("--store-sqlite"); p.add_argument("--rydu"); p.add_argument("--outline"); p.add_argument("--candidates")
    p = sub.add_parser("run"); p.add_argument("run"); p.add_argument("--workers", type=int, default=os.cpu_count() or 1)
    p.add_argument("--limit-shards", type=int, default=0); p.add_argument("--quarantine-corrupt", action="store_true")
    p.add_argument("--keep-raw", action="store_true")
    p = sub.add_parser("verify"); p.add_argument("run")
    p = sub.add_parser("report"); p.add_argument("run"); p.add_argument("--out", required=True)
    p = sub.add_parser("capacity"); p.add_argument("inventory"); p.add_argument("--floor", type=int, required=True)
    p.add_argument("--seed", type=int, default=1); p.add_argument("--out")
    a = ap.parse_args(argv)
    if a.cmd == "plan" and a.source == "curves-sqlite" and not (a.store_sqlite and a.candidates):
        ap.error("--source curves-sqlite needs --store-sqlite and --candidates")
    if a.cmd == "plan" and a.shard_size % PER_GEOMETRY:
        ap.error(f"--shard-size must be a multiple of {PER_GEOMETRY} so a shard holds whole geometries")
    return {"plan": cmd_plan, "run": cmd_run, "verify": cmd_verify, "report": cmd_report, "capacity": cmd_capacity}[a.cmd](a) or 0


if __name__ == "__main__":
    sys.exit(main())
