#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(helm template traffic-sim "$root/charts/hub/traffic-sim")

printf '%s\n' "$out" | grep -q 'kind: Deployment'

# The pod has to sit in a namespace that is enrolled in the ambient mesh,
# or ztunnel never captures it and the traffic is invisible to exactly the
# graph it exists to fill.
printf '%s\n' "$out" | grep -q 'namespace: ignition'
grep -A3 '^    ignition:' "$root/variants/hub/values-hub.yaml" | grep -q 'istio.io/dataplane-mode: ambient'

# Target the Service, not a pod: in ambient it is the Service address the
# waypoint intercepts, and only the waypoint produces istio_requests_total.
# A pod IP stays L4 and shows up as a line with bytes and no detail.
printf '%s\n' "$out" | grep -q 'control-room-http.ignition.svc.cluster.local:8088'
if printf '%s\n' "$out" | grep -qE 'https?://[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+'; then
  echo "a pod IP bypasses the waypoint and produces no L7 metrics" >&2
  exit 1
fi

# Kiali labels graph nodes from app and version. Without them the node
# shows as "latest" with no version and sits apart from the application.
printf '%s\n' "$out" | grep -q 'app: traffic-sim'
printf '%s\n' "$out" | grep -q 'version: v1'

# The weighted mix is expanded at render time; 14 entries for the default
# weights. A miscounted expansion silently changes the traffic profile.
test "$(printf '%s\n' "$out" | grep -c '"/StatusPing"')" -eq 5
test "$(printf '%s\n' "$out" | grep -c '"/oilgas-synthetic-404"')" -eq 1

# A dashboard panel with no series at all reads as broken on a projector,
# and there is no honest way to show an error rate without producing an
# error. The path says what it is so nobody mistakes it for a real fault.
printf '%s\n' "$out" | grep -q 'synthetic'

# Generated shell inside generated YAML.
python -c "
import sys, yaml, subprocess, os
for d in yaml.safe_load_all(sys.stdin):
    if not d or d.get('kind') != 'Deployment':
        continue
    for c in d['spec']['template']['spec']['containers']:
        p = '.traffic-sim-check.sh'
        open(p, 'w', newline=chr(10)).write(c['args'][0])
        rc = subprocess.run(['bash', '-n', p]).returncode
        os.remove(p)
        sys.exit(rc)
sys.exit('no container args to check')
" <<<"$out"

# Off must mean off: a site carrying real operator traffic does not want
# synthetic requests mixed into its own golden signals.
off=$(helm template traffic-sim "$root/charts/hub/traffic-sim" --set enabled=false)
if printf '%s\n' "$off" | grep -q 'kind: Deployment'; then
  echo "enabled=false must render nothing" >&2
  exit 1
fi

grep -q 'path: charts/hub/traffic-sim' "$root/variants/hub/values-hub.yaml"
echo "render-traffic-sim: ok"
