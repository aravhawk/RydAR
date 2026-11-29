#!/usr/bin/env bash
# Reproduce national.json hpms.by_state_2024 (HPMS 2024 on data.transportation.gov, public domain).
set -euo pipefail
B=https://data.transportation.gov/resource
SEL='$select=stateid,count(*)%20as%20n,sum(sectionlength)%20as%20mi&$group=stateid&$limit=100'
curl -s "$B/c2pi-dj5z.json?$SEL" > local_all.json
curl -s "$B/c2pi-dj5z.json?$SEL&$where=surface_type%20IS%20NOT%20NULL" > local_surface.json
curl -s "$B/c2pi-dj5z.json?$SEL&$where=surface_type=1" > local_unpaved.json
curl -s "$B/42um-tgh5.json?$SEL" > all_miles.json
curl -s "$B/42um-tgh5.json?$SEL&$where=curves_a%20IS%20NOT%20NULL%20OR%20curves_b%20IS%20NOT%20NULL%20OR%20curves_c%20IS%20NOT%20NULL%20OR%20curves_d%20IS%20NOT%20NULL%20OR%20curves_e%20IS%20NOT%20NULL%20OR%20curves_f%20IS%20NOT%20NULL" > curves.json
