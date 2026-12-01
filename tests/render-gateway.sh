#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(helm template oilgas-gateway "$root/charts/hub/oilgas-gateway" \
  --set gateway.hostname=ignition.apps.example.com \
  --set oidc.issuerURL=https://rhbk.apps.example.com/realms/oilgas \
  --set oidc.clientID=ignition-hmi)
printf '%s\n' "$out" | grep -q 'kind: OIDCPolicy'
printf '%s\n' "$out" | grep -q 'name: oilgas-login'
printf '%s\n' "$out" | grep -q 'kind: Gateway'
policy=$(printf '%s\n' "$out" | awk '/kind: OIDCPolicy/,/^---$/')
printf '%s\n' "$policy" | grep -q 'kind: HTTPRoute'
printf '%s\n' "$policy" | grep -q 'name: ignition'
if printf '%s\n' "$policy" | grep -q 'kind: Gateway'; then
  echo "OIDCPolicy must not target the Gateway" >&2
  exit 1
fi
printf '%s\n' "$out" | grep -q '/protocol/openid-connect/auth'

# The Gateway answers on a load balancer, but the published hostname resolves
# to the OpenShift router. Without this Route the router returns its own 503
# and every Gateway, HTTPRoute and policy status still reads Accepted.
printf '%s\n' "$out" | grep -q 'kind: Route'
printf '%s\n' "$out" | grep -q 'name: oilgas-gateway-istio'
printf '%s\n' "$out" | grep -q 'termination: passthrough'
printf '%s\n' "$out" | grep -q 'host: "ignition.apps.example.com"'
# Edge termination would break SNI selection on the Gateway listener.
if printf '%s\n' "$out" | grep -qE 'termination: (edge|reencrypt)'; then
  echo "the Gateway terminates TLS itself; the Route must pass through" >&2
  exit 1
fi
noroute=$(helm template oilgas-gateway "$root/charts/hub/oilgas-gateway" \
  --set gateway.hostname=ignition.apps.example.com \
  --set oidc.issuerURL=https://rhbk.apps.example.com/realms/oilgas \
  --set route.enabled=false)
if printf '%s\n' "$noroute" | grep -q 'kind: Route'; then
  echo "route.enabled=false must render no Route" >&2
  exit 1
fi
printf '%s\n' "$out" | grep -q 'https://ignition.apps.example.com/auth/callback'
# The JWT AuthPolicy must be gone. A generated one is owned by the operator, not by this chart.
if printf '%s\n' "$out" | grep -q 'kind: AuthPolicy'; then
  echo "chart still renders AuthPolicy" >&2
  exit 1
fi
echo "render-gateway: ok"
