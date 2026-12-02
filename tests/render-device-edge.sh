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
' "$full" | grep -q 'xorg-x11-server-Xorg'
printf '%s
' "$full" | grep -q '/usr/bin/xinit'
printf '%s
' "$full" | grep -q 'set-default, multi-user.target'
if printf '%s
' "$full" | grep -q 'set-default, graphical.target'; then
  echo "nothing here reaches graphical.target; the VM would wait on a display manager" >&2
  exit 1
fi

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

# The guest bootstrap is generated shell inside generated YAML, where an
# unterminated heredoc is easy to introduce and invisible until a VM boots.
python -c "
import sys, yaml, subprocess, os
docs = [d for d in yaml.safe_load_all(sys.stdin)
        if d and d.get('kind') == 'Secret' and 'wellpad' in d['metadata']['name']]
cc = yaml.safe_load(docs[0]['stringData']['userdata'])
for f in cc['write_files']:
    if f['path'].endswith('oilgas-bootstrap-edge.sh'):
        p = '.oilgas-boot-check.sh'
        open(p, 'w', newline=chr(10)).write(f['content'])
        rc = subprocess.run(['bash', '-n', p]).returncode
        os.remove(p)
        sys.exit(rc)
sys.exit('bootstrap script not found in cloud-init')
" <<<"$full"

echo "render-device-edge: ok"
