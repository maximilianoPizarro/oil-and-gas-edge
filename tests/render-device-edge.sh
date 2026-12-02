#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(helm template device-edge "$root/charts/hub/device-edge" \
  --set rhelImage.url=https://mirror.example/rhel-9-kvm.qcow2 \
  --set kiosk.enabled=false)
printf '%s\n' "$out" | grep -q 'https://mirror.example/rhel-9-kvm.qcow2'
# The Vault ExternalSecret is off by default. Leaving it on without a loaded
# Vault parks the application on sync wave 1 and no VM is ever created.
if printf '%s\n' "$out" | grep -q 'kind: ExternalSecret'; then
  echo "rhelImage.vault must be off by default" >&2
  exit 1
fi
vaulted=$(helm template device-edge "$root/charts/hub/device-edge" \
  --set rhelImage.vault.enabled=true --set kiosk.enabled=false)
printf '%s\n' "$vaulted" | grep -q 'kind: ExternalSecret'
printf '%s\n' "$vaulted" | grep -q 'secret/data/global/rhel-guest-image'
if printf '%s\n' "$out" | grep -q 'example.invalid'; then
  echo "placeholder image URL still rendered" >&2
  exit 1
fi
if printf '%s\n' "$out" | grep -q 'kind: DataSource'; then
  echo "explicit image URL must not clone the cluster DataSource" >&2
  exit 1
fi
# Three field VMs, kiosk off.
test "$(printf '%s\n' "$out" | grep -c 'kind: VirtualMachine')" -eq 3
printf '%s\n' "$out" | grep -q 'GAN target control-room-gan.ignition.svc.cluster.local:8060'

empty=$(helm template device-edge "$root/charts/hub/device-edge" --set kiosk.enabled=false)
printf '%s\n' "$empty" | grep -q 'kind: DataSource'
printf '%s\n' "$empty" | grep -q 'name: rhel9'
printf '%s\n' "$empty" | grep -q 'namespace: openshift-virtualization-os-images'
if printf '%s\n' "$empty" | grep -q '^[[:space:]]*http:'; then
  echo "empty image URL must clone the DataSource, not import over HTTP" >&2
  exit 1
fi
# WaitForFirstConsumer storage plus a later sync wave for the VM is a
# deadlock: CDI waits for a pod to mount the volume, Argo waits for the
# volume to go healthy before creating that pod, and no virtual machine is
# ever created. Three sites here because the kiosk is off in this render.
test "$(printf '%s
' "$empty" | grep -c 'storage.bind.immediate.requested: \"true\"')" -eq 3
test "$(printf '%s
' "$out" | grep -c 'storage.bind.immediate.requested: \"true\"')" -eq 3

# $out and $empty are both rendered with the kiosk off, so the kiosk
# assertions need their own render.
full=$(helm template device-edge "$root/charts/hub/device-edge")

# The kiosk needs something to draw on. The rhel9 cloud image ships no
# display server, so firefox alone plus graphical.target left the unit
# restarting for ever against a DISPLAY nothing provides.
printf '%s
' "$full" | grep -q '/usr/bin/xinit'
printf '%s
' "$full" | grep -q 'systemctl set-default multi-user.target'
if printf '%s
' "$full" | grep -q 'set-default graphical.target'; then
  echo "nothing here reaches graphical.target; the VM would wait on a display manager" >&2
  exit 1
fi

# Nothing may be installed by default. The golden image is a stock RHEL
# cloud image, which is not registered, and an unregistered RHEL guest has
# no enabled dnf repositories at all - so a packages list fails the whole
# cloud-init module and takes runcmd down with it. That is what happened on
# the first install: no MicroShift, no podman, no browser, and `cloud-init
# status` reading error on every VM while the cluster showed them Running.
#
# Checked against the parsed cloud-config, not with grep: the guests print
# the dnf command an operator should run by hand, so the package names do
# legitimately appear in the text.
python -c "
import sys, yaml
seen = 0
for d in yaml.safe_load_all(sys.stdin):
    if not d or d.get('kind') != 'Secret':
        continue
    ud = (d.get('stringData') or {}).get('userdata')
    if not ud:
        continue
    cc = yaml.safe_load(ud)
    seen += 1
    for key in ('packages', 'package_upgrade', 'rh_subscription'):
        if key in cc:
            sys.exit('%s: %r must be gated behind guestSubscription' %
                     (d['metadata']['name'], key))
if seen != 4:
    sys.exit('expected 4 cloud-configs, saw %d' % seen)
" <<<"$full"
# Both guests must say why, rather than leaving a VM that looks broken.
test "$(printf '%s\n' "$full" | grep -c 'subscription-manager register')" -eq 4
# And the kiosk must not enable a unit whose ExecStart does not exist:
# systemd would restart it every 5 seconds for the life of the VM.
printf '%s\n' "$full" | grep -q 'kiosk not installed, missing'

# With registration configured, the package steps come back.
reg=$(helm template device-edge "$root/charts/hub/device-edge" \
  --set guestSubscription.enabled=true \
  --set guestSubscription.org=12345 \
  --set guestSubscription.activationKey=unit-test-key)
printf '%s\n' "$reg" | grep -q 'rh_subscription:'
printf '%s\n' "$reg" | grep -q 'activation-key: "unit-test-key"'
printf '%s\n' "$reg" | grep -q 'xorg-x11-server-Xorg'
# MicroShift is not in the base RHEL repos; without these two the install
# resolves nothing even on a registered guest.
printf '%s\n' "$reg" | grep -q 'rhocp-4.19-for-rhel-9-x86_64-rpms'
# The key is a credential and values.yaml is in git.
grep -A4 '^guestSubscription:' "$root/charts/hub/device-edge/values.yaml" | grep -q 'activationKey: ""'

# The field Gateway gets its simulator as a configuration resource too. The
# configuration API takes only a hand-minted token, and its resource is
# named device rather than devices, so the obvious URL answers 404 anyway.
printf '%s
' "$full" | grep -q 'ProgrammableSimulatorDevice'
printf '%s
' "$full" | grep -q 'stage-device'
if printf '%s
' "$full" | grep -q 'X-Ignition-API-Token: '; then
  echo "the edge must not post devices to the configuration API" >&2
  exit 1
fi

# Every guest script is generated shell inside generated YAML, where an
# unterminated heredoc or a stray quote is easy to introduce and invisible
# until a VM boots. Parse the cloud-config and syntax-check all of them.
python -c "
import sys, yaml, subprocess, os
# Drain stdin before spawning anything. safe_load_all is lazy, and a
# subprocess inherits this stdin and eats whatever is still buffered, so
# the later documents silently disappear from the loop.
docs = [d for d in yaml.safe_load_all(sys.stdin.read()) if d]
checked = 0
for d in docs:
    if d.get('kind') != 'Secret':
        continue
    ud = (d.get('stringData') or {}).get('userdata')
    if not ud:
        continue
    cc = yaml.safe_load(ud)   # also proves the cloud-config itself parses
    for f in cc.get('write_files', []):
        if not f['path'].endswith('.sh'):
            continue
        p = '.oilgas-script-check.sh'
        open(p, 'w', newline=chr(10)).write(f['content'])
        rc = subprocess.run(['bash', '-n', p], stdin=subprocess.DEVNULL).returncode
        os.remove(p)
        if rc:
            sys.exit('syntax error in ' + f['path'])
        checked += 1
if checked != 5:
    sys.exit('expected all 5 guest scripts to be checked, saw %d' % checked)
" <<<"$full"

echo "render-device-edge: ok"
