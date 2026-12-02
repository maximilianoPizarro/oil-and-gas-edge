#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
chart="$root/charts/hub/developer-hub"
issuer=https://sso.apps.example.com/realms/oilgas

out=$(helm template developer-hub "$chart" --namespace developer-hub \
  --set keycloak.issuerURL="$issuer" \
  --set rhdh.host=developer-hub.apps.example.com)

# Federated login against the same realm as the HMI.
grep -q "metadataUrl: \"${issuer}/.well-known/openid-configuration\"" <<<"$out"
grep -q 'signInPage: oidc' <<<"$out"
# The popup sign-in flow keeps state in a session. Without this key
# /oidc/start answers 500 "authentication requires session support", which
# looks like a Keycloak fault and is not one.
#
# Anchored to the session block on purpose. The subchart's own app-config
# carries the same "secret: ${BACKEND_SECRET}" line under
# backend.auth.externalAccess, so an unanchored grep over the whole render
# stays green even with auth.session deleted outright.
printf '%s\n' "$out" | grep -A1 '^      session:$' | grep -q '^        secret: \${BACKEND_SECRET}$'
grep -q 'clientSecret: ${KEYCLOAK_CLIENT_SECRET}' <<<"$out"
grep -q 'name: KEYCLOAK_CLIENT_SECRET' <<<"$out"
grep -q 'host: developer-hub.apps.example.com' <<<"$out"

# The sign-in resolver matches on the catalog User entity, so that entity
# has to ship with the chart. Without it the browser returns from Keycloak
# and the sign-in fails with no hint that an entity is what is missing.
grep -q 'kind: User' <<<"$out"
grep -q 'email: "operator@oilgas.local"' <<<"$out"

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
grep -q 'kind: System' <<<"$out"
grep -q 'kind: Domain' <<<"$out"
for c in control-room device-events wellpad-north compressor-station pipeline-segment hmi-kiosk; do
  grep -q "name: ${c}$" <<<"$out"
done
grep -q 'providesApis:' <<<"$out"
grep -q 'dependsOn:' <<<"$out"

# Topology and the Kubernetes tab read live workloads with this identity.
grep -q 'backstage-community-plugin-topology' <<<"$out"
grep -q 'backstage-plugin-kubernetes-backend' <<<"$out"
grep -q 'name: K8S_SA_TOKEN' <<<"$out"
grep -q 'plural: virtualmachines' <<<"$out"
grep -q 'kind: ClusterRole' <<<"$out"

# A field site is a VirtualMachine, and Topology works out what it is running
# by walking VirtualMachine -> VirtualMachineInstance -> virt-launcher pod.
# Ask for the machines alone and the walk stops at the first hop: every site
# draws as a bare icon with no pod ring and no status, which reads as a site
# that is down while the VM is in fact Running. Both halves matter - the
# plugin has to be told the resource exists and the identity has to be
# allowed to read it - and either half missing produces the same empty node.
grep -q 'plural: virtualmachineinstances' <<<"$out" || {
  echo "kubernetes.customResources omits virtualmachineinstances: field-site Topology nodes render with no workload" >&2
  exit 1
}
grep -A1 'apiGroups: \[kubevirt.io\]' <<<"$out" | grep -q 'virtualmachineinstances' || {
  echo "the k8s-reader ClusterRole does not grant virtualmachineinstances" >&2
  exit 1
}

# The upstream chart names its own ConfigMap <release>-app-config. Reusing
# any <release>-* name here silently replaces one of its objects: the pod
# then mounts a ConfigMap missing the key the subPath asks for, which lands
# as a directory, and the backend exits with EISDIR before logging anything
# about configuration.
grep -q 'name: oilgas-hub-app-config' <<<"$out"
grep -q 'name: oilgas-hub-catalog' <<<"$out"
# Exactly one object may carry the upstream name. Two means this chart took
# it as well, and the later one wins on apply.
test "$(printf '%s\n' "$out" | grep -c '^  name: developer-hub-app-config$')" -eq 1

# The assistant sidecar expects a model endpoint this pattern does not ship.
if grep -q 'name: lightspeed-core' <<<"$out"; then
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
  # techdocs-core is what gives a page the Backstage chrome - the nav, the
  # admonition styling, the heading anchors - instead of a bare Material
  # site sitting inside a frame.
  #
  # This assertion used to require the opposite. The belief was that the Hub
  # image shipped mkdocs and material but not techdocs-core, and it was
  # wrong: the image carries a virtualenv at /opt/techdocs-venv whose mkdocs
  # registers techdocs-core as an entry point, and a build inside the
  # running pod with `plugins: [techdocs-core]` produces a complete site.
  # The wrong belief was written into tools/gen-techdocs.py, repeated in the
  # chart comment, and then pinned here, so all seven sites rendered
  # unthemed and the test guaranteed they stayed that way.
  if ! grep -q 'techdocs-core' "$root_dir/$e/mkdocs.yml"; then
    echo "$e does not name techdocs-core, so it renders without the Backstage theme" >&2
    exit 1
  fi
done
grep -q 'builder: local' <<<"$out"

# TechDocs in-page search. Every documentation page mounts a "Search within
# <doc>" box, and it fires one query on mount with types[0]=techdocs. The Hub
# image bundles the software-catalog collator and nothing else, so techdocs is
# not a registered document type, and the search router does not ignore an
# unknown type - its query schema is
#   types: z.array(z.string().refine(t => Object.keys(types).includes(t)))
# and a failed parse is an InputError, which is HTTP 400. So a missing
# collator is not an empty result list, it is an error on every page, and the
# backend log shows nothing: the router logs the request only after the schema
# parses. Tie the collator to the annotation that causes the box to exist.
if grep -q 'backstage.io/techdocs-ref' <<<"$out"; then
  grep -q 'search-backend-module-techdocs' <<<"$out" || {
    echo "entities carry techdocs-ref but no techdocs search collator ships: in-page search answers 400 on every page" >&2
    exit 1
  }
  # A plugin entry renders whether or not it is turned on, and a disabled one
  # leaves the document type unregistered - the same 400, with the package
  # name sitting in the ConfigMap looking correct.
  grep -B1 'search-backend-module-techdocs' <<<"$out" | grep -q '^    - enabled: true$' || {
    echo "techdocs search collator is listed but not enabled: the document type stays unregistered and in-page search still answers 400" >&2
    exit 1
  }
fi

# Every dynamic plugin pulled from the overlay registry has to name the same
# Backstage build. That registry publishes one tag per Backstage release, so a
# tag that does not exist is not a degraded plugin: the install-dynamic-plugins
# init container fails the download, the pod never leaves Init, and the Hub is
# down rather than missing a feature.
# sed -n rather than grep -o on purpose: grep exits 1 when it matches nothing,
# and under pipefail that aborts the whole assignment instead of reaching the
# check below.
bs=$(sed -n 's#.*rhdh-plugin-export-overlays/[^:]*:bs_\([0-9.]*\)__.*#\1#p' <<<"$out" | sort -u)
if test -z "$bs" || test "$(wc -l <<<"$bs")" -ne 1; then
  echo "overlay plugins must all name one Backstage build, found: $(tr '\n' ' ' <<<"$bs")" >&2
  exit 1
fi

# The collator reads each entity's built search_index.json, and with
# builder: local a site is only on disk once somebody has opened it. The first
# run after a restart therefore indexes nothing, and at the upstream
# ten-minute cadence a page opened during a walkthrough stays unsearchable for
# most of it. Anchored to the nesting: a bare "schedule:" elsewhere in the
# render would satisfy a loose grep while the collator still ran at the
# default cadence.
cfg=$(sed -e 's/[[:space:]]*#.*$//' -e '/^[[:space:]]*$/d' <<<"$out")
grep -A3 '^    search:$' <<<"$cfg" | grep -q '^          schedule:$' || {
  echo "search.collators.techdocs.schedule is missing or not nested under search.collators.techdocs" >&2
  exit 1
}

# The Kubernetes plugin ignores the cluster caFile for its own HTTPS client,
# so without this every call to kubernetes.default.svc fails with
# "self-signed certificate in certificate chain" and each Topology tab shows
# a fetch error rather than workloads.
grep -q 'NODE_EXTRA_CA_CERTS' <<<"$out"

# The Kafka cluster and its topics are Strimzi custom resources: the plugin
# resolves them to nothing unless both the config and the RBAC name them.
grep -q 'plural: kafkas' <<<"$out"
grep -q 'apiGroups: \[kafka.strimzi.io\]' <<<"$out"

echo "render-developer-hub: ok"
