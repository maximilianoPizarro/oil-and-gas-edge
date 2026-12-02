#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(helm template kafka "$root/charts/hub/kafka")
printf '%s\n' "$out" | grep -q 'kind: Kafka$'
# Strimzi publishes the JMX exporter only on the broker pod, as
# tcp-prometheus 9404, and on no Service port. A ServiceMonitor therefore
# selects the right Services and scrapes a port that is not there: no
# target, no error, and the Kafka panels stay empty.
printf '%s\n' "$out" | grep -q 'kind: PodMonitor'
printf '%s\n' "$out" | grep -q 'port: tcp-prometheus'
if printf '%s\n' "$out" | grep -q 'kind: ServiceMonitor'; then
  echo "no Service exposes the metrics port; use a PodMonitor" >&2
  exit 1
fi
off=$(helm template kafka "$root/charts/hub/kafka" --set metrics.podMonitor=false)
if printf '%s\n' "$off" | grep -q 'kind: PodMonitor'; then
  echo "metrics.podMonitor=false must render no PodMonitor" >&2
  exit 1
fi
echo "render-kafka: ok"
