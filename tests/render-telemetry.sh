#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(helm template telemetry "$root/charts/hub/telemetry" \
  --set grafana.instance.host=grafana.apps.example.com)

grep -q 'kind: GrafanaDashboard' <<<"$out"
grep -q 'kind: Grafana$' <<<"$out"
grep -q 'kind: GrafanaDatasource' <<<"$out"
grep -q 'host: "grafana.apps.example.com"' <<<"$out"

# The panels name a dashboard variable of type datasource, which Grafana
# resolves when the dashboard opens. Naming a uid directly ties the
# dashboard to whatever uid the operator assigned, and the panels then all
# report the datasource missing while the dashboard applies cleanly.
grep -q '"type": "datasource"' <<<"$out"
grep -q '"name": "ds"' <<<"$out"
test "$(printf '%s\n' "$out" | grep -c '"uid": "${ds}"')" -ge 4
# ${DS_PROMETHEUS} is what Grafana writes on export; nothing defines it on
# import, so no panel may be left referencing it.
if grep -q 'DS_PROMETHEUS' <<<"$out"; then
  echo "panels must use the datasource variable, not an export input" >&2
  exit 1
fi

# The datasource still carries a fixed uid, so it is stable across renders.
grep -q '^  uid: "oilgas-thanos"$' <<<"$out"

# Pinned Grafana. The operator otherwise deploys latest, and a release that
# ships without the Prometheus plugin accepts the datasource and then fails
# every query with "Unable to find datasource plugin".
grep -qE '^  version: "[0-9]+\.[0-9]+' <<<"$out"

# No login for viewing: that is the whole point of the console link.
grep -q 'auth.anonymous:' <<<"$out"
grep -q 'org_role: "Viewer"' <<<"$out"

# Querying Thanos is cluster scoped; without this the datasource connects
# and returns nothing, which looks the same as a broken dashboard.
grep -q 'name: cluster-monitoring-view' <<<"$out"
grep -q 'kubernetes.io/service-account-token' <<<"$out"

# The dashboard body has to be valid JSON, or Grafana silently ignores it.
python -c "
import json,sys
s=sys.stdin.read()
i=s.index('json: |')
body=[l[4:] if l.startswith('    ') else l for l in s[i+8:].split('\n')]
out=[]
for l in body:
    out.append(l)
    if l=='}':
        break
json.loads('\n'.join(out))
" <<<"$out"
# A single-digit sample rate yields no spans at all on a cluster that serves
# a handful of requests an hour, and the Kiali traces view then looks broken
# when nothing is.
rate=$(printf '%s\n' "$out" | grep -o 'randomSamplingPercentage: [0-9]*' | awk '{print $2}' | head -1)
test -n "$rate"
test "$rate" -ge 50

echo "render-telemetry: ok"
