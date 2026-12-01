#!/usr/bin/env bash
# Argo CD renders Helm with `helm template` and no cluster connection, so the
# `lookup` function always returns an empty value there. It does work on a
# direct `helm install`, which is what makes it dangerous: the render tests
# and a manual install exercise one branch while the cluster silently takes
# the other. That is how this pattern ended up importing a realm into an
# empty namespace and pointing OIDC at a host that did not exist, with every
# application still reporting Synced and Healthy.
#
# A `lookup` is allowed only where the empty branch is harmless and visible.
# Mark those with `argocd-lookup-ok` in a comment on the line above, and say
# in that comment what the cluster actually renders. Anything that decides
# placement, identity or a URL belongs in values-hub.yaml instead, where
# scripts/preflight.sh can check it against the live cluster.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)

status=0
while IFS= read -r hit; do
  file=${hit%%:*}
  rest=${hit#*:}
  line=${rest%%:*}
  prev=$((line - 1))
  if [ "${prev}" -ge 1 ] && sed -n "${prev}p" "${file}" | grep -q 'argocd-lookup-ok'; then
    continue
  fi
  echo "unmarked Helm lookup (always empty under Argo CD): ${file}:${line}" >&2
  status=1
done < <(grep -rn 'lookup[[:space:]]*"' "$root/charts" 2>/dev/null)

if [ "${status}" -ne 0 ]; then
  echo "Move the value into values-hub.yaml, or add an argocd-lookup-ok comment above it." >&2
  exit 1
fi
echo "no-cluster-lookup: ok"
