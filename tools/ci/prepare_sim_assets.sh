#!/bin/bash
# Builds the small assets the simulator UI jobs need and makes the simulator trust the local https server.
#   prepare_sim_assets.sh <simulator udid>
# CI only. The certificate is throwaway, lives in build/ws18/tls, and is installed as a root in that one simulator.
set -euo pipefail
UDID="${1:?simulator udid}"
OUT="${OUT_DIR:-build/ws18}"
mkdir -p "$OUT/tls" "$OUT/gpx-regenerated"

bash tools/ci/fetch_us_rydu.sh
python3 tools/ci/make_test_assets.py --statepack-dir "$OUT/statepack"

python3 tools/ci/make_gpx.py --out "$OUT/gpx-regenerated" > /dev/null
diff -r fixtures/synthetic "$OUT/gpx-regenerated" && echo "committed synthetic GPX files match make_gpx.py"

cat > "$OUT/tls/openssl.cnf" <<'EOF'
[req]
distinguished_name = dn
x509_extensions = v3
prompt = no
[dn]
CN = 127.0.0.1
[v3]
subjectAltName = IP:127.0.0.1,DNS:localhost
basicConstraints = critical,CA:TRUE
keyUsage = critical,digitalSignature,keyCertSign,keyEncipherment
extendedKeyUsage = serverAuth
EOF
openssl req -x509 -newkey rsa:2048 -nodes -days 7 -keyout "$OUT/tls/key.pem" -out "$OUT/tls/cert.pem" -config "$OUT/tls/openssl.cnf" 2>/dev/null
xcrun simctl bootstatus "$UDID" -b > /dev/null
xcrun simctl keychain "$UDID" add-root-cert "$OUT/tls/cert.pem"
xcrun simctl shutdown "$UDID"
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b > /dev/null
echo "simulator $UDID trusts the local test certificate"
