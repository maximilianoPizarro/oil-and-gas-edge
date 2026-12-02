#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mesh=$(helm template mesh-console "$root/charts/hub/mesh-console")
grep -q 'kind: OSSMConsole' <<<"$mesh"
grep -q 'name: ossmconsole' <<<"$mesh"
grep -q 'namespace: openshift-operators' <<<"$mesh"
grep -q 'version: default' <<<"$mesh"
grep -q 'autoDiscover: true' <<<"$mesh"
tel=$(helm template telemetry "$root/charts/hub/telemetry")
grep -q 'otel-tracing' <<<"$tel"
grep -q 'randomSamplingPercentage: 1' <<<"$tel"
grep -q 'path: charts/hub/mesh-console' "$root/variants/hub/values-hub.yaml"
echo "render-mesh-console: ok"
