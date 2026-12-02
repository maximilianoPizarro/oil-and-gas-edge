#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(helm template oilgas-gateway "$root/charts/hub/oilgas-gateway" \
  --set gateway.hostname=ignition.apps.example.com \
  --set oidc.issuerURL=https://rhbk.apps.example.com/realms/oilgas)
grep -q 'kind: ServiceEntry' <<<"$out"
grep -q 'transparency.entsog.eu' <<<"$out"
grep -q 'kind: HTTPRoute' <<<"$out"
grep -q 'value: /entsog' <<<"$out"
grep -q 'replacePrefixMatch: /' <<<"$out"
grep -q 'mode: SIMPLE' <<<"$out"
echo "render-entsog: ok"
