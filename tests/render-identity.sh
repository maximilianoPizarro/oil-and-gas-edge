#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(helm template oilgas-identity "$root/charts/hub/oilgas-identity" \
  --set realm.host=ignition.apps.example.com)
printf '%s\n' "$out" | grep -q 'kind: KeycloakRealmImport'
printf '%s\n' "$out" | grep -q 'keycloakCRName: keycloak'
printf '%s\n' "$out" | grep -q 'namespace: keycloak'
# An unset pair has to stop the render. Defaulting it silently writes the
# realm import into a namespace with no Keycloak, where nothing reconciles it
# and Argo CD still reports the application Synced and Healthy.
if helm template oilgas-identity "$root/charts/hub/oilgas-identity" \
  --set realm.host=ignition.apps.example.com \
  --set keycloak.name= >/dev/null 2>&1; then
  echo "empty keycloak.name must fail the render" >&2
  exit 1
fi
printf '%s\n' "$out" | grep -q 'username: operator'
printf '%s\n' "$out" | grep -q 'kind: Secret'
printf '%s\n' "$out" | grep -q 'name: oilgas-operator'
# The password stays in the cluster objects, not in git.
if printf '%s\n' "$out" | grep -q 'password: ""'; then
  echo "operator password rendered empty" >&2
  exit 1
fi
off=$(helm template oilgas-identity "$root/charts/hub/oilgas-identity" \
  --set realm.host=ignition.apps.example.com \
  --set realm.operatorUser.enabled=false)
if printf '%s\n' "$off" | grep -q 'kind: Secret'; then
  echo "disabled operator user still rendered a Secret" >&2
  exit 1
fi
echo "render-identity: ok"
