#!/usr/bin/env bash
# Print the logins for this pattern. Requires an existing oc session.
# Passwords are read from Secrets at runtime and are not stored in git.
#
#   bash scripts/credentials.sh
set -uo pipefail

if ! command -v oc >/dev/null 2>&1; then
  echo "oc is required" >&2
  exit 1
fi
if ! oc whoami >/dev/null 2>&1; then
  echo "Not logged in. Run oc login first." >&2
  exit 1
fi

missing="(not created yet)"

secret_key() {
  local ns="$1" name="$2" key="$3"
  oc get secret -n "$ns" "$name" \
    -o go-template="$(printf '{{ index .data "%s" | base64decode }}' "$key")" 2>/dev/null || true
}

secret_ns() {
  oc get secret -A --field-selector "metadata.name=$1" \
    -o jsonpath='{.items[0].metadata.namespace}' 2>/dev/null || true
}

route_host() {
  oc get route -n "$1" "$2" -o jsonpath='{.spec.host}' 2>/dev/null || true
}

first_route_host() {
  local ns="$1"
  oc get route -n "$ns" -o jsonpath='{.items[0].spec.host}' 2>/dev/null || true
}

section() {
  printf '\n%s\n' "$1"
  printf '  URL       %s\n' "${2:-}"
  printf '  User      %s\n' "${3:-}"
  printf '  Password  %s\n' "${4:-$missing}"
  if [ -n "${5:-}" ]; then
    printf '            %s\n' "$5"
  fi
}

domain=$(oc get ingresses.config.openshift.io cluster -o jsonpath='{.spec.domain}' 2>/dev/null || true)
who=$(oc whoami 2>/dev/null || true)

echo "Cluster: $(oc whoami --show-server 2>/dev/null)"
echo "Logged in as: ${who}"
echo "Apps domain: ${domain:-unknown}"

# --- OpenShift --------------------------------------------------------------
console_host=$(route_host openshift-console console)
[ -z "$console_host" ] && console_host="console-openshift-console.${domain}"
kubeadmin_pw=$(secret_key kube-system kubeadmin password)
if [ -n "$kubeadmin_pw" ]; then
  section "OpenShift console" "https://${console_host}" "kubeadmin" "$kubeadmin_pw" \
    "Current session is ${who}. kubeadmin is the cluster bootstrap user."
else
  section "OpenShift console" "https://${console_host}" "$who" "(current oc session)" \
    "No kubeadmin Secret. This session is the cluster login."
fi

# --- GitOps -----------------------------------------------------------------
gitops_host=$(route_host openshift-gitops openshift-gitops-server)
[ -z "$gitops_host" ] && gitops_host="openshift-gitops-server.${domain}"
gitops_pw=$(secret_key openshift-gitops openshift-gitops-cluster admin.password)
[ -z "$gitops_pw" ] && gitops_pw=$(secret_key openshift-gitops argocd-initial-admin-secret password)
section "OpenShift GitOps" "https://${gitops_host}" "admin" "$gitops_pw"

# --- Keycloak admin ---------------------------------------------------------
kc_ns=$(oc get keycloak -A -o jsonpath='{.items[0].metadata.namespace}' 2>/dev/null || true)
kc_name=$(oc get keycloak -A -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
kc_host=""
kc_admin_user=""
kc_admin_pw=""
if [ -n "$kc_ns" ]; then
  kc_host=$(oc get route -n "$kc_ns" -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.spec.host}{"\n"}{end}' 2>/dev/null \
    | awk '$1 == "keycloak" {print $2; exit}')
  [ -z "$kc_host" ] && kc_host=$(oc get keycloak -n "$kc_ns" "$kc_name" -o jsonpath='{.spec.hostname.hostname}' 2>/dev/null || true)
  [ -z "$kc_host" ] && kc_host=$(first_route_host "$kc_ns")
  for admin_secret in keycloak-initial-admin "${kc_name}-initial-admin"; do
    kc_admin_user=$(secret_key "$kc_ns" "$admin_secret" username)
    kc_admin_pw=$(secret_key "$kc_ns" "$admin_secret" password)
    if [ -n "$kc_admin_pw" ]; then
      break
    fi
  done
fi
section "Keycloak admin" "https://${kc_host:-<keycloak-route>}/admin" \
  "${kc_admin_user:-temp-admin}" "${kc_admin_pw:-$missing}" \
  "CR ${kc_ns:-?}/${kc_name:-?}. This is the master realm, not realm oilgas."

# --- Realm oilgas, shared by the HMI door and Developer Hub -----------------
op_ns=$(secret_ns oilgas-operator)
[ -z "$op_ns" ] && op_ns="$kc_ns"
op_user=$(secret_key "$op_ns" oilgas-operator username)
op_pw=$(secret_key "$op_ns" oilgas-operator password)
[ -z "$op_user" ] && op_user="operator"
realm_url="https://${kc_host:-<keycloak-route>}/realms/oilgas"
section "Keycloak realm oilgas" "$realm_url" "$op_user" "$op_pw" \
  "Secret ${op_ns:-?}/oilgas-operator. This user opens Ignition and Developer Hub."

# --- Ignition ---------------------------------------------------------------
ign_host="ignition.${domain}"
ign_pw=$(secret_key ignition control-room-gateway-admin-password gateway-admin-password)
section "Ignition HMI (public door)" "https://${ign_host}" "$op_user" "$op_pw" \
  "Connectivity Link asks for the realm user first."
section "Ignition console" "https://${ign_host}" "admin" "$ign_pw" \
  "Second login. Gateway Network is Config, Networking, Gateway Network. Designer, Connections is a different page."

# --- Developer Hub ----------------------------------------------------------
hub_host=$(first_route_host developer-hub)
[ -z "$hub_host" ] && hub_host="developer-hub.${domain}"
section "Developer Hub" "https://${hub_host}" "$op_user" "$op_pw" \
  "Same realm user. The OIDC client secret is not a login."

# --- Grafana ----------------------------------------------------------------
graf_ns=$(oc get grafana.grafana.integreatly.org -A -o jsonpath='{.items[0].metadata.namespace}' 2>/dev/null || true)
graf_name=$(oc get grafana.grafana.integreatly.org -A -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
[ -z "$graf_ns" ] && graf_ns=oilgas
[ -z "$graf_name" ] && graf_name=oilgas-grafana
graf_host=$(route_host "$graf_ns" "${graf_name}-route")
[ -z "$graf_host" ] && graf_host=$(route_host "$graf_ns" "$graf_name")
[ -z "$graf_host" ] && graf_host="grafana.${domain}"
graf_user=""
graf_pw=""
graf_secret=""
if oc get ns "$graf_ns" >/dev/null 2>&1; then
  while read -r graf_secret; do
    [ -z "$graf_secret" ] && continue
    graf_user=$(secret_key "$graf_ns" "$graf_secret" GF_SECURITY_ADMIN_USER)
    graf_pw=$(secret_key "$graf_ns" "$graf_secret" GF_SECURITY_ADMIN_PASSWORD)
    if [ -n "$graf_pw" ]; then
      break
    fi
    graf_user=""
    graf_pw=""
  done < <(oc get secret -n "$graf_ns" -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null | awk '/admin-credentials$/')
fi
# Fully qualified on purpose. Two CRDs answer to "grafanas" on this
# cluster - the Grafana operator's and one from External Secrets - so the
# short name resolves to the wrong one and this silently returns nothing,
# leaving the reader hunting for a password Grafana does not ask for.
anon=$(oc get grafana.grafana.integreatly.org -n "$graf_ns" "$graf_name"   -o jsonpath='{.spec.config.auth\.anonymous.enabled}' 2>/dev/null || true)
anon_note=""
if [ "$anon" = "true" ]; then
  anon_note="Anonymous Viewer is enabled, so the dashboard opens without this password."
fi
section "Grafana" "https://${graf_host}" "${graf_user:-admin}" "${graf_pw:-$missing}" "$anon_note"

# --- Consoles that reuse the OpenShift login --------------------------------
kafka_host=$(oc get route -A -o jsonpath='{range .items[*]}{.spec.host}{"\n"}{end}' 2>/dev/null \
  | awk '/^kafka-console\./ {print; exit}')
[ -z "$kafka_host" ] && kafka_host="kafka-console.${domain}"
section "Streams console" "https://${kafka_host}" "$who" "(OpenShift login)"

kiali_host=$(route_host istio-system kiali)
[ -z "$kiali_host" ] && kiali_host=$(oc get route -A -o jsonpath='{range .items[*]}{.spec.host}{"\n"}{end}' 2>/dev/null \
  | awk '/^kiali/ {print; exit}')
[ -z "$kiali_host" ] && kiali_host="kiali-istio-system.${domain}"
section "Service Mesh console" "https://${kiali_host}" "$who" "(OpenShift login)"

# --- Field VM guest ---------------------------------------------------------
vm_pw=""
vm_names=""
if oc get ns oilgas-edge >/dev/null 2>&1; then
  while read -r cloudinit; do
    [ -z "$cloudinit" ] && continue
    vm_names="${vm_names}${vm_names:+, }${cloudinit%-cloudinit}"
    if [ -z "$vm_pw" ]; then
      userdata=$(secret_key oilgas-edge "$cloudinit" userdata)
      vm_pw=$(printf '%s\n' "$userdata" | awk -F: '/^[[:space:]]*cloud-user:/ {print substr($0, index($0, ":") + 1); exit}')
    fi
  done < <(oc get secret -n oilgas-edge -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null | awk '/-cloudinit$/')
fi
section "Field VM guest" "${vm_names:-wellpad-north, compressor-station, pipeline-segment, hmi-kiosk}" \
  "cloud-user" "${vm_pw:-$missing}" \
  "SSH on the guest. hmi-kiosk is Firefox only and does not join Gateway Network."

# --- Vault ------------------------------------------------------------------
# This was the only entry that always printed "(not created yet)", and the
# token had in fact existed since install. The search looked only in
# namespace vault, and nothing ever writes it there. `vault operator init`
# is run once by the framework's imperative job, which stores that command's
# whole JSON output - unseal keys and root token in a single blob - in
# Secret vaultkeys, in the imperative namespace beside the job rather than
# beside Vault. Resolve the namespace by Secret name so a cluster that
# renames it still works.
vault_token=""
vault_note=""
if oc get ns vault >/dev/null 2>&1; then
  vk_ns=$(secret_ns vaultkeys)
  if [ -n "$vk_ns" ]; then
    # One key holding JSON, not a key per value, so the token has to be cut
    # out of it. sed rather than jq: nothing else in this script needs jq
    # and it is not installed on a stock bastion.
    vault_token=$(secret_key "$vk_ns" vaultkeys vault_data_json \
      | sed -n 's/.*"root_token"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
    [ -n "$vault_token" ] && vault_note="Secret ${vk_ns}/vaultkeys, key vault_data_json, field root_token. The unseal keys are in that same JSON."
  fi

  # Flat keys next to Vault, from installs that predate the imperative job.
  if [ -z "$vault_token" ]; then
    for pair in \
      "vault-unseal-keys:rootToken" \
      "vault-unseal-keys:vault-root" \
      "vault-keys:rootToken" \
      "vault-init:root_token" \
      "vault-root:token"
    do
      vname=${pair%%:*}
      vkey=${pair#*:}
      vault_token=$(secret_key vault "$vname" "$vkey")
      if [ -n "$vault_token" ]; then
        vault_note="Secret vault/${vname} key ${vkey}."
        break
      fi
    done
  fi

  # The host is vault-vault.<domain>: the Route is named vault inside
  # namespace vault and OpenShift builds the host from both. The guess of
  # vault.<domain> printed a hostname that does not resolve.
  vault_host=$(route_host vault vault)
  [ -z "$vault_host" ] && vault_host="vault-vault.${domain}"

  if [ -n "$vault_token" ]; then
    section "Vault" "https://${vault_host}" "root" "$vault_token" "$vault_note"
  else
    # Only two of these three are "not created yet". Saying that for all of
    # them sent readers hunting for an init job that had already run and
    # succeeded, when the real answer was that the Secret is gone and the
    # token has to be reminted.
    vault_pod=$(oc get pods -n vault -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
    vault_inited=""
    [ -n "$vault_pod" ] && vault_inited=$(oc exec -n vault "$vault_pod" -- vault status -format=json 2>/dev/null \
      | sed -n 's/.*"initialized"[[:space:]]*:[[:space:]]*\(true\|false\).*/\1/p' | head -n 1)
    case "$vault_inited" in
      true)
        section "Vault" "https://${vault_host}" "root" "(not recoverable)" \
          "Vault is initialised, so a root token was issued at install, but no Secret on this cluster still holds it. Mint a new one with 'vault operator generate-root' and the unseal keys." ;;
      false)
        section "Vault" "https://${vault_host}" "root" "$missing" \
          "Vault is running but not initialised. The root token is issued by 'vault operator init', which the framework's vault-init job runs." ;;
      *)
        section "Vault" "https://${vault_host}" "root" "(unknown)" \
          "Could not reach Vault to tell whether it is initialised. The token belongs in Secret vaultkeys, key vault_data_json." ;;
    esac
  fi
fi
