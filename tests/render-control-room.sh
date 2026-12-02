#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(helm template control-room "$root/charts/hub/control-room")

printf '%s\n' "$out" | grep -q 'kind: StatefulSet'
printf '%s\n' "$out" | grep -q 'name: control-room-http'

# Device connections are staged as Gateway config resources. The REST API
# cannot be used here: it accepts only an X-Ignition-API-Token, which has to
# be minted by hand in the Gateway, and the resource path a Job used to POST
# to is not one Ignition 8.3 serves - it answers 404.
printf '%s\n' "$out" | grep -q 'name: control-room-devices'
printf '%s\n' "$out" | grep -q 'name: stage-devices'

# profile.type must be the driver extension point id. A display name such as
# "Programmable Device Simulator" is rejected at startup with
# "Extension point '<id>' not found", in the Gateway log and nowhere else.
test "$(printf '%s\n' "$out" | grep -c '"type": "ProgrammableSimulatorDevice"')" -eq 3
if printf '%s\n' "$out" | grep -q '"type": "Programmable Device Simulator"'; then
  echo "profile.type takes the extension point id, not the display name" >&2
  exit 1
fi
# The Gateway refuses the resource outright when this is absent or zero.
test "$(printf '%s\n' "$out" | grep -c '"timeIntervalRate": [1-9]')" -eq 3

# It has to run before the Gateway: Ignition reads config resources at
# startup and ignores any written while it is already running.
init=$(printf '%s\n' "$out" | awk '/initContainers:/{f=1} f&&/^      containers:/{f=0} f')
printf '%s\n' "$init" | grep -q 'name: stage-devices'

for d in wellpad-north compressor-station pipeline-segment; do
  printf '%s\n' "$out" | grep -q "${d}.json"
done

# The ConfigMap deliberately has no enable toggle: the initContainer that
# mounts it is a static entry in the subchart's gateway.initContainers, so a
# ConfigMap that could be switched off would leave the Gateway unable to
# start. Assert the two stay in step.
test "$(printf '%s
' "$out" | grep -c 'name: oilgas-devices')" -eq 2

echo "render-control-room: ok"
