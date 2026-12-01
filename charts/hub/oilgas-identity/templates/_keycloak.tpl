{{/*
Namespace and name of the Keycloak CR that owns the realm.

These come from values only. An earlier version fell back to a `lookup` of
the live cluster, which never fires: Argo CD renders with `helm template`
and no cluster connection, so `lookup` always returns an empty value. The
fallback only ever ran in local render tests, which hid a realm import that
was being written to a namespace with no Keycloak in it. A realm import is
reconciled only by the operator that owns the Keycloak CR, and only in that
CR's own namespace, so a wrong pair imports nothing while Argo CD still
reports the application Synced and Healthy.

Find the real pair with `oc get keycloak -A` and set it in values-hub.yaml.
*/}}
{{- define "oilgas-identity.placement" -}}
{{- $ns := .Values.keycloak.namespace | default "" | trim -}}
{{- $name := .Values.keycloak.name | default "" | trim -}}
{{- if or (eq $ns "") (eq $name "") -}}
{{- fail "keycloak.namespace and keycloak.name must both be set. Run `oc get keycloak -A` and use that namespace and name." -}}
{{- end -}}
{{- printf "%s %s" $ns $name -}}
{{- end -}}
