import collections
import gzip
import heapq
import json
import subprocess

from prepare import END, GEOMETRY, ID, RADIUS, ROOT, START, SURFACE, arkansas, compact, rydu

OUT = ROOT / "out/topk"
KS = (25, 50, 100)
HEADER = b'{"type":"Feature","properties":{'


class Candidate:
    __slots__ = ("key", "line")

    def __init__(self, key, line):
        self.key = key
        self.line = line

    def __lt__(self, other):
        return self.key > other.key


def write_fc(pipe, rows):
    pipe.write(START)
    for i, row in enumerate(rows):
        if i:
            pipe.write(b",")
        pipe.write(row)
    pipe.write(END)


def gzip_fc(path, rows):
    with path.open("wb") as f:
        with subprocess.Popen(["gzip", "-n", "-9", "-c"], stdin=subprocess.PIPE, stdout=f) as gz:
            write_fc(gz.stdin, rows)
            gz.stdin.close()
            if gz.wait():
                raise RuntimeError("gzip failed")
    return path.stat().st_size


def tile_feature(row, fips):
    props, geom = row.rsplit(GEOMETRY, 1)
    return (HEADER + ID.search(props)[0] + b',"radius_ft":' + RADIUS.search(props)[1] + SURFACE.search(props)[0]
            + b',"county":"' + fips + b'"}' + GEOMETRY + geom + b"\n")


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    statedir = OUT / "state-k50"
    statedir.mkdir(exist_ok=True)
    states = {v["code"]: f for f, v in json.loads((ROOT / "out/counts.json").read_bytes()).items()}
    expected = json.loads((ROOT / "out/county-aggregates.json").read_bytes())["counties"]
    heaps = collections.defaultdict(list)
    limit = max(KS)
    for code, f in sorted(states.items()):
        source = arkansas({}) if code == "AR" else rydu(ROOT / "dump" / f"{f}.ndjson")
        for radius, feature, ar_fips in source:
            ident = ID.search(feature)
            fips = ar_fips.encode() if ar_fips else ident[1]
            h = heaps[fips]
            if len(h) >= limit and radius > h[0].key[0]:
                continue
            key = (radius, ident[0])
            if len(h) < limit:
                heapq.heappush(h, Candidate(key, feature))
            elif key < h[0].key:
                heapq.heapreplace(h, Candidate(key, feature))
        print(f"Ranked {code}", flush=True)
    assert {fips.decode(): len(h) for fips, h in heaps.items()} == {
        fips: min(limit, row[0]) for fips, row in expected.items()}
    ranked = {fips: sorted(h, key=lambda candidate: candidate.key) for fips, h in sorted(heaps.items())}
    stats, chunks = {}, []
    for k in KS:
        rows = [(fips, c.line) for fips, h in ranked.items() for c in h[:k]]
        assert len(rows) == sum(min(k, row[0]) for row in expected.values())
        with (OUT / f"us-k{k}-tiles.ndjson").open("wb") as f:
            for fips, row in rows:
                f.write(tile_feature(row, fips))
        gz = gzip_fc(OUT / f"us-k{k}.geojson.gz", (row for _, row in rows))
        stats[str(k)] = {"count": len(rows), "geojson_gz": gz}
        if k == 50:
            per_state = collections.defaultdict(list)
            for fips, row in rows:
                per_state[fips[:2].decode()].append(row)
            for code, fips in sorted(states.items()):
                count = len(per_state[fips])
                path = statedir / f"{code}.geojson.gz"
                size = gzip_fc(path, per_state[fips])
                with gzip.open(path, "rb") as f:
                    obj = json.load(f)
                assert obj["type"] == "FeatureCollection" and len(obj["features"]) == count
                chunks.append({"state": code, "path": str(path), "count": count, "bytes": size})
            assert sum(c["count"] for c in chunks) == len(rows)
        print(k, stats[str(k)], flush=True)
    stats["chunks"] = chunks
    (OUT / "stats.json").write_bytes(compact(stats))


if __name__ == "__main__":
    main()
