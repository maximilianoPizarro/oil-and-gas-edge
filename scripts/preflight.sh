#!/usr/bin/env bash
# Checks the cluster-side assumptions this pattern makes, before install.
#
# Every failure below has already cost a full install once. They share a
# shape: the pattern reports Synced and Healthy while quietly doing nothing,
# so there is no symptom to chase later. Run this first.
#
#   bash scripts/preflight.sh          report only, non-zero exit on error
#   bash scripts/preflight.sh --fix    also remove duplicate OperatorGroups
set -uo pipefail

FIX=0
[ "${1:-}" = "--fix" ] && FIX=1

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
values_hub="${repo_root}/variants/hub/values-hub.yaml"

errors=0
warnings=0

red()   { printf '\033[31mFAIL\033[0m  %s\n' "$1"; errors=$((errors + 1)); }
amber() { printf '\033[33mWARN\033[0m  %s\n' "$1"; warnings=$((warnings + 1)); }
green() { printf '\033[32m  ok\033[0m  %s\n' "$1"; }
note()  { printf '        %s\n' "$1"; }
head2() { printf '\n== %s\n' "$1"; }

if ! command -v oc >/dev/null 2>&1; then
  echo "oc is required" >&2
  exit 1
fi
if ! oc whoami >/dev/null 2>&1; then
  echo "Not logged in. Run oc login first." >&2
  exit 1
fi

echo "Cluster: $(oc whoami --show-server 2>/dev/null)"

# ---------------------------------------------------------------------------
# 1. Duplicate OperatorGroups
#
# A namespace with two OperatorGroups puts every CSV in it into
# TooManyOperatorGroups, and OLM stops reconciling that operator. It keeps
# running on whatever spec it last applied, so nothing looks broken. When it
# happens to openshift-gitops-operator, the ARGOCD_CLUSTER_CONFIG_NAMESPACES
# value in the Subscription never reaches the Deployment, Argo CD stays in
# namespaced mode, and every chart holding a cluster-scoped resource fails
# with "can not be managed when in namespaced mode".
#
# The pattern creates one OperatorGroup per entry under clusterGroup
# namespaces. Declaring a namespace that another install already owns is
# what produces the duplicate. Use operatorGroup: false for those.
# ---------------------------------------------------------------------------
head2 "Duplicate OperatorGroups"
dupes=$(oc get operatorgroup -A --no-headers -o custom-columns='NS:.metadata.namespace' 2>/dev/null \
  | sort | uniq -d)
if [ -z "${dupes}" ]; then
  green "every namespace has at most one OperatorGroup"
else
  for ns in ${dupes}; do
    names=$(oc get operatorgroup -n "${ns}" --no-headers -o custom-columns='N:.metadata.name' 2>/dev/null | tr '\n' ' ')
    red "namespace ${ns} has multiple OperatorGroups: ${names}"
    note "set operatorGroup: false for ${ns} under clusterGroup.namespaces"
    if [ "${FIX}" = 1 ]; then
      # Keep the OperatorGroup OLM is already using: the one carrying
      # olm.providedAPIs. Drop the others.
      keep=$(oc get operatorgroup -n "${ns}" \
        -o jsonpath='{range .items[?(@.metadata.annotations.olm\.providedAPIs)]}{.metadata.name}{"\n"}{end}' 2>/dev/null | head -n 1)
      [ -z "${keep}" ] && keep=$(echo "${names}" | awk '{print $1}')
      for og in ${names}; do
        [ "${og}" = "${keep}" ] && continue
        note "removing OperatorGroup ${ns}/${og} (keeping ${keep})"
        oc delete operatorgroup -n "${ns}" "${og}" >/dev/null 2>&1 \
          && note "removed ${ns}/${og}" || note "could not remove ${ns}/${og}"
      done
    fi
  done
fi

# ---------------------------------------------------------------------------
# 2. GitOps is allowed to manage cluster-scoped resources
# ---------------------------------------------------------------------------
head2 "GitOps cluster-scoped access"
gitops_ns=openshift-gitops-operator
csv=$(oc get csv -n "${gitops_ns}" --no-headers -o custom-columns='N:.metadata.name,P:.status.phase' 2>/dev/null \
  | awk '/openshift-gitops-operator/ {print $1" "$2; exit}')
if [ -z "${csv}" ]; then
  amber "no openshift-gitops-operator CSV in ${gitops_ns}"
else
  csv_name=${csv%% *}
  csv_phase=${csv##* }
  if [ "${csv_phase}" = "Succeeded" ]; then
    green "CSV ${csv_name} is ${csv_phase}"
  else
    red "CSV ${csv_name} is ${csv_phase}"
    note "reason: $(oc get csv -n "${gitops_ns}" "${csv_name}" -o jsonpath='{.status.reason}' 2>/dev/null)"
    note "OLM stopped reconciling it, so Subscription changes are not applied"
  fi
fi

cfg_ns=$(oc get deploy -n "${gitops_ns}" openshift-gitops-operator-controller-manager \
  -o jsonpath='{range .spec.template.spec.containers[*].env[?(@.name=="ARGOCD_CLUSTER_CONFIG_NAMESPACES")]}{.value}{end}' 2>/dev/null)
case "${cfg_ns}" in
  '*')
    green "ARGOCD_CLUSTER_CONFIG_NAMESPACES=* on the running operator" ;;
  '')
    red "ARGOCD_CLUSTER_CONFIG_NAMESPACES is unset on the running operator"
    note "charts with a ClusterIssuer, ClusterRole or SCC will fail to sync" ;;
  *)
    red "ARGOCD_CLUSTER_CONFIG_NAMESPACES=${cfg_ns} on the running operator"
    note "the pattern's ArgoCD namespace is not in that list, so it stays namespaced"
    note "compare with: oc get subscription -n ${gitops_ns} openshift-gitops-operator -o jsonpath='{.spec.config.env}'" ;;
esac

# ---------------------------------------------------------------------------
# 3. Secrets backend
#
# Nothing in the clustergroup chart installs Vault, and the Red Hat External
# Secrets operator ships without an ExternalSecretsConfig, so no controller
# runs until one exists. An ExternalSecret with no controller has no status
# at all, and Argo CD waits on it forever inside its sync wave.
# ---------------------------------------------------------------------------
head2 "Secrets backend"
if oc get pods -n vault --no-headers 2>/dev/null | grep -q .; then
  green "Vault pods are present in namespace vault"
else
  amber "no Vault pods in namespace vault"
  note "expected after sync; the vault application in values-hub.yaml deploys it"
fi

if oc get externalsecretsconfig cluster >/dev/null 2>&1; then
  green "ExternalSecretsConfig/cluster exists"
else
  amber "no ExternalSecretsConfig/cluster, so the ESO controller is not running"
  note "the openshift-external-secrets application in values-hub.yaml creates it"
fi

if oc get clustersecretstore vault-backend >/dev/null 2>&1; then
  green "ClusterSecretStore/vault-backend exists"
else
  amber "no ClusterSecretStore/vault-backend"
  note "every ExternalSecret in this pattern resolves against that name"
fi

# ---------------------------------------------------------------------------
# 4. Keycloak placement
#
# A KeycloakRealmImport is reconciled only by the operator owning the
# Keycloak CR, and only in that CR's own namespace. A wrong pair imports
# nothing and still reports the application Synced and Healthy.
# ---------------------------------------------------------------------------
head2 "Keycloak"
kc=$(oc get keycloak -A --no-headers -o custom-columns='NS:.metadata.namespace,N:.metadata.name' 2>/dev/null | head -n 1)
if [ -z "${kc}" ]; then
  red "no Keycloak CR on this cluster"
  note "oilgas-identity has nothing to import its realm into"
else
  kc_ns=$(echo "${kc}" | awk '{print $1}')
  kc_name=$(echo "${kc}" | awk '{print $2}')
  green "Keycloak CR is ${kc_ns}/${kc_name}"

  want_ns=$(awk '/^    oilgas-identity:/,/^    device-certs:/' "${values_hub}" \
    | awk '/- name: keycloak.namespace/{getline; print $2}' | tr -d '"' | tail -n 1)
  want_name=$(awk '/^    oilgas-identity:/,/^    device-certs:/' "${values_hub}" \
    | awk '/- name: keycloak.name$/{getline; print $2}' | tr -d '"' | tail -n 1)
  app_ns=$(awk '/^    oilgas-identity:/,/^    device-certs:/' "${values_hub}" \
    | awk '/^      namespace:/{print $2; exit}')

  if [ "${want_ns}" = "${kc_ns}" ] && [ "${want_name}" = "${kc_name}" ] && [ "${app_ns}" = "${kc_ns}" ]; then
    green "values-hub.yaml oilgas-identity matches that CR"
  else
    red "values-hub.yaml oilgas-identity points at ${want_ns:-?}/${want_name:-?} (application namespace ${app_ns:-?})"
    note "set namespace, keycloak.namespace and keycloak.name to ${kc_ns} / ${kc_name}"
  fi

  kc_host=$(oc get route -n "${kc_ns}" -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.spec.host}{"\n"}{end}' 2>/dev/null \
    | awk '$1 == "keycloak" {print $2; exit}')
  [ -z "${kc_host}" ] && kc_host=$(oc get keycloak -n "${kc_ns}" "${kc_name}" -o jsonpath='{.spec.hostname.hostname}' 2>/dev/null)
  domain=$(oc get ingresses.config.openshift.io cluster -o jsonpath='{.spec.domain}' 2>/dev/null)
  want_sub=$(sed -n "s|.*value: 'https://\([^.]*\)\.{{ \.Values\.global\.localClusterDomain }}/realms/.*|\1|p" "${values_hub}" | head -n 1)

  if [ -z "${kc_host}" ]; then
    amber "no Keycloak Route host found in namespace ${kc_ns}"
  elif [ -z "${want_sub}" ]; then
    amber "could not read oidc.issuerURL out of values-hub.yaml; Keycloak is at ${kc_host}"
  elif [ "${kc_host}" = "${want_sub}.${domain}" ]; then
    green "oidc.issuerURL resolves to the live Keycloak host ${kc_host}"
  else
    red "oidc.issuerURL resolves to ${want_sub}.${domain}, but Keycloak is at ${kc_host}"
    note "login redirects to a host that does not exist"
    note "set oilgas-gateway oidc.issuerURL to https://${kc_host}/realms/oilgas"
  fi

  # The gateway and Developer Hub each carry their own copy of the issuer.
  # They are clients of the same realm, so a copy that drifts breaks one
  # login while the other keeps working, which is hard to read from either.
  # Count lines, not words: each host still carries the unexpanded
  # {{ .Values.global.localClusterDomain }} and its spaces at this point.
  issuers=$(sed -n "s|.*value: 'https://\([^']*\)/realms/[^']*'.*|\1|p" "${values_hub}" | sort -u)
  if [ "$(printf '%s\n' "${issuers}" | grep -c .)" -gt 1 ]; then
    red "values-hub.yaml has more than one Keycloak issuer host: $(printf '%s' "${issuers}" | tr '\n' ' ')"
    note "the gateway and the Developer Hub must point at the same realm"
  else
    green "every issuerURL in values-hub.yaml names the same Keycloak host"
  fi
fi

# ---------------------------------------------------------------------------
# 4b. Kiali reads metrics as its own service account
#
# The operator names that account after itself, not after the Kiali CR, so a
# role bound to the wrong name leaves Kiali with 403 from Thanos. The graph
# then fails to load and the only sign is one line in Kiali's own log.
# ---------------------------------------------------------------------------
head2 "Kiali service account"
kiali_pod=$(oc get pods -n istio-system --no-headers 2>/dev/null | awk '/^kiali-/ {print $1; exit}')
if [ -z "${kiali_pod}" ]; then
  amber "no Kiali pod in istio-system yet"
else
  live_sa=$(oc get pod -n istio-system "${kiali_pod}" -o jsonpath='{.spec.serviceAccountName}' 2>/dev/null)
  want_sa=$(awk '/^  kialiServiceAccount:/ {print $2; exit}' "${repo_root}/charts/hub/tracing/values.yaml")
  if [ "${live_sa}" = "${want_sa}" ]; then
    green "tracing kialiServiceAccount matches the running pod (${live_sa})"
  else
    red "tracing kialiServiceAccount is ${want_sa:-unset}, but Kiali runs as ${live_sa}"
    note "the monitoring and Tempo tenant roles are bound to an account Kiali never uses"
  fi
fi

# ---------------------------------------------------------------------------
# 5. CRDs the charts depend on
# ---------------------------------------------------------------------------
head2 "Required CRDs"
for crd in \
  oidcpolicies.extensions.kuadrant.io \
  tlspolicies.kuadrant.io \
  kialis.kiali.io \
  ossmconsoles.kiali.io \
  tempostacks.tempo.grafana.com \
  grafanadashboards.grafana.integreatly.org \
  kafkas.kafka.strimzi.io \
  keycloakrealmimports.k8s.keycloak.org \
  virtualmachines.kubevirt.io \
  datavolumes.cdi.kubevirt.io \
  clusterissuers.cert-manager.io
do
  if oc get crd "${crd}" >/dev/null 2>&1; then
    green "${crd}"
  else
    amber "${crd} is missing"
  fi
done

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
printf '\n'
if [ "${errors}" -gt 0 ]; then
  printf 'preflight: %d error(s), %d warning(s)\n' "${errors}" "${warnings}"
  [ "${FIX}" = 0 ] && printf 'Re-run with --fix to remove duplicate OperatorGroups.\n'
  exit 1
fi
printf 'preflight: no errors, %d warning(s)\n' "${warnings}"
printf 'Warnings about Vault, ESO or CRDs clear themselves once the pattern syncs.\n'
exit 0
