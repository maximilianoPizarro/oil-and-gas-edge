#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(helm template oilgas-gateway "$root/charts/hub/oilgas-gateway" \
  --set gateway.hostname=ignition.apps.example.com \
  --set oidc.issuerURL=https://rhbk.apps.example.com/realms/oilgas \
  --set oidc.clientID=ignition-hmi)
grep -q 'kind: OIDCPolicy' <<<"$out"
grep -q 'name: oilgas-login' <<<"$out"
grep -q 'kind: Gateway' <<<"$out"
policy=$(printf '%s\n' "$out" | awk '/kind: OIDCPolicy/,/^---$/')
grep -q 'kind: HTTPRoute' <<<"$policy"
grep -q 'name: ignition' <<<"$policy"
if grep -q 'kind: Gateway' <<<"$policy"; then
  echo "OIDCPolicy must not target the Gateway" >&2
  exit 1
fi
grep -q '/protocol/openid-connect/auth' <<<"$out"

# The Gateway answers on a load balancer, but the published hostname resolves
# to the OpenShift router. Without this Route the router returns its own 503
# and every Gateway, HTTPRoute and policy status still reads Accepted.
grep -q 'kind: Route' <<<"$out"
grep -q 'name: oilgas-gateway-istio' <<<"$out"
grep -q 'termination: passthrough' <<<"$out"
grep -q 'host: "ignition.apps.example.com"' <<<"$out"
# Edge termination would break SNI selection on the Gateway listener.
if grep -qE 'termination: (edge|reencrypt <<<"$out")'; then
  echo "the Gateway terminates TLS itself; the Route must pass through" >&2
  exit 1
fi
noroute=$(helm template oilgas-gateway "$root/charts/hub/oilgas-gateway" \
  --set gateway.hostname=ignition.apps.example.com \
  --set oidc.issuerURL=https://rhbk.apps.example.com/realms/oilgas \
  --set route.enabled=false)
if grep -q 'kind: Route' <<<"$noroute"; then
  echo "route.enabled=false must render no Route" >&2
  exit 1
fi
grep -q 'https://ignition.apps.example.com/auth/callback' <<<"$out"
# The JWT AuthPolicy must be gone. A generated one is owned by the operator, not by this chart.
if grep -q 'kind: AuthPolicy' <<<"$out"; then
  echo "chart still renders AuthPolicy" >&2
  exit 1
fi
echo "render-gateway: ok"
