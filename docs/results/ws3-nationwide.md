# WS3 nationwide pipeline: measured results

Generated 2026-11-28T22:29:31Z by `python3 tools/osm/report.py`. Every number comes from the files named under each heading;
none is estimated. Machine-readable copy: `ws3-nationwide.json`.

## 1. Arkansas: OSM-derived curves vs Arkansas GIS Office curves

Reproduce: `python3 tools/osm/build_state.py AR && python3 tools/osm/validate_arkansas.py`. Match rule: at least 50% of a curve's length within 15 m of the other source's curves (EPSG:26915).
Both sources go through the same detector (`tools/build_curves.py` `build_chains` + `detect`, 600 ft threshold, 40 m window).
GIS side is the shipped `ios/RydAR/curves.sqlite`; OSM side is Geofabrik `arkansas-latest` (extract dated Sat, 28 Nov 2026 01:08:24 GMT).

### Headline

| comparison | GIS curves | OSM curves | GIS recalled by OSM | OSM confirmed by GIS |
|---|---|---|---|---|
| app-eligible GIS (154,823 the app warns from) vs all OSM curves | 154,823 | 244,655 | 61.58% | 39.53% |
| all GIS vs all OSM (no quality filter either side) | 168,357 | 244,655 | 61.63% | 42.92% |
| app-eligible both sides (same quality filter on OSM) | 154,823 | 77,144 | 26.96% | 53.74% |

"OSM confirmed by GIS" is a lower bound on OSM precision: the GIS layer is a county/municipal road inventory and has no forest tracks, many private roads, or newer subdivisions.

### Radius agreement on matched pairs (relative to the GIS radius)

| comparison | pairs | median abs diff ft | median abs diff % | within 10% | within 20% | median OSM/GIS ratio |
|---|---|---|---|---|---|---|
| app-eligible GIS vs all OSM | 95,340 | 13.79 | 9.49 | 51.68% | 75.46% | 0.9854 |
| all vs all | 103,766 | 13.92 | 9.6 | 51.33% | 75.14% | 0.9875 |
| app-eligible both sides | 41,735 | 8.09 | 5.73 | 65.68% | 85.83% | 0.9993 |

### Sensitivity of the recall number to the match rule (app-eligible GIS vs all OSM)

| rule | GIS recall % |
|---|---|
| buffer_10m_overlap_50pct | 60.0 |
| buffer_15m_overlap_50pct | 61.58 |
| buffer_30m_overlap_50pct | 64.48 |
| buffer_15m_overlap_25pct | 63.0 |
| buffer_15m_overlap_75pct | 58.83 |
| buffer_30m_overlap_25pct | 65.98 |

GIS curves under 300 ft: 65.01% recalled (n=129,873); under 150 ft: 68.73% (n=64,854).

### Missing in OSM (GIS curves with no OSM match), by road class and surface

| class_grp | n | matched | unmatched | match % |
|---|---|---|---|---|
| County | 81,663 | 49,553 | 32,110 | 60.68 |
| (blank) | 27,700 | 14,962 | 12,738 | 54.01 |
| Municipal | 24,461 | 18,760 | 5,701 | 76.69 |
| State | 7,836 | 5,696 | 2,140 | 72.69 |
| Federal | 6,732 | 3,762 | 2,970 | 55.88 |
| Local | 3,461 | 1,046 | 2,415 | 30.22 |
| Private | 1,495 | 664 | 831 | 44.41 |
| Public | 916 | 485 | 431 | 52.95 |
| Levee Road | 207 | 140 | 67 | 67.63 |
| Secondary | 125 | 92 | 33 | 73.6 |

| surface_grp | n | matched | unmatched | match % |
|---|---|---|---|---|
| unpaved | 70,660 | 41,098 | 29,562 | 58.16 |
| paved | 49,175 | 36,093 | 13,082 | 73.4 |
| unknown | 34,988 | 18,149 | 16,839 | 51.87 |

Why the 59,483 GIS curves are unmatched: osm_road_present_no_matching_curve 35,245, no_osm_road_within_15m 15,291, only_excluded_service_or_road_class_nearby 8,947.

### Extra in OSM (OSM curves with no GIS match), by OSM highway class and surface

| osm_class | n | matched | unmatched | match % |
|---|---|---|---|---|
| residential | 156,379 | 70,937 | 85,442 | 45.36 |
| track | 49,475 | 4,002 | 45,473 | 8.09 |
| unclassified | 18,951 | 8,921 | 10,030 | 47.07 |
| tertiary | 11,687 | 7,732 | 3,955 | 66.16 |
| secondary | 5,465 | 4,067 | 1,398 | 74.42 |
| primary | 886 | 601 | 285 | 67.83 |
| motorway_link | 827 | 200 | 627 | 24.18 |
| trunk | 300 | 156 | 144 | 52.0 |
| secondary_link | 223 | 47 | 176 | 21.08 |
| trunk_link | 219 | 10 | 209 | 4.57 |
| primary_link | 125 | 30 | 95 | 24.0 |
| tertiary_link | 61 | 8 | 53 | 13.11 |

| surface | n | matched | unmatched | match % |
|---|---|---|---|---|
| unknown | 151,590 | 67,795 | 83,795 | 44.72 |
| unpaved | 73,476 | 16,880 | 56,596 | 22.97 |
| paved | 19,589 | 12,041 | 7,548 | 61.47 |

OSM curves by quality flag (the app only warns from the clean ones):

| qf | n | matched | unmatched | match % |
|---|---|---|---|---|
| sparse_vertices_gt25m | 152,453 | 53,543 | 98,910 | 35.12 |
| (clean) | 77,144 | 41,455 | 35,689 | 53.74 |
| lt50ft_corner_or_hairpin;sparse_vertices_gt25m | 5,140 | 861 | 4,279 | 16.75 |
| lt50ft_corner_or_hairpin | 3,870 | 203 | 3,667 | 5.25 |
| closed_loop;sparse_vertices_gt25m | 1,596 | 123 | 1,473 | 7.71 |
| closed_loop;lt50ft_corner_or_hairpin | 1,081 | 52 | 1,029 | 4.81 |
| closed_loop | 1,031 | 149 | 882 | 14.45 |
| ramp_circle_connector | 839 | 206 | 633 | 24.55 |

### Surface agreement on matched pairs

OSM explicit surface tag vs GIS known surface: 93.4% agree (n=17,118).
Including class-inferred surface (paved for motorway to secondary, unpaved for tracks): 94.46% (n=22,845).

Matched pairs, GIS surface (rows) vs OSM surface (columns):

```
{
 "paved": {
  "paved": 9107,
  "unknown": 26174,
  "unpaved": 812
 },
 "unknown": {
  "paved": 2281,
  "unknown": 12521,
  "unpaved": 3347
 },
 "unpaved": {
  "paved": 453,
  "unknown": 28172,
  "unpaved": 12473
 }
}
```

### Examples (seeded; ids resolve in the two sqlite files)

```json
{
 "matched_acf_to_osm": [
  {
   "id": "103-122722-178767",
   "road_name": "Ouachita 11 Rd",
   "rd_class": "County",
   "surface": "paved",
   "radius_ft": 91.77244,
   "lat": 33.5801,
   "lon": -92.97063,
   "osm_radius_ft": 129.53344,
   "overlap": 0.57013
  },
  {
   "id": "105-124826-182913",
   "road_name": "Taylor Loop",
   "rd_class": "Municipal",
   "surface": "unpaved",
   "radius_ft": 69.39198,
   "lat": 34.99364,
   "lon": -92.64017,
   "osm_radius_ft": 69.30345,
   "overlap": 1.0
  },
  {
   "id": "007-6143-6777",
   "road_name": "Blue Jay Rd",
   "rd_class": "Municipal",
   "surface": "unpaved",
   "radius_ft": 67.9,
   "lat": 36.43398,
   "lon": -94.13434,
   "osm_radius_ft": 67.98863,
   "overlap": 1.0
  },
  {
   "id": "125-169943-232273",
   "road_name": "W Lake Dr",
   "rd_class": "County",
   "surface": "paved",
   "radius_ft": 96.4829,
   "lat": 34.71745,
   "lon": -92.64705,
   "osm_radius_ft": 70.01595,
   "overlap": 0.91316
  },
  {
   "id": "125-164538-223678",
   "road_name": "Jubileo Ln",
   "rd_class": "Municipal",
   "surface": "paved",
   "radius_ft": 126.84924,
   "lat": 34.64498,
   "lon": -92.92497,
   "osm_radius_ft": 71.82235,
   "overlap": 0.70971
  },
  {
   "id": "063-83163-115395",
   "road_name": "Dylan Dr",
   "rd_class": "Municipal",
   "surface": "paved",
   "radius_ft": 117.53754,
   "lat": 35.76212,
   "lon": -91.62498,
   "osm_radius_ft": 116.98015,
   "overlap": 1.0
  },
  {
   "id": "149-203452-284711",
   "road_name": "FS 254",
   "rd_class": "Local",
   "surface": "unknown",
   "radius_ft": 192.45157,
   "lat": 35.03309,
   "lon": -93.60074,
   "osm_radius_ft": 185.32075,
   "overlap": 1.0
  },
  {
   "id": "049-65939-84731",
   "road_name": "Catoosa Dr",
   "rd_class": "Municipal",
   "surface": "unpaved",
   "radius_ft": 283.61802,
   "lat": 36.31304,
   "lon": -91.60238,
   "osm_radius_ft": 149.31314,
   "overlap": 1.0
  },
  {
   "id": "127-171469-236818",
   "road_name": "Highway 378",
   "rd_class": "State",
   "surface": "paved",
   "radius_ft": 347.98495,
   "lat": 35.01904,
   "lon": -94.1341,
   "osm_radius_ft": 255.68207,
   "overlap": 0.9867
  },
  {
   "id": "097-116692-163091",
   "road_name": "EDR Rd",
   "rd_class": "County",
   "surface": "unpaved",
   "radius_ft": 185.14361,
   "lat": 34.67182,
   "lon": -93.55397,
   "osm_radius_ft": 152.32825,
   "overlap": 1.0
  }
 ],
 "acf_missing_in_osm": [
  {
   "id": "023-37391-49544",
   "road_name": "Castle Ridge Hts",
   "rd_class": "Municipal",
   "surface": "unpaved",
   "radius_ft": 383.20127,
   "lat": 35.61312,
   "lon": -92.23434,
   "why": "no_osm_road_within_15m"
  },
  {
   "id": "059-79454-106647",
   "road_name": "Plum Dr",
   "rd_class": "County",
   "surface": "paved",
   "radius_ft": 143.08601,
   "lat": 34.26475,
   "lon": -93.12392,
   "why": "osm_road_present_no_matching_curve"
  },
  {
   "id": "059-78192-103835",
   "road_name": "Gourdneck Valley Rd",
   "rd_class": "County",
   "surface": "unpaved",
   "radius_ft": 325.3592,
   "lat": 34.49809,
   "lon": -92.75032,
   "why": "osm_road_present_no_matching_curve"
  },
  {
   "id": "051-73275-98184",
   "road_name": "Safari Way",
   "rd_class": null,
   "surface": "unknown",
   "radius_ft": 135.48081,
   "lat": 34.54662,
   "lon": -93.35947,
   "why": "no_osm_road_within_15m"
  },
  {
   "id": "145-201100-281672",
   "road_name": "Sonic Dr",
   "rd_class": "County",
   "surface": "unpaved",
   "radius_ft": 70.13594,
   "lat": 35.30146,
   "lon": -91.76941,
   "why": "only_excluded_service_or_road_class_nearby"
  },
  {
   "id": "041-54218-69904",
   "road_name": "Appleberry Ln",
   "rd_class": "County",
   "surface": "u",
   "radius_ft": 74.88131,
   "lat": 33.84318,
   "lon": -91.44012,
   "why": "no_osm_road_within_15m"
  },
  {
   "id": "103-122743-178856",
   "road_name": "Ouachita 138 Rd",
   "rd_class": "County",
   "surface": "unpaved",
   "radius_ft": 149.71172,
   "lat": 33.40372,
   "lon": -93.00127,
   "why": "no_osm_road_within_15m"
  },
  {
   "id": "135-180489-252762",
   "road_name": "Jupiter Dr",
   "rd_class": "County",
   "surface": "unpaved",
   "radius_ft": 282.31498,
   "lat": 36.21551,
   "lon": -91.68015,
   "why": "osm_road_present_no_matching_curve"
  },
  {
   "id": "063-84045-116860",
   "road_name": "Sherrill Dr",
   "rd_class": "County",
   "surface": "paved",
   "radius_ft": 206.6503,
   "lat": 35.71146,
   "lon": -91.60739,
   "why": "osm_road_present_no_matching_curve"
  },
  {
   "id": "005-6358-7045",
   "road_name": "Unnamed Pvt",
   "rd_class": "Federal",
   "surface": "paved",
   "radius_ft": 263.29465,
   "lat": 36.36912,
   "lon": -92.27305,
   "why": "only_excluded_service_or_road_class_nearby"
  }
 ],
 "osm_extra_not_in_acf": [
  {
   "id": "AR-15-67881-84904",
   "road_name": "Paddock Lane East",
   "rd_class": "track",
   "surface": "unpaved",
   "radius_ft": 42.25077,
   "lat": 36.3862,
   "lon": -93.02228,
   "surface_source": "class"
  },
  {
   "id": "AR-15-26041-27272",
   "road_name": null,
   "rd_class": "track",
   "surface": "unpaved",
   "radius_ft": 92.1555,
   "lat": 34.52368,
   "lon": -93.91209,
   "surface_source": "class"
  },
  {
   "id": "AR-15-29434-36921",
   "road_name": null,
   "rd_class": "track",
   "surface": "unpaved",
   "radius_ft": 96.27761,
   "lat": 35.24764,
   "lon": -93.12093,
   "surface_source": "class"
  },
  {
   "id": "AR-15-145462-186029",
   "road_name": "C R 59",
   "rd_class": "residential",
   "surface": "unknown",
   "radius_ft": 151.55169,
   "lat": 34.20216,
   "lon": -93.86237,
   "surface_source": "none"
  },
  {
   "id": "AR-15-32559-45613",
   "road_name": null,
   "rd_class": "track",
   "surface": "unpaved",
   "radius_ft": 88.73378,
   "lat": 34.32327,
   "lon": -92.62741,
   "surface_source": "class"
  },
  {
   "id": "AR-15-7817-7879",
   "road_name": null,
   "rd_class": "residential",
   "surface": "unknown",
   "radius_ft": 93.14445,
   "lat": 34.13709,
   "lon": -93.1169,
   "surface_source": "none"
  },
  {
   "id": "AR-15-888-797",
   "road_name": null,
   "rd_class": "residential",
   "surface": "unknown",
   "radius_ft": 74.85457,
   "lat": 34.61195,
   "lon": -94.29835,
   "surface_source": "none"
  },
  {
   "id": "AR-15-48965-67122",
   "road_name": null,
   "rd_class": "residential",
   "surface": "unpaved",
   "radius_ft": 101.61447,
   "lat": 36.04011,
   "lon": -92.05553,
   "surface_source": "tag"
  },
  {
   "id": "AR-15-10283-11005",
   "road_name": null,
   "rd_class": "residential",
   "surface": "unknown",
   "radius_ft": 67.55151,
   "lat": 34.78694,
   "lon": -92.75201,
   "surface_source": "none"
  },
  {
   "id": "AR-15-22775-22452",
   "road_name": null,
   "rd_class": "residential",
   "surface": "unknown",
   "radius_ft": 124.21825,
   "lat": 34.79011,
   "lon": -90.71848,
   "surface_source": "none"
  }
 ]
}
```

## 2. Per-state build

Reproduce: `python3 tools/osm/run_all.py` then `python3 tools/osm/make_packs.py` then `python3 tools/osm/make_manifest.py`.

| state | extract | ways | curves detected | in state | app-eligible | RYDC bytes | SQLite pack bytes | build s | peak RSS MB |
|---|---|---|---|---|---|---|---|---|---|
| AL | 152.7 MB | 338,734 | 362,714 | 360,205 | 163,482 | 6.2 MB | 92.4 MB | 106.8 | 2258 |
| AK | 144.4 MB | 53,387 | 65,639 | 65,536 | 19,651 | 0.7 MB | 11.5 MB | 20.8 | 478 |
| AZ | 306.2 MB | 489,535 | 476,567 | 473,187 | 145,376 | 5.0 MB | 78.8 MB | 140.9 | 2851 |
| AR | 101.0 MB | 237,737 | 248,125 | 244,655 | 77,144 | 3.0 MB | 43.3 MB | 71.8 | 1555 |
| CA | 1,338.2 MB | 1,493,798 | 1,677,525 | 1,672,094 | 853,576 | not packed | 484.4 MB | 428.5 | 6506 |
| CO | 389.6 MB | 378,007 | 482,571 | 477,492 | 169,566 | not packed | 97.3 MB | 140.5 | 2417 |
| CT | 217.7 MB | 118,748 | 85,912 | 85,052 | 46,323 | 1.8 MB | 27.1 MB | 33.0 | 701 |
| DE | 22.3 MB | 46,014 | 23,512 | 23,019 | 13,334 | 0.6 MB | 7.9 MB | 9.8 | 453 |
| DC | 21.1 MB | 15,604 | 2,112 | 2,003 | 1,360 | 0.1 MB | 0.8 MB | 2.8 | 383 |
| FL | 662.3 MB | 951,551 | 423,354 | 421,879 | 177,989 | not packed | 101.6 MB | 194.1 | 3301 |
| GA | 359.1 MB | 531,314 | 451,960 | 448,489 | 175,638 | not packed | 100.5 MB | 147.9 | 1882 |
| HI | 27.7 MB | 40,772 | 35,737 | 35,720 | 16,546 | 0.6 MB | 9.4 MB | 10.3 | 464 |
| ID | 130.9 MB | 197,299 | 650,473 | 643,825 | 312,104 | not packed | 174.2 MB | 114.5 | 2489 |
| IL | 364.5 MB | 505,982 | 198,696 | 197,522 | 100,109 | 4.0 MB | 57.1 MB | 108.3 | 1748 |
| IN | 202.8 MB | 318,362 | 159,678 | 158,443 | 81,242 | 3.2 MB | 46.0 MB | 69.2 | 1394 |
| IA | 134.7 MB | 200,630 | 79,072 | 78,214 | 39,154 | 1.6 MB | 22.5 MB | 40.6 | 896 |
| KS | 118.4 MB | 227,789 | 122,272 | 121,238 | 49,740 | 1.9 MB | 27.9 MB | 48.8 | 868 |
| KY | 156.0 MB | 249,618 | 341,883 | 336,976 | 220,933 | not packed | 124.5 MB | 94.7 | 1550 |
| LA | 148.1 MB | 238,274 | 151,234 | 150,107 | 51,943 | 2.0 MB | 28.8 MB | 56.7 | 1170 |
| ME | 91.4 MB | 121,392 | 158,616 | 157,935 | 48,759 | 1.8 MB | 26.8 MB | 40.0 | 994 |
| MD | 217.6 MB | 224,615 | 140,419 | 137,543 | 85,269 | 3.4 MB | 49.1 MB | 55.0 | 1099 |
| MA | 312.2 MB | 248,233 | 151,891 | 150,617 | 99,955 | 3.6 MB | 55.9 MB | 62.3 | 1160 |
| MI | 319.0 MB | 458,366 | 349,887 | 348,633 | 120,396 | not packed | 68.0 MB | 127.4 | 1887 |
| MN | 291.3 MB | 309,057 | 178,628 | 177,208 | 71,760 | 2.9 MB | 41.7 MB | 81.6 | 1445 |
| MS | 95.4 MB | 210,394 | 192,519 | 189,333 | 49,669 | 2.0 MB | 27.8 MB | 55.2 | 1000 |
| MO | 201.5 MB | 417,342 | 353,543 | 351,525 | 150,073 | not packed | 85.1 MB | 117.4 | 2299 |
| MT | 101.9 MB | 171,204 | 426,107 | 422,345 | 85,261 | 3.0 MB | 48.7 MB | 77.4 | 1303 |
| NE | 101.7 MB | 137,013 | 60,132 | 59,043 | 32,240 | 1.2 MB | 18.1 MB | 30.5 | 687 |
| NV | 124.3 MB | 233,510 | 375,670 | 370,409 | 127,960 | not packed | 68.2 MB | 82.3 | 2125 |
| NH | 72.9 MB | 86,970 | 96,820 | 95,887 | 54,190 | 2.0 MB | 30.8 MB | 25.9 | 659 |
| NJ | 165.8 MB | 262,970 | 117,411 | 117,202 | 68,116 | 2.7 MB | 39.8 MB | 53.9 | 1108 |
| NM | 137.1 MB | 216,195 | 323,842 | 321,361 | 90,229 | 3.1 MB | 49.2 MB | 78.5 | 1491 |
| NY | 499.4 MB | 482,130 | 292,281 | 290,450 | 139,953 | not packed | 80.3 MB | 107.0 | 2169 |
| NC | 431.6 MB | 549,117 | 512,599 | 506,730 | 293,839 | not packed | 169.4 MB | 162.4 | 2975 |
| ND | 128.5 MB | 147,749 | 153,842 | 153,404 | 76,151 | 2.5 MB | 40.7 MB | 40.7 | 830 |
| OH | 328.6 MB | 445,335 | 252,853 | 251,461 | 149,639 | not packed | 85.6 MB | 108.5 | 1826 |
| OK | 171.1 MB | 360,937 | 208,120 | 205,392 | 73,795 | 2.7 MB | 40.1 MB | 73.3 | 1277 |
| OR | 256.0 MB | 340,672 | 817,413 | 808,643 | 280,154 | not packed | 160.9 MB | 183.5 | 3314 |
| PA | 351.4 MB | 551,382 | 421,896 | 418,924 | 216,440 | not packed | 123.0 MB | 137.3 | 2064 |
| RI | 52.6 MB | 37,687 | 18,741 | 18,513 | 12,088 | 0.5 MB | 6.7 MB | 8.9 | 520 |
| SC | 166.9 MB | 284,976 | 223,781 | 221,412 | 104,721 | not packed | 60.0 MB | 84.8 | 1582 |
| SD | 50.9 MB | 92,067 | 75,832 | 74,442 | 25,825 | 1.0 MB | 14.8 MB | 25.0 | 587 |
| TN | 191.8 MB | 324,218 | 346,903 | 341,460 | 100,989 | 4.1 MB | 57.8 MB | 90.7 | 1707 |
| TX | 729.2 MB | 1,436,170 | 956,423 | 951,059 | 295,472 | not packed | 165.4 MB | 356.4 | 5133 |
| UT | 172.4 MB | 217,282 | 387,602 | 382,687 | 105,808 | not packed | 57.5 MB | 79.5 | 2048 |
| VT | 46.3 MB | 54,116 | 71,127 | 69,724 | 45,099 | 1.6 MB | 24.8 MB | 17.4 | 553 |
| VA | 430.1 MB | 463,592 | 663,877 | 658,292 | 535,382 | not packed | 294.7 MB | 160.4 | 2712 |
| WA | 366.6 MB | 415,559 | 574,992 | 572,554 | 231,143 | not packed | 132.5 MB | 141.8 | 2501 |
| WV | 99.5 MB | 140,246 | 252,052 | 242,895 | 74,363 | 2.8 MB | 42.0 MB | 56.7 | 1336 |
| WI | 296.3 MB | 338,625 | 237,387 | 236,252 | 91,187 | 3.6 MB | 52.0 MB | 91.4 | 1340 |
| WY | 96.2 MB | 127,097 | 296,933 | 294,052 | 82,979 | 2.7 MB | 44.6 MB | 56.7 | 1191 |

Totals: 51 states built, 16,539,373 ways, 10,517,648.2 km of road, 15,593,043 curves detected in-state, 6,734,114 app-eligible, total build time 4,709.8 s, max peak RSS 6,506 MB.

## 3. Pack size inputs for the national-vs-per-state decision

```json
{
 "rydc_states_packed": 32,
 "rydc_bytes_per_curve_measured": {
  "min": 32.11,
  "max": 43.49,
  "overall": 37.51
 },
 "rydc_national_bytes_if_all_states_packed_EXTRAPOLATION": 252608402,
 "rydc_arkansas_bytes": 2979698,
 "rydc_largest_packed_state": [
  6154423,
  "AL"
 ],
 "sqlite_national_bytes_measured": 3798220800,
 "bundled_arkansas_gis_sqlite_bytes": 92467200
}
```

Packed so far: 32 of 51 states in RYDC (measured). The rest are built as records and need `python3 tools/osm/make_packs.py` (about 11 ms of CPU per curve in the Python fitter).

### Decision: single national file vs bundled Arkansas plus on-demand state packs

- Measured, SQLite packs (app schema, app-eligible rows only), all 51 states: 3.80 GB. That is not shippable as one file or as bundle growth (the Arkansas GIS file the app ships today is 92 MB).
- Measured, RYDC: 32.11 to 43.49 bytes per curve across 32 states (37.51 overall); Arkansas is 2.98 MB.
- Extrapolation, not a measurement: applying that byte-per-curve range to all 6,734,114 app-eligible curves gives a national RYDC file of roughly 216 to 293 MB (central 253 MB).
- Call: bundle Arkansas only and ship every other state as an on-demand per-state pack. A national file means every install downloads a few hundred MB for a rider who drives in one or two states, any data refresh replaces the whole file, and one bad byte invalidates all of it; per-state packs are individually verified by sha256 and replaced independently. A national file would only win for fully offline cross-country use, which the app does not promise. The call flips if a measured national RYDC comes in under about 50 MB.

## 4. Swift verification

Verified on Linux (Swift 6.1.2, no Xcode): `tools/osm/swiftcheck/run.sh` compiles `CoverageRegion.swift`, `ArkansasCoverage.swift`, `MultiStateCoverage.swift` and `StatePacks.swift` and runs `ios/RydARTests/StatePackTests.swift` (15 tests) against shims for `MapPoint`, `Geo` and CryptoKit SHA-256.
Not verified (needs `xcodebuild test` on the Mac): the full app target, the existing 138 tests, the touch-point edits in `TripReadiness.swift`, `LiveTrip.swift`, `HomeScreen.swift`, `RiderPlace.swift`, `DriveLiveActivity.swift`, `ArkansasCoverage` as a typealias of `CoverageRegion` inside the real module, and `ArkansasCoverageTests` against the bundled county file.
