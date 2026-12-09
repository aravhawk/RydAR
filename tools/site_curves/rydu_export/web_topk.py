import gzip
import json
import subprocess

from prepare import ID, ROOT, compact, rydu


def main():
    out = ROOT / "out/topk/web"
    out.mkdir(parents=True, exist_ok=True)
    states = json.loads((ROOT / "out/counts.json").read_bytes())
    topk = json.loads((out.parent / "stats.json").read_bytes())
    chunks = {c["state"]: c for c in topk["chunks"]}
    index = {}
    for fips, state in sorted(states.items(), key=lambda item: item[1]["code"]):
        code = state["code"]
        with gzip.open(chunks[code]["path"], "rb") as f:
            rows = json.load(f)["features"]
        wanted = {row["properties"]["id"].encode() for row in rows}
        assert len(wanted) == chunks[code]["count"]
        if code != "AR":
            exact = {}
            for radius, feature, _ in rydu(ROOT / f"dump/{fips}.ndjson"):
                ident = ID.search(feature)[0][6:-1]
                if ident in wanted:
                    assert ident not in exact
                    exact[ident] = radius
            assert exact.keys() == wanted
        for row in rows:
            p = row["properties"]
            ident = p["id"]
            county = ident.split("-", 1)[0]
            radius = p["radius_ft"]
            if code == "AR":
                county = "05" + county
                for coord in row["geometry"]["coordinates"]:
                    for j, x in enumerate(coord):
                        coord[j] = round(x, 5)
            else:
                radius = exact[ident.encode()]
            assert len(county) == 5 and county.startswith(fips)
            row["properties"] = {"id": ident, "county": county, "radius_ft": radius,
                                 "deflection_deg": int(p["deflection_deg"]), "surface": p["surface"],
                                 "road": p["road"] or ""}
        path = out / f"{code}.json"
        path.write_bytes(compact({"type": "FeatureCollection", "features": rows}))
        gz = len(subprocess.check_output(["gzip", "-n", "-9", "-c", path]))
        index[code] = {"count": len(rows), "bytes_raw": path.stat().st_size, "bytes_gzip": gz}
        print(code, index[code], flush=True)
    assert len(index) == 51 and sum(x["count"] for x in index.values()) == topk["50"]["count"]
    (out / "index.json").write_bytes(compact(index))
    print("States", {key: sum(row[key] for row in index.values()) for key in ("count", "bytes_raw", "bytes_gzip")})
    for key in ("bytes_raw", "bytes_gzip"):
        biggest = max(index, key=lambda code: index[code][key])
        print("Biggest", key, biggest, index[biggest])


if __name__ == "__main__":
    main()
