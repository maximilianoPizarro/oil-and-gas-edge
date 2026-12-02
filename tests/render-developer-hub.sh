#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
chart="$root/charts/hub/developer-hub"
issuer=https://sso.apps.example.com/realms/oilgas

out=$(helm template developer-hub "$chart" --namespace developer-hub \
  --set keycloak.issuerURL="$issuer" \
  --set rhdh.host=developer-hub.apps.example.com)

# Federated login against the same realm as the HMI.
printf '%s\n' "$out" | grep -q "metadataUrl: \"${issuer}/.well-known/openid-configuration\""
printf '%s\n' "$out" | grep -q 'signInPage: oidc'
# The popup sign-in flow keeps state in a session. Without this key
# /oidc/start answers 500 "authentication requires session support", which
# looks like a Keycloak fault and is not one.
#
# Anchored to the session block on purpose. The subchart's own app-config
# carries the same "secret: ${BACKEND_SECRET}" line under
# backend.auth.externalAccess, so an unanchored grep over the whole render
# stays green even with auth.session deleted outright.
printf '%s\n' "$out" | grep -A1 '^      session:$' | grep -q '^        secret: \${BACKEND_SECRET}$'
printf '%s\n' "$out" | grep -q 'clientSecret: ${KEYCLOAK_CLIENT_SECRET}'
printf '%s\n' "$out" | grep -q 'name: KEYCLOAK_CLIENT_SECRET'
printf '%s\n' "$out" | grep -q 'host: developer-hub.apps.example.com'

# The sign-in resolver matches on the catalog User entity, so that entity
# has to ship with the chart. Without it the browser returns from Keycloak
# and the sign-in fails with no hint that an entity is what is missing.
printf '%s\n' "$out" | grep -q 'kind: User'
printf '%s\n' "$out" | grep -q 'email: "operator@oilgas.local"'

# Only resolvers the generic oidc module registers are valid. An unknown
# name does not degrade: the auth plugin refuses to start and takes the
# whole backend down, so the Hub never serves a page at all.
for r in $(printf '%s\n' "$out" | sed -n 's/^ *- resolver: \(.*\)$/\1/p' | sort -u); do
  case "$r" in
    emailMatchingUserEntityProfileEmail|emailLocalPartMatchingUserEntityName|emailMatchingUserEntityAnnotation) ;;
    *) echo "sign-in resolver ${r} is not provided by the oidc module" >&2; exit 1 ;;
  esac
done

# The architecture graph: the entities and the relations between them.
printf '%s\n' "$out" | grep -q 'kind: System'
printf '%s\n' "$out" | grep -q 'kind: Domain'
for c in control-room device-events wellpad-north compressor-station pipeline-segment hmi-kiosk; do
  printf '%s\n' "$out" | grep -q "name: ${c}$"
done
printf '%s\n' "$out" | grep -q 'providesApis:'
printf '%s\n' "$out" | grep -q 'dependsOn:'

# Topology and the Kubernetes tab read live workloads with this identity.
printf '%s\n' "$out" | grep -q 'backstage-community-plugin-topology'
printf '%s\n' "$out" | grep -q 'backstage-plugin-kubernetes-backend'
printf '%s\n' "$out" | grep -q 'name: K8S_SA_TOKEN'
printf '%s\n' "$out" | grep -q 'plural: virtualmachines'
printf '%s\n' "$out" | grep -q 'kind: ClusterRole'

# The upstream chart names its own ConfigMap <release>-app-config. Reusing
# any <release>-* name here silently replaces one of its objects: the pod
# then mounts a ConfigMap missing the key the subPath asks for, which lands
# as a directory, and the backend exits with EISDIR before logging anything
# about configuration.
printf '%s\n' "$out" | grep -q 'name: oilgas-hub-app-config'
printf '%s\n' "$out" | grep -q 'name: oilgas-hub-catalog'
# Exactly one object may carry the upstream name. Two means this chart took
# it as well, and the later one wins on apply.
test "$(printf '%s\n' "$out" | grep -c '^  name: developer-hub-app-config$')" -eq 1

# The assistant sidecar expects a model endpoint this pattern does not ship.
if printf '%s\n' "$out" | grep -q 'name: lightspeed-core'; then
  echo "intelligent assistant sidecar must stay off" >&2
  exit 1
fi

# An unset issuer has to stop the render. Defaulting it produces a Hub whose
# login redirects to a host that does not exist.
if helm template developer-hub "$chart" --namespace developer-hub >/dev/null 2>&1; then
  echo "empty keycloak.issuerURL must fail the render" >&2
  exit 1
fi
# TechDocs. Every entity that carries the annotation must have a matching
# mkdocs site in the repository, or the Docs tab reports the documentation
# as missing rather than simply absent.
root_dir="$root/docs/techdocs"
refs=$(printf '%s\n' "$out" | grep -o 'docs/techdocs/[a-z0-9-]*"' | tr -d '"' | awk -F/ '{print $3}' | sort -u)
test -n "$refs"
for e in $refs; do
  test -f "$root_dir/$e/mkdocs.yml" || { echo "no mkdocs.yml for $e" >&2; exit 1; }
  test -f "$root_dir/$e/docs/index.md" || { echo "no docs/index.md for $e" >&2; exit 1; }
  # The Hub image has mkdocs and material but not techdocs-core, so naming
  # that plugin fails the build inside the Hub.
  if grep -q 'techdocs-core' "$root_dir/$e/mkdocs.yml"; then
    echo "$e names techdocs-core, which the Hub image does not have" >&2
    exit 1
  fi
done
printf '%s
' "$out" | grep -q 'builder: local'

# The Kubernetes plugin ignores the cluster caFile for its own HTTPS client,
# so without this every call to kubernetes.default.svc fails with
# "self-signed certificate in certificate chain" and each Topology tab shows
# a fetch error rather than workloads.
printf '%s
' "$out" | grep -q 'NODE_EXTRA_CA_CERTS' 

# The Kafka cluster and its topics are Strimzi custom resources: the plugin
# resolves them to nothing unless both the config and the RBAC name them.
printf '%s
' "$out" | grep -q 'plural: kafkas'
printf '%s
' "$out" | grep -q 'apiGroups: \[kafka.strimzi.io\]'

echo "render-developer-hub: ok"
