#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)

# Observe > Traces exists only when the console is asked for the plugin.
# A healthy Tempo on its own leaves that page absent.
plug=$(helm template tracing "$root/charts/hub/tracing")
printf '%s\n' "$plug" | grep -q 'kind: UIPlugin'
printf '%s\n' "$plug" | grep -q 'type: DistributedTracing'
# Kiali's graph is empty without a metrics store and without something
# scraping Istio into it.
printf '%s\n' "$plug" | grep -q 'thanos-querier.openshift-monitoring'
printf '%s\n' "$plug" | grep -q 'enableUserWorkload: true'
printf '%s\n' "$plug" | grep -q 'kind: ServiceMonitor'
test "$(printf '%s\n' "$plug" | grep -c 'kind: PodMonitor')" -eq 3

# The console lists only multi-tenant Tempo instances.
printf '%s\n' "$plug" | grep -q 'mode: openshift'
printf '%s\n' "$plug" | grep -q 'tenantName: oilgas'
# A tenant id that moves between renders orphans the stored traces.
a=$(helm template tracing "$root/charts/hub/tracing" | grep 'tenantId:')
b=$(helm template tracing "$root/charts/hub/tracing" | grep 'tenantId:')
test "$a" = "$b"

# An Istio install enrols no namespace by itself, and ztunnel alone gives L4
# only. Without the label there is no Ignition telemetry at all; without a
# waypoint there is no istio_requests_total to graph.
test "$(printf '%s\n' "$plug" | grep -c 'istio.io/dataplane-mode: ambient')" -eq 2
test "$(printf '%s\n' "$plug" | grep -c 'gatewayClassName: istio-waypoint')" -eq 2
printf '%s\n' "$plug" | grep -q 'protocol: HBONE'
off=$(helm template tracing "$root/charts/hub/tracing" --set meshEnrollment.enabled=false)
if printf '%s\n' "$off" | grep -q 'istio-waypoint'; then
  echo "meshEnrollment.enabled=false must render no waypoint" >&2
  exit 1
fi
out=$(helm template tracing "$root/charts/hub/tracing")
printf '%s\n' "$out" | grep -q 'kind: TempoMonolithic'
printf '%s\n' "$out" | grep -q 'name: oilgas'
printf '%s\n' "$out" | grep -q 'backend: memory'
printf '%s\n' "$out" | grep -q 'kind: Kiali'
printf '%s\n' "$out" | grep -q 'provider: tempo'
printf '%s\n' "$out" | grep -q 'tempo-oilgas.tempo.svc.cluster.local:3200'
printf '%s\n' "$out" | grep -q 'otel-tracing'
printf '%s\n' "$out" | grep -q 'tempo-oilgas.tempo.svc.cluster.local'
grep -q 'path: charts/hub/tracing' "$root/variants/hub/values-hub.yaml"
grep -q 'name: tempo-product' "$root/variants/hub/values-hub.yaml"
echo "render-tracing: ok"
