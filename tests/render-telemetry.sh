#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(helm template telemetry "$root/charts/hub/telemetry" \
  --set grafana.instance.host=grafana.apps.example.com)

printf '%s\n' "$out" | grep -q 'kind: GrafanaDashboard'
printf '%s\n' "$out" | grep -q 'kind: Grafana$'
printf '%s\n' "$out" | grep -q 'kind: GrafanaDatasource'
printf '%s\n' "$out" | grep -q 'host: "grafana.apps.example.com"'

# The dashboard JSON names its datasource ${DS_PROMETHEUS}, the input
# Grafana writes on export. Nothing defines that input on import, so every
# panel reads "Datasource ${DS_PROMETHEUS} was not found" while the
# dashboard loads and the CR reports no error.
printf '%s\n' "$out" | grep -q 'inputName: DS_PROMETHEUS'
ds=$(printf '%s\n' "$out" | sed -n 's/^      datasourceName: "\(.*\)"$/\1/p' | head -1)
real=$(printf '%s\n' "$out" | sed -n 's/^    name: \(Thanos\)$/\1/p' | head -1)
test -n "$ds"
test "$ds" = "$real"

# Querying Thanos is cluster scoped; without this the datasource connects
# and returns nothing, which looks the same as a broken dashboard.
printf '%s\n' "$out" | grep -q 'name: cluster-monitoring-view'
printf '%s\n' "$out" | grep -q 'kubernetes.io/service-account-token'
echo "render-telemetry: ok"
