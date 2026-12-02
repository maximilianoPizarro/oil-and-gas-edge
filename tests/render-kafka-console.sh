#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(helm template kafka-console "$root/charts/hub/kafka-console" \
  --set hostname=kafka-console.apps.example.com)
grep -q 'apiVersion: console.streamshub.github.com/v1alpha1' <<<"$out"
grep -q 'kind: Console' <<<"$out"
grep -q 'name: oilgas' <<<"$out"
grep -q 'listener: plain' <<<"$out"
grep -q 'type: openshift-monitoring' <<<"$out"
if grep -q 'kafkaUser:' <<<"$out"; then
  echo "plain listener must not reference a KafkaUser" >&2
  exit 1
fi
grep -q 'name: amq-streams-console' "$root/variants/hub/values-hub.yaml"
grep -q 'path: charts/hub/kafka-console' "$root/variants/hub/values-hub.yaml"
echo "render-kafka-console: ok"
