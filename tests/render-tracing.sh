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
