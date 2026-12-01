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

echo "render-device-edge: ok"
