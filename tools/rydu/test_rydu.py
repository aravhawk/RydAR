import json
import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "compact"))
import export_records  # noqa: E402
import rydc  # noqa: E402

SCHEMA = """
CREATE TABLE curves (id TEXT PRIMARY KEY, county TEXT NOT NULL, road_name TEXT, surface TEXT NOT NULL, radius_ft REAL NOT NULL,
  deflection_deg REAL, length_m REAL, rd_class TEXT, rd_design TEXT, turn_dir TEXT, closed_loop INTEGER NOT NULL DEFAULT 0,
  quality_flags TEXT NOT NULL DEFAULT '', osm_maxspeed TEXT, lat REAL NOT NULL, lon REAL NOT NULL, min_lat REAL NOT NULL,
  max_lat REAL NOT NULL, min_lon REAL NOT NULL, max_lon REAL NOT NULL, coordinates_json TEXT NOT NULL);
CREATE TABLE curve_extra (id TEXT PRIMARY KEY, state TEXT NOT NULL, county_fips TEXT NOT NULL, osm_way_id INTEGER,
  highway TEXT NOT NULL, surface_source TEXT, sharpest_deg REAL);
"""

LINE = [[-94.12345, 36.12345], [-94.12341, 36.12348], [-94.12336, 36.12351], [-94.12331, 36.12353]]


def make_records(path: Path, rows):
    connection = sqlite3.connect(path)
    connection.executescript(SCHEMA)
    for i, row in enumerate(rows):
        cid = row.get("id", f"AR-15-{i}-{i + 7}")
        coords = row.get("coords", LINE)
        connection.execute(
            "INSERT INTO curves VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
            (cid, row.get("county", "Benton"), row.get("name", "Old Wire Rd"), row.get("surface", "paved"), row.get("radius", 200.0),
             row.get("defl", 41.4), 30.0, row.get("cls", "tertiary"), row.get("design", "Single Carriageway"), "L",
             row.get("closed", 0), row.get("flags", ""), "", coords[-1][1], coords[-1][0], 0, 0, 0, 0, json.dumps(coords)))
        connection.execute("INSERT INTO curve_extra VALUES (?,?,?,?,?,?,?)", (cid, "AR", row.get("fips", "05007"), 1, "tertiary", "tag", 1.0))
    connection.commit()
    connection.close()


class ExportTests(unittest.TestCase):
    def export(self, rows):
        with tempfile.TemporaryDirectory() as tmp:
            records = Path(tmp) / "AR.sqlite"
            out = Path(tmp) / "AR.tsv"
            make_records(records, rows)
            stats = export_records.export(records, out)
            return stats, out.read_text(encoding="utf-8").splitlines()

    def test_keeps_only_curves_the_app_can_warn_from(self):
        stats, lines = self.export([
            {}, {"radius": 40.0}, {"closed": 1}, {"flags": "sparse_vertices_gt25m"}, {"cls": "private road"}, {"cls": "motorway_link ramp"},
            {"design": "Ramp"},
        ])
        self.assertEqual(stats["kept"], 1)
        self.assertEqual(stats["dropped"], 6)
        self.assertEqual(lines[0], "RYDU-EXPORT 1")
        self.assertEqual(len(lines), 2)

    def test_line_fields_ids_and_exact_lattice(self):
        _, lines = self.export([{"id": "AR-15-77-1234", "fips": "05007", "name": "N Old Wire Rd", "surface": "unknown", "radius": 211.37}])
        fields = lines[1].split("\t")
        self.assertEqual(fields[:6], ["05007", "15", "1234", "77", "Benton", "N Old Wire Rd"])
        self.assertEqual(fields[6], "0")
        self.assertEqual(int(fields[7]), 21137)
        self.assertEqual(float(fields[10]), 211.37)
        numbers = [int(v) for v in fields[11].split()]
        self.assertEqual(numbers, [v for lon, lat in LINE for v in (round(lon * 1e5), round(lat * 1e5))])
        self.assertEqual(numbers[0], -9412345)

    def test_paved_bit_follows_the_app_surface_rule(self):
        for label, paved in (("paved", "1"), ("Asphalt", "1"), ("unpaved", "0"), ("gravel", "0"), ("", "0")):
            _, lines = self.export([{"surface": label}])
            self.assertEqual(lines[1].split("\t")[6], paved, label)

    def test_radius_code_keeps_every_spoken_output_and_flags_the_rare_exception(self):
        _, lines = self.export([{"radius": 385.498702524539}, {"radius": 150.0}])
        unfixable, normal = (l.split("\t") for l in lines[1:])
        self.assertEqual(unfixable[7], "0")
        self.assertEqual(float(unfixable[10]), 385.498702524539)
        self.assertEqual(normal[7], "15000")
        self.assertEqual(float(normal[10]), 150.0)
        for radius in (50.0, 83.333, 120.5, 299.99, 300.01, 599.999):
            code, exact = rydc.quantize_radius(radius)
            if exact:
                self.assertEqual(rydc.radius_signature(code * 0.01), rydc.radius_signature(radius))

    def test_road_names_with_tabs_and_backslashes_survive_the_line_format(self):
        _, lines = self.export([{"name": "WMA Road ID\t5102"}, {"name": "back\\slash\nline"}])
        fields = [l.split("\t") for l in lines[1:]]
        self.assertEqual(len(fields[0]), 12)
        self.assertEqual(fields[0][5], "WMA Road ID\\t5102")
        self.assertEqual(fields[1][5], "back\\\\slash\\nline")

    def test_off_lattice_coordinates_are_refused(self):
        with self.assertRaises(ValueError):
            self.export([{"coords": [[-94.123456, 36.12345], [-94.12341, 36.12348]]}])

    def test_single_vertex_curves_are_refused(self):
        with self.assertRaises(ValueError):
            self.export([{"coords": [[-94.12345, 36.12345]]}])

    def test_chain_column_groups_consecutive_curves(self):
        _, lines = self.export([{"id": "AR-15-9-1"}, {"id": "AR-15-9-2"}, {"id": "AR-15-10-3"}])
        self.assertEqual([l.split("\t")[3] for l in lines[1:]], ["9", "9", "10"])


if __name__ == "__main__":
    unittest.main()
