#!/usr/bin/env bash
set -euo pipefail

origin=${1:-https://rydar.org}
origin=${origin%/}
[[ $origin == https://* ]] || { echo "Use an HTTPS site origin." >&2; exit 2; }

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
get() {
  local path=$1 status=${2:-200} body=${3:-}
  local code
  code=$(curl --silent --show-error --max-time 30 --proto '=https' \
    --output "$scratch/body" --dump-header "$scratch/headers" --write-out '%{http_code}' "$origin$path")
  [[ $code == "$status" ]] || { echo "$path: expected $status, got $code" >&2; return 1; }
  if [[ -n $body ]]; then
    grep -Fq -- "$body" "$scratch/body" || { echo "$path: missing $body" >&2; return 1; }
  fi
  printf '%s %s\n' "$code" "$path"
}

get / 200 '/states'
nav=$(grep -o '<nav aria-label="Main">.*</nav>' "$scratch/body" | head -1)
[[ -n $nav ]] || { echo "/: main navigation not found" >&2; exit 1; }
if grep -qi arkansas <<<"$nav"; then echo "/: Arkansas must not appear in the main navigation" >&2; exit 1; fi
if grep -Fq 'US-AR' "$scratch/body"; then echo "/: geo.region must not be a single state" >&2; exit 1; fi
get /iphone-app 200 'all 50 states and DC, offline'
get /data-and-privacy 200 'Trips in Teen driver mode are never uploaded'
get /how-it-works
get /curve-speed-calculator
get /states 200 '/states/district-of-columbia'
get /states/arkansas
get /states/arkansas/benton-county
get /map/arkansas 301
grep -iqE '^location: (https://rydar\.org)?/states/arkansas[[:space:]]*$' "$scratch/headers"
get /robots.txt 200 'https://rydar.org/sitemap.xml'
get /sitemap.xml 200 'https://rydar.org/states/arkansas'
if grep -Fq 'rydar.org/map/' "$scratch/body"; then echo "/sitemap.xml: lists a removed map page" >&2; exit 1; fi
get /llms.txt 200 '/states'
get /arkansas-curve-map 301
grep -iqE '^location: (https://rydar\.org)?/states/arkansas[[:space:]]*$' "$scratch/headers"
get /arkansas-curve-map/benton-county 301
grep -iqE '^location: (https://rydar\.org)?/states/arkansas/benton-county[[:space:]]*$' "$scratch/headers"
get /states/arkansas/nowhere-county 404
