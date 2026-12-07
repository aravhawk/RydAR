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
get /iphone-app 200 'all 50 states and DC, offline'
get /data-and-privacy 200 'Trips in Teen driver mode are never uploaded'
get /how-it-works
get /curve-speed-calculator
get /states 200 '/states/district-of-columbia'
get /states/arkansas
get /states/arkansas/benton-county
get /map/arkansas
get /robots.txt 200 'https://rydar.org/sitemap.xml'
get /sitemap.xml 200 'https://rydar.org/map/arkansas'
get /llms.txt 200 '/states'
get /arkansas-curve-map 308
grep -iqE '^location: (https://rydar\.org)?/states/arkansas[[:space:]]*$' "$scratch/headers"
get /arkansas-curve-map/benton-county 308
grep -iqE '^location: (https://rydar\.org)?/states/arkansas/benton-county[[:space:]]*$' "$scratch/headers"
get /states/arkansas/nowhere-county 404
