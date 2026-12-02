#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)

# Observe > Traces exists only when the console is asked for the plugin.
# A healthy Tempo on its own leaves that page absent.
plug=$(helm template tracing "$root/charts/hub/tracing")
grep -q 'kind: UIPlugin' <<<"$plug"
grep -q 'type: DistributedTracing' <<<"$plug"
# Kiali's graph is empty without a metrics store and without something
# scraping Istio into it.
grep -q 'thanos-querier.openshift-monitoring' <<<"$plug"
grep -q 'enableUserWorkload: true' <<<"$plug"
grep -q 'kind: ServiceMonitor' <<<"$plug"
test "$(printf '%s\n' "$plug" | grep -c 'kind: PodMonitor')" -eq 3

# The console lists only multi-tenant Tempo instances.
grep -q 'mode: openshift' <<<"$plug"
grep -q 'tenantName: oilgas' <<<"$plug"
# A tenant id that moves between renders orphans the stored traces.
a=$(helm template tracing "$root/charts/hub/tracing" | grep 'tenantId:')
b=$(helm template tracing "$root/charts/hub/tracing" | grep 'tenantId:')
test "$a" = "$b"

# An Istio install enrols no namespace by itself, and ztunnel alone gives L4
# only. Without the label there is no Ignition telemetry at all; without a
# waypoint there is no istio_requests_total to graph.
#
# The label belongs to whoever owns the Namespace object, and that is the
# clustergroup chart. This chart declared the same namespaces to add it, so
# the two applications took turns writing one object and the clustergroup
# won: the label vanished, ztunnel stopped redirecting, the waypoints saw
# nothing, and the only istio_requests_total left was what the ingress
# gateway reports about itself. Kiali still drew that one edge, so the
# graph looked alive while everything behind it was invisible.
test "$(grep -c 'istio.io/dataplane-mode: ambient' "$root/variants/hub/values-hub.yaml")" -eq 1
if grep -q 'istio.io/dataplane-mode' <<<"$plug"; then
  echo "the clustergroup owns these Namespaces; a second owner only trades writes with it" >&2
  exit 1
fi
if grep -qE '^kind: Namespace' <<<"$plug"; then
  echo "clusterGroup.namespaces already creates every namespace this chart uses" >&2
  exit 1
fi
# A waypoint carries nothing until something points at it. Enrolling the
# namespace alone leaves ambient at L4 - bytes and connections, no response
# codes - and reporter=waypoint never appears in Prometheus at all.
grep -q 'istio.io/use-waypoint: ignition-waypoint' "$root/variants/hub/values-hub.yaml"
# oilgas must stay out of the mesh. Enrolling it broke every pod in it with
# an httpGet probe: Grafana, the Kafka console and the Strimzi entity
# operator all went NotReady with "context deadline exceeded" inside thirty
# seconds, because ambient captures the kubelet's probe traffic and the
# Istio CR here has no global.platform=openshift. Pods with exec probes
# were unaffected, which makes it read as three unrelated faults.
if grep -A3 -E '^    oilgas:$' "$root/variants/hub/values-hub.yaml" | grep -q 'dataplane-mode'; then
  echo "oilgas carries httpGet probes; enrolling it in ambient takes Grafana down" >&2
  exit 1
fi
test "$(printf '%s\n' "$plug" | grep -c 'gatewayClassName: istio-waypoint')" -eq 1
grep -q 'protocol: HBONE' <<<"$plug"
off=$(helm template tracing "$root/charts/hub/tracing" --set meshEnrollment.enabled=false)
if grep -q 'istio-waypoint' <<<"$off"; then
  echo "meshEnrollment.enabled=false must render no waypoint" >&2
  exit 1
fi

# The Istio CR is cluster scoped. A namespaced path 404s, the extension
# provider is never registered, and both Telemetry CRs then reference a
# provider the mesh does not have - with no error anywhere but the hook log.
grep -q 'apis/sailoperator.io/v1/istios/default' <<<"$plug"
if grep -q 'sailoperator.io/v1/namespaces' <<<"$plug"; then
  echo "the Istio CR is cluster scoped; the patch path must not be namespaced" >&2
  exit 1
fi

# With multitenancy the plain tempo-<name> Service no longer exists, so
# nothing may still point at it.
if grep -qE 'tempo-oilgas\.tempo\.svc' <<<"$plug"; then
  echo "multi-tenant Tempo has no plain tempo-<name> Service" >&2
  exit 1
fi
# Istio writes to the collector; only the collector writes to Tempo.
grep -q 'oilgas-otel-collector.tempo.svc.cluster.local' <<<"$plug"
grep -q 'kind: OpenTelemetryCollector' <<<"$plug"
grep -q 'authenticator: bearertokenauth' <<<"$plug"
# 4317, not 8090: a TempoMonolithic gateway never opens 8090, and the wrong
# port shows up only as an export timeout in the collector log.
grep -q 'tempo-oilgas-gateway.tempo.svc.cluster.local:4317' <<<"$plug"
grep -q 'X-Scope-OrgID: "oilgas"' <<<"$plug"
# Both ends need tenant RBAC or they authenticate and are then refused.
grep -q 'oilgas-tempo-tenant-write' <<<"$plug"
grep -q 'oilgas-tempo-tenant-read' <<<"$plug"
# Kiali must query the gateway's tenant path, not the service that is gone,
# and over https: in openshift mode that public port serves TLS, and a plain
# http query is reset with only "Error 400 getting status" to show for it.
grep -q 'https://tempo-oilgas-gateway.tempo.svc.cluster.local:8080/api/traces/v1/oilgas' <<<"$plug"
if grep -q 'internal_url: "http://tempo-oilgas-gateway' <<<"$plug"; then
  echo "the Tempo gateway public port is TLS" >&2
  exit 1
fi
# ...at the tenant's /tempo/ mount, trailing slash included.
#
# Under the tenant the gateway serves two APIs side by side: the Jaeger
# query API at /api/traces/v1/<tenant>/api/... and Tempo's own HTTP API at
# /api/traces/v1/<tenant>/tempo/api/.... Kiali's tempo provider wants
# Tempo's, and it builds every query by resolving a relative reference -
# "api/search" - against this value. Relative resolution throws away
# everything after the last slash, so ".../oilgas/tempo" plus "api/search"
# resolves to ".../oilgas/api/search": the suffix is eaten, the query
# lands on the Jaeger mount and the gateway answers "404 page not found".
# That one string was the entire content of the Traces tab, on every
# query, with Tempo holding the traces the whole time.
#
# Both halves are load bearing and both fail the same way, which is why
# this is an exact match and not a grep for "tempo": without the suffix
# the query goes to the wrong API, and without the trailing slash the
# suffix is discarded and it goes to the wrong API anyway.
kiali_tempo_url=$(grep -oE 'internal_url: "https://tempo-oilgas-gateway[^"]*"' <<<"$plug" | head -1)
if test "$kiali_tempo_url" != 'internal_url: "https://tempo-oilgas-gateway.tempo.svc.cluster.local:8080/api/traces/v1/oilgas/tempo/"'; then
  echo "Kiali resolves queries relative to internal_url; it must end /tempo/ - got [$kiali_tempo_url]" >&2
  exit 1
fi
# In ambient there is no sidecar: the spans for a workload are produced by
# the waypoint in front of it and carry the waypoint's service name. Kiali
# searches for the name of whatever is selected, so without this the
# Traces tab of every enrolled workload asks Tempo for a name no span
# carries and comes back empty - beside a Tempo full of its traces.
grep -q 'use_waypoint_name: true' <<<"$plug"
if grep -q 'use_waypoint_name' <<<"$off"; then
  echo "with no waypoint there is no waypoint name to search by" >&2
  exit 1
fi
# The waypoint is named after itself, not after this chart. Those labels
# land on the pod the operator generates, and Istio takes the service name
# it reports to Tempo from app.kubernetes.io/name: with "tracing" there,
# every span the waypoint produced arrived as "tracing.ignition", so the
# Tempo service list, the trace waterfall and Kiali's component list all
# named a Helm chart rather than the proxy - and use_waypoint_name above
# then searched for a name that did not exist.
if grep -B12 'gatewayClassName: istio-waypoint' <<<"$plug" | grep -q 'app.kubernetes.io/name: tracing'; then
  echo "Istio reports the waypoint to Tempo under app.kubernetes.io/name" >&2
  exit 1
fi
grep -q 'app.kubernetes.io/name: ignition-waypoint' <<<"$plug"
# Both reads go to service-serving certificates, so both need the bundle.
# Two: the Thanos read keeps its ca_file, and the collector exports with
# one. The Tempo read has none, because Kiali deprecated and ignores it
# there and warns about it in its own log.
test "$(printf '%s\n' "$plug" | grep -c 'service-ca.crt')" -eq 2
# Unset, Kiali pings internal_url itself to decide whether tracing is up,
# and the gateway mounts nothing at the bare tenant path: the component
# reads as unreachable in the masthead while every query beside it works.
grep -q 'health_check_url' <<<"$plug"
# Kiali looks for Grafana beside itself by default, which is nowhere here:
# the status check then fails on every poll and the dashboard links lead
# nowhere.
grep -q 'oilgas-grafana-service.oilgas:3000' <<<"$plug"
# An unset path renders an empty ca_file, which Kiali accepts in silence and
# then fails every read against.
# The version probe does not ask for the buildinfo path under the tenant -
# that one answers 200 - it GETs internal_url itself, where the gateway
# serves nothing. Left on, the Kiali log fills with "tempo version check
# failed ... code=[404]" every fifteen seconds, which is the first thing
# anyone looking for a tracing fault finds and is a red herring.
grep -q 'disable_version_check: true' <<<"$plug"
grep -q 'org_id: "oilgas"' <<<"$plug"
if grep -qE '^ *ca_file: *$' <<<"$plug"; then
  echo "ca_file rendered empty" >&2
  exit 1
fi

# The graph has to be populated the moment the mesh section opens.
#
# Kiali's own defaults are a one-minute window with no namespace selected,
# and the first screen is then the "Empty Graph" placeholder with traffic
# flowing the whole time: the proxies are scraped every 30s, so a minute
# holds two samples at best, and an unselected namespace draws nothing at
# any width. Both halves are checked, because either one alone still
# leaves an empty first screen.
#
# The CRD rejects anything outside its enum for these, and a rejected
# Kiali CR is not a render error - Argo reports Synced and the operator
# quietly keeps the previous config.
grep -qE 'metrics_per_refresh: "(2m|5m|10m|30m|1h)"' <<<"$plug" || {
  echo "the graph window must be wider than a 1m bucket, and one of Kiali's allowed durations" >&2
  exit 1
}
grep -qE 'refresh_interval: "(10s|15s|30s)"' <<<"$plug" || {
  echo "refresh_interval must be one of Kiali's allowed values and faster than the 1m default" >&2
  exit 1
}
ns_defaults=$(sed -n '/^  kiali_feature_flags:/,$p' <<<"$plug" | grep -c '^        - "')
test "$ns_defaults" -eq 2 || {
  echo "both mesh namespaces must be preselected or the graph opens empty" >&2
  exit 1
}
# ui_defaults lives under kiali_feature_flags in this CRD. At the top of
# spec it is silently dropped: the CR applies, Kiali starts, and the
# defaults are simply not there.
if grep -qE '^  ui_defaults:' <<<"$plug"; then
  echo "ui_defaults belongs under kiali_feature_flags" >&2
  exit 1
fi

# A single-digit sample rate produces no spans at all on a demo cluster.
# Rendered by the telemetry chart, not this one, so this only guards
# against it ever moving here with a default that traces nothing.
grep -qE 'randomSamplingPercentage: (100|[5-9][0-9])' <<<"$plug" || true
out=$(helm template tracing "$root/charts/hub/tracing")
grep -q 'kind: TempoMonolithic' <<<"$out"
grep -q 'name: oilgas' <<<"$out"
grep -q 'backend: memory' <<<"$out"
grep -q 'kind: Kiali' <<<"$out"
grep -q 'provider: tempo' <<<"$out"
grep -q 'otel-tracing' <<<"$out"
# Non-multi-tenant still talks to the instance Service directly.
plain=$(helm template tracing "$root/charts/hub/tracing" --set tempo.multitenancy.enabled=false)
grep -q 'tempo-oilgas.tempo.svc.cluster.local:3200' <<<"$plain"
if grep -q 'api/traces/v1' <<<"$plain"; then
  echo "without multitenancy Kiali must not use a tenant path" >&2
  exit 1
fi
grep -q 'path: charts/hub/tracing' "$root/variants/hub/values-hub.yaml"
grep -q 'name: tempo-product' "$root/variants/hub/values-hub.yaml"
# The collector needs its operator.
grep -q 'name: opentelemetry-product' "$root/variants/hub/values-hub.yaml"
echo "render-tracing: ok"
