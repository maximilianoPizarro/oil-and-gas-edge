# Control Room Gateway

Ignition 8.3 Standard, a StatefulSet in the `ignition` namespace. It serves the
Gateway web application and accepts Gateway Network connections from every field
site. There is no Perspective project in this pattern, so live process data is
read from Config / OPC UA / Devices rather than an operator screen.

## What it exposes

| Service | Port | Used by |
| --- | --- | --- |
| `control-room-http` | 8088 | the Connectivity Link HTTPRoute |
| `control-room-gan` | 8060 | field sites dialling in over Gateway Network |
| `control-room` | headless | the StatefulSet itself |

The chart adds the two non-headless Services deliberately: the subchart's own
Service is headless, which makes a poor Gateway backend.

## Why the HMI can return 503 while everything reads healthy

The Gateway Service is a LoadBalancer, so it answers on a cloud load balancer
hostname. The URL this pattern publishes, `ignition.<cluster domain>`, is a name
the `*.apps` wildcard resolves to the OpenShift router instead. With no Route
for that host the router has no backend and returns its own `HTTP/1.0 503`,
while the Gateway behind the load balancer is perfectly fine.

Nothing in the Gateway, the HTTPRoutes, the TLSPolicy or the OIDCPolicy shows
this: they all read `Accepted`. The chart ships a passthrough Route, which has
to be passthrough because the Gateway terminates TLS itself and selects its
listener on SNI.

    oc get route -n oilgas oilgas-gateway
    oc get svc -n oilgas oilgas-gateway-istio

## Logging in

Two separate accounts, in this order: the Keycloak realm user, asked for by
Connectivity Link; then Ignition's own `admin`, asked for by the configuration
console, whose password is in Secret `control-room-gateway-admin-password`.

## Running as UID 2003

The Ignition image runs as UID and GID 2003, outside the namespace range, so the
chart ships its own SecurityContextConstraints and binds it with a
ClusterRoleBinding. A namespace RoleBinding is not enough for a cluster-scoped
resource, and the cluster policy controller does not always materialise
`system:openshift:scc:<name>` for a custom SCC, so the chart owns that role too.
