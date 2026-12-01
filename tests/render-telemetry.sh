#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(helm template telemetry "$root/charts/hub/telemetry" \
  --set grafana.instance.host=grafana.apps.example.com)

printf '%s\n' "$out" | grep -q 'kind: GrafanaDashboard'
printf '%s\n' "$out" | grep -q 'kind: Grafana$'
printf '%s\n' "$out" | grep -q 'kind: GrafanaDatasource'
printf '%s\n' "$out" | grep -q 'host: "grafana.apps.example.com"'

# The dashboard panels carry a datasource uid, not a name, and Grafana
# resolves them by that uid. Left to the operator to generate, the uid the
# panels name never exists and every panel reports the datasource missing
# while the dashboard itself applies cleanly and the CR reports no error.
uid=$(printf '%s\n' "$out" | sed -n 's/^  uid: "\(.*\)"$/\1/p' | head -1)
test -n "$uid"
test "$(printf '%s\n' "$out" | grep -c "\"uid\": \"${uid}\"")" -ge 4

# The exported-input indirection is gone. ${DS_PROMETHEUS} is what Grafana
# writes on export, and nothing defines it on import.
if printf '%s\n' "$out" | grep -q 'DS_PROMETHEUS'; then
  echo "panels must reference the datasource uid, not an export input" >&2
  exit 1
fi

# Querying Thanos is cluster scoped; without this the datasource connects
# and returns nothing, which looks the same as a broken dashboard.
printf '%s\n' "$out" | grep -q 'name: cluster-monitoring-view'
printf '%s\n' "$out" | grep -q 'kubernetes.io/service-account-token'
echo "render-telemetry: ok"
