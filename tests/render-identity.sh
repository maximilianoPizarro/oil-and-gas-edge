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
# Declaring pkce.code.challenge.method makes Keycloak demand PKCE, which
# the Connectivity Link OIDCPolicy does not send. The login then loops with
# "Missing parameter: code_challenge_method".
if printf '%s\n' "$out" | grep -qE '^[[:space:]]*pkce\.code\.challenge\.method:'; then
  echo "the OIDCPolicy sends no code_challenge; do not require PKCE" >&2
  exit 1
fi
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
if printf '%s\n' "$off" | grep -q 'name: oilgas-operator'; then
  echo "disabled operator user still rendered a Secret" >&2
  exit 1
fi

# The Developer Hub client secret has to be byte-identical in the realm
# import and in the Secret the Hub reads, or the OIDC handshake fails after
# the Keycloak redirect with nothing in either log explaining why.
hub=$(helm template oilgas-identity "$root/charts/hub/oilgas-identity" \
  --set realm.host=ignition.apps.example.com \
  --set realm.developerHub.host=developer-hub.apps.example.com \
  --set realm.developerHub.clientSecret=s3cr3t-fixture)
printf '%s\n' "$hub" | grep -q 'name: developer-hub-oidc'
printf '%s\n' "$hub" | grep -q 'client-secret: "s3cr3t-fixture"'
printf '%s\n' "$hub" | grep -q 'secret: "s3cr3t-fixture"'
printf '%s\n' "$hub" | grep -q 'https://developer-hub.apps.example.com/api/auth/oidc/handler/frame'
# Exactly three: the Secret the Hub reads, the copy beside Keycloak that
# the reconcile Job mounts, and the client entry in the realm itself. All
# three have to carry the same bytes or the OIDC handshake fails.
test "$(printf '%s\n' "$hub" | grep -c 's3cr3t-fixture')" -eq 3

# A realm import only ever creates, so anything that has to converge on a
# cluster whose realm already exists needs the reconcile Job. Without it the
# Developer Hub client is simply absent and its login says "Client not
# found", while the import Job reports Complete and Argo reports Healthy.
printf '%s\n' "$hub" | grep -q 'argocd.argoproj.io/hook: PostSync'
printf '%s\n' "$hub" | grep -q 'name: oilgas-realm-reconcile'
printf '%s\n' "$hub" | grep -q 'pkce.code.challenge.method'
noRec=$(helm template oilgas-identity "$root/charts/hub/oilgas-identity" \
  --set realm.host=ignition.apps.example.com \
  --set realm.reconcile.enabled=false)
if printf '%s\n' "$noRec" | grep -q 'oilgas-realm-reconcile'; then
  echo "realm.reconcile.enabled=false must render no Job" >&2
  exit 1
fi

noHub=$(helm template oilgas-identity "$root/charts/hub/oilgas-identity" \
  --set realm.host=ignition.apps.example.com \
  --set realm.developerHub.enabled=false)
if printf '%s\n' "$noHub" | grep -q 'developer-hub'; then
  echo "disabled Developer Hub client still rendered" >&2
  exit 1
fi
echo "render-identity: ok"
