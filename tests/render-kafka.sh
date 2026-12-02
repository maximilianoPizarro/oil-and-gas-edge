#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(helm template kafka "$root/charts/hub/kafka")
grep -q 'kind: Kafka$' <<<"$out"
# Strimzi publishes the JMX exporter only on the broker pod, as
# tcp-prometheus 9404, and on no Service port. A ServiceMonitor therefore
# selects the right Services and scrapes a port that is not there: no
# target, no error, and the Kafka panels stay empty.
grep -q 'kind: PodMonitor' <<<"$out"
grep -q 'port: tcp-prometheus' <<<"$out"
if grep -q 'kind: ServiceMonitor' <<<"$out"; then
  echo "no Service exposes the metrics port; use a PodMonitor" >&2
  exit 1
fi
off=$(helm template kafka "$root/charts/hub/kafka" --set metrics.podMonitor=false)
if grep -q 'kind: PodMonitor' <<<"$off"; then
  echo "metrics.podMonitor=false must render no PodMonitor" >&2
  exit 1
fi
echo "render-kafka: ok"
