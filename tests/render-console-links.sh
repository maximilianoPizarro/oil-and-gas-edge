#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(helm template console-links "$root/charts/hub/console-links" \
  --set links.ignition-hmi.href=https://ignition.apps.example.com)

# links is a map so that one override merges instead of replacing the whole
# set. If it ever goes back to a list, this count drops to one.
test "$(printf '%s\n' "$out" | grep -c '^kind: ConsoleLink')" -eq 6
printf '%s\n' "$out" | grep -q 'section: "Oil and Gas Edge"'
printf '%s\n' "$out" | grep -q 'href: "https://ignition.apps.example.com"'
printf '%s\n' "$out" | grep -q 'text: "Developer Hub"'

# Every icon has to be embedded. A link to a file on the internet leaves the
# menu with broken images on a cluster with no outbound access, and ties the
# console to whatever host is serving the logo.
test "$(printf '%s\n' "$out" | grep -c 'imageURL: "data:image/')" -eq 6
if printf '%s\n' "$out" | grep -q 'imageURL: "http'; then
  echo "console link icons must be embedded, not fetched" >&2
  exit 1
fi

# A missing icon file has to stop the render rather than produce a link with
# an empty image.
if helm template console-links "$root/charts/hub/console-links" \
  --set links.ignition-hmi.icon=does-not-exist.svg >/dev/null 2>&1; then
  echo "missing icon file must fail the render" >&2
  exit 1
fi

off=$(helm template console-links "$root/charts/hub/console-links" \
  --set links.ignition-hmi.enabled=false)
test "$(printf '%s\n' "$off" | grep -c '^kind: ConsoleLink')" -eq 5
echo "render-console-links: ok"
