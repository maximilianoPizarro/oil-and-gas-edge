#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(helm template traffic-sim "$root/charts/hub/traffic-sim")

grep -q 'kind: Deployment' <<<"$out"

# The pod has to sit in a namespace that is enrolled in the ambient mesh,
# or ztunnel never captures it and the traffic is invisible to exactly the
# graph it exists to fill.
grep -q 'namespace: ignition' <<<"$out"
grep -A3 '^    ignition:' "$root/variants/hub/values-hub.yaml" | grep -q 'istio.io/dataplane-mode: ambient'

# Target the Service, not a pod: in ambient it is the Service address the
# waypoint intercepts, and only the waypoint produces istio_requests_total.
# A pod IP stays L4 and shows up as a line with bytes and no detail.
grep -q 'control-room-http.ignition.svc.cluster.local:8088' <<<"$out"
if grep -qE 'https?://[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' <<<"$out"; then
  echo "a pod IP bypasses the waypoint and produces no L7 metrics" >&2
  exit 1
fi

# Kiali labels graph nodes from app and version. Without them the node
# shows as "latest" with no version and sits apart from the application.
grep -q 'app: traffic-sim' <<<"$out"
grep -q 'version: v1' <<<"$out"

# The weighted mix is expanded at render time; 20 entries for the default
# weights, 14 of them direct. A miscounted expansion silently changes the
# traffic profile.
test "$(grep -c '"http://control-room-http.ignition.svc.cluster.local:8088/StatusPing"' <<<"$out")" -eq 5
test "$(grep -c '"http://control-room-http.ignition.svc.cluster.local:8088/oilgas-synthetic-404"' <<<"$out")" -eq 1

# A dashboard panel with no series at all reads as broken on a projector,
# and there is no honest way to show an error rate without producing an
# error. The path says what it is so nobody mistakes it for a real fault.
grep -q 'synthetic' <<<"$out"

# Whole seconds. The jitter is appended to this as a decimal, so anything
# with a point of its own renders "sleep 1.5.37" and every iteration of
# the loop fails - a pod that logs and does nothing else.
grep -qE '^ +INTERVAL=[0-9]+$' <<<"$out"

# A request straight to control-room-http crosses one L7 proxy, so the
# waypoint opens and closes the trace by itself and Tempo stores a single
# span with nothing to expand. The ingress gateway cannot supply the
# second hop: it tunnels to the control-room pod over HBONE and never
# touches the waypoint, which shows up in Prometheus as istio_requests_total
# with reporter=source and no matching reporter=waypoint series at all.
# So some of the traffic goes the long way round, through a relay that is
# itself behind the waypoint: two L7 hops, a parent and a child.
grep -q 'name: traffic-relay' <<<"$out"
test "$(grep -c '"http://traffic-relay.ignition.svc.cluster.local:8080/' <<<"$out")" -eq 6
# The relay is useless if the second hop starts a new trace. Envoy writes
# the context into the request it hands over and nothing carries it on
# unless the relay does, so every propagation header Istio uses has to be
# copied onto the upstream call - miss one of the two formats and half the
# traces split in two.
grep -q 'x-b3-traceid' <<<"$out"
grep -q 'x-b3-spanid' <<<"$out"
grep -q 'x-b3-parentspanid' <<<"$out"
grep -q 'x-b3-sampled' <<<"$out"
grep -q 'traceparent' <<<"$out"
# The waypoint decides per port whether to parse the stream as HTTP. On a
# port it reads as plain TCP there are no routes, no response codes and no
# spans at all, so the extra hop would add bytes to the graph and nothing
# to the trace.
grep -q 'appProtocol: http' <<<"$out"
# The relay has to be answering before the client calls it, or the first
# requests are connection refused and the error panels open on a spike
# that never happened.
relay_wave=$(grep -A6 'name: traffic-relay$' <<<"$out" | grep -oE 'sync-wave: "[0-9]+"' | head -1)
sim_wave=$(grep -A8 'name: traffic-sim$' <<<"$out" | grep -oE 'sync-wave: "[0-9]+"' | head -1)
if test "$relay_wave" = "$sim_wave"; then
  echo "the relay must sync before the client that calls it: $relay_wave vs $sim_wave" >&2
  exit 1
fi

# Generated shell and generated Python, both inside generated YAML.
python -c "
import sys, yaml, subprocess, os
# Read it all first. safe_load_all is lazy, and the bash below inherits
# this stdin and swallows whatever is left in it, so parsing as we go
# silently skipped every document after the first container checked.
docs = list(yaml.safe_load_all(sys.stdin.read()))
seen = 0
for d in docs:
    if not d or d.get('kind') != 'Deployment':
        continue
    for c in d['spec']['template']['spec']['containers']:
        src = c['args'][0]
        seen += 1
        if (c.get('command') or [''])[0] == 'python3':
            # A SyntaxError here is a CrashLoopBackOff on the cluster and
            # nothing at all at render time.
            compile(src, d['metadata']['name'], 'exec')
            continue
        p = '.traffic-sim-check.sh'
        open(p, 'w', newline=chr(10)).write(src)
        rc = subprocess.run(['bash', '-n', p], stdin=subprocess.DEVNULL).returncode
        os.remove(p)
        if rc:
            sys.exit(rc)
sys.exit(0 if seen == 2 else 'expected the client and the relay, got %d' % seen)
" <<<"$out"

# Off must mean off: a site carrying real operator traffic does not want
# synthetic requests mixed into its own golden signals. That includes the
# relay, which is only there to give the synthetic traffic a second hop.
off=$(helm template traffic-sim "$root/charts/hub/traffic-sim" --set enabled=false)
if grep -q 'kind: Deployment' <<<"$off"; then
  echo "enabled=false must render nothing" >&2
  exit 1
fi
if grep -q 'traffic-relay' <<<"$off"; then
  echo "enabled=false must not leave the relay behind" >&2
  exit 1
fi
# The relay alone can be turned off on a site whose own services call each
# other, and the client must then stop sending anything to an address that
# no longer resolves.
norelay=$(helm template traffic-sim "$root/charts/hub/traffic-sim" --set relay.enabled=false)
grep -q 'kind: Deployment' <<<"$norelay"
if grep -q 'traffic-relay' <<<"$norelay"; then
  echo "relay.enabled=false must leave no reference to the relay" >&2
  exit 1
fi

grep -q 'path: charts/hub/traffic-sim' "$root/variants/hub/values-hub.yaml"
echo "render-traffic-sim: ok"
