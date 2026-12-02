#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(helm template control-room "$root/charts/hub/control-room")

grep -q 'kind: StatefulSet' <<<"$out"
grep -q 'name: control-room-http' <<<"$out"

# Device connections are staged as Gateway config resources. The REST API
# cannot be used here: it accepts only an X-Ignition-API-Token, which has to
# be minted by hand in the Gateway, and the resource path a Job used to POST
# to is not one Ignition 8.3 serves - it answers 404.
grep -q 'name: control-room-devices' <<<"$out"
grep -q 'name: stage-devices' <<<"$out"

# profile.type must be the driver extension point id. A display name such as
# "Programmable Device Simulator" is rejected at startup with
# "Extension point '<id>' not found", in the Gateway log and nowhere else.
test "$(printf '%s\n' "$out" | grep -c '"type": "ProgrammableSimulatorDevice"')" -eq 3
if grep -q '"type": "Programmable Device Simulator"' <<<"$out"; then
  echo "profile.type takes the extension point id, not the display name" >&2
  exit 1
fi
# The Gateway refuses the resource outright when this is absent or zero.
test "$(printf '%s\n' "$out" | grep -c '"timeIntervalRate": [1-9]')" -eq 3

# It has to run before the Gateway: Ignition reads config resources at
# startup and ignores any written while it is already running.
init=$(printf '%s\n' "$out" | awk '/initContainers:/{f=1} f&&/^      containers:/{f=0} f')
grep -q 'name: stage-devices' <<<"$init"

for d in wellpad-north compressor-station pipeline-segment; do
  grep -q "${d}.json" <<<"$out"
done

# The ConfigMap deliberately has no enable toggle: the initContainer that
# mounts it is a static entry in the subchart's gateway.initContainers, so a
# ConfigMap that could be switched off would leave the Gateway unable to
# start. Assert the two stay in step.
test "$(printf '%s
' "$out" | grep -c 'name: oilgas-devices')" -eq 2

# --- trial reset -----------------------------------------------------------
# TRIAL WORKAROUND, not licensing. The Gateway halts module runtime when the
# 7200-second trial lapses: the simulator devices stay listed and enabled but
# stop communicating, so the SCADA story has no live data behind it.
grep -q 'name: control-room-trial-reset' <<<"$out"
grep -q '/data/api/v1/trial' <<<"$out"

# It is a Deployment, not a CronJob, and that is not a style choice. The
# Gateway answers 403 to POST /data/api/v1/trial while the trial is still
# counting down and only accepts it once expired=true, so a job that topped
# the clock up on a schedule would have failed every single run. The script
# must therefore read the trial first and only reset on expiry.
if grep -q 'kind: CronJob' <<<"$out"; then
  echo "the Gateway refuses a reset before expiry; a schedule 403s every run" >&2
  exit 1
fi
script=$(python -c "
import sys, yaml
for d in yaml.safe_load_all(sys.stdin):
    if d and d.get('kind') == 'ConfigMap' and d['metadata']['name'] == 'control-room-trial-reset':
        sys.stdout.write(d['data']['reset.sh'])
" <<<"$out")
grep -q '"expired":' <<<"$script"
grep -q 'EXPIRED" = "false"' <<<"$script"

# Generated shell inside generated YAML. Removed on the failing path too, so
# a syntax error does not also leave a stray file in the working tree.
printf '%s' "$script" > .trial-reset-check.sh
bash -n .trial-reset-check.sh || { rm -f .trial-reset-check.sh; exit 1; }
rm -f .trial-reset-check.sh

# The reset is a browser-session route, not a token route. Without
# X-CSRF-Token the Gateway answers 403 - the same code it gives for a reset
# attempted before expiry, which is what makes dropping the header so easy
# to misdiagnose as "the endpoint is just refusing us". Check the header on
# the reset call itself, not merely somewhere in the file: the device-status
# call carries one too, and would otherwise cover for its absence.
joined=$(sed -e :a -e '/\\$/N; s/\\\n//; ta' <<<"$script")
reset_cmd=$(grep -E '\-X POST .*\$GATEWAY_URL/data/api/v1/trial' <<<"$joined" || true)
if [ -z "$reset_cmd" ] || ! grep -q 'X-CSRF-Token' <<<"$reset_cmd"; then
  echo "the reset POST must carry X-CSRF-Token or the Gateway answers 403" >&2
  exit 1
fi
# And the code has to redeem the token the challenge returned, not the one
# the first redirect carried. Reusing the first one lands back on the login
# form with a 200 and no session, and the next request is simply a 401.
grep -q 'NEWTOKEN' <<<"$script"

# The admin password is mounted and piped in on stdin. curl's argv is
# readable from /proc and shows up in any process listing or core dump, so
# -d or --data "<password>" would leak it to anyone on the node.
grep -q 'ADMIN_PASSWORD_FILE' <<<"$script"
grep -q -- '--data-binary @-' <<<"$script"
if grep -qE "curl[^|]*-d .*PASSWORD" <<<"$script"; then
  echo "the challenge body must go in on stdin; -d puts the password in argv" >&2
  exit 1
fi
# And never as an environment value, which would write it into the pod spec
# for anyone who can describe the Deployment and every manifest scraper that
# walks past. Only the _FILE form is allowed.
if grep -qE '^[[:space:]]+- name: [A-Z_]*PASSWORD$' <<<"$out"; then
  echo "the password belongs in a mounted Secret, not in the pod spec" >&2
  exit 1
fi

# The Secret reference has to track the subchart's own naming. When it does
# not, the pod fails with CreateContainerConfigError on every restart and
# nobody notices until the trial has already lapsed.
renamed=$(helm template control-room "$root/charts/hub/control-room" --set ignition.fullnameOverride=scada)
grep -q 'secretName: scada-gateway-admin-password' <<<"$renamed"

# Out of the ambient mesh on purpose, while the namespace stays enrolled.
# Through the waypoint, the licence clock fails whenever the waypoint does,
# and a maintenance pod polling every minute becomes a permanent extra node
# in the Kiali graph the demo is built on.
grep -q 'istio.io/dataplane-mode: none' <<<"$out"

# A script change has to roll the pod, or the old script keeps running and
# the fix looks like it did nothing.
grep -q 'checksum/script:' <<<"$out"

# Off must mean off: a licensed Gateway has no trial to reset, and this
# would sit there POSTing at it forever.
off=$(helm template control-room "$root/charts/hub/control-room" --set trialReset.enabled=false)
if grep -q 'control-room-trial-reset' <<<"$off"; then
  echo "trialReset.enabled=false must render neither the Deployment nor the script" >&2
  exit 1
fi

echo "render-control-room: ok"
