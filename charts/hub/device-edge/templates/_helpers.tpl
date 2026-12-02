{{/*
Red Hat Subscription Manager registration for a guest, as a cloud-init
module.

The golden image these VMs clone is a stock RHEL cloud image, and a stock
RHEL guest is not registered. An unregistered RHEL guest has no enabled dnf
repositories at all - not a reduced set, none - so every package step in
both cloud-inits fails with:

  Error: There are no enabled repositories in "/etc/yum.repos.d", ...

cloud-init then marks package_update_upgrade_install failed, and because
that aborts the run, runcmd never reaches a usable state either. The first
install of this pattern hit exactly that: MicroShift, podman, firefox and
Xorg were all absent, and `cloud-init status` read "error" on all four VMs
while the VMs themselves looked perfectly healthy from the cluster side.

So registration is the gate on everything the guests install. It is off by
default because the key is a credential and this file is in git.

Pass it at install time instead of committing it:

  helm upgrade ... \
    --set guestSubscription.enabled=true \
    --set guestSubscription.org=<ORG-ID> \
    --set guestSubscription.activationKey=<KEY>

or register by hand afterwards and re-run the bootstrap script, which is
what the guests print when they find no repositories.
*/}}
{{- define "device-edge.rhSubscription" -}}
{{- if .Values.guestSubscription.enabled }}
rh_subscription:
  activation-key: {{ .Values.guestSubscription.activationKey | quote }}
  org: {{ .Values.guestSubscription.org | quote }}
  auto-attach: true
{{- if .Values.guestSubscription.repos }}
  enable-repo:
{{- range .Values.guestSubscription.repos }}
    - {{ . | quote }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
