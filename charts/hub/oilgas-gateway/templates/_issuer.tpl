{{/*
OIDC issuer URL of the Keycloak realm.

This comes from values only. An earlier version preferred a `lookup` of the
live Keycloak Route, which never fires: Argo CD renders with `helm template`
and no cluster connection, so `lookup` always returns an empty value. The
Route branch only ever ran in local render tests, so the cluster silently
kept the values fallback even when it pointed at a host that does not exist.

Set oidc.issuerURL to https://<keycloak route host>/realms/<realm>.
`oc get route -n keycloak keycloak -o jsonpath='{.spec.host}'` prints the
host; scripts/prepare-cluster.sh compares it against this value.
*/}}
{{- define "oilgas-gateway.issuer" -}}
{{- $issuer := .Values.oidc.issuerURL | default "" | trim -}}
{{- if not $issuer -}}
{{- fail "oidc.issuerURL is empty. Set it to https://<keycloak route host>/realms/oilgas." -}}
{{- end -}}
{{- $issuer -}}
{{- end -}}
