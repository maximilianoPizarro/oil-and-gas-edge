"""Generate the TechDocs sites the Developer Hub catalog points at.

Each entity that carries backstage.io/techdocs-ref needs its own mkdocs site:
an mkdocs.yml and a docs/ tree. Run from the repository root:

    python tools/gen-techdocs.py

The configs use techdocs-core, which is what gives a page the Backstage
chrome - the nav, the admonition styling, the heading anchors - rather than
a bare Material site dropped inside a frame.

An earlier version of this file claimed the Hub image did not ship that
plugin and that asking for it would fail the build. That was wrong, and it
had quietly cost all seven sites their theme. The image carries a Python
virtualenv at /opt/techdocs-venv whose mkdocs registers techdocs-core as an
entry point, and a build inside the running pod with
`plugins: [techdocs-core]` produces a complete site:

    oc exec -n developer-hub deploy/developer-hub -- \
      /opt/techdocs-venv/bin/python -c \
      "from importlib.metadata import entry_points; \
       print([e.name for e in entry_points(group='mkdocs.plugins')])"

Run from the repository root:

    python tools/gen-techdocs.py
"""

import io
import os

ROOT = "docs/techdocs"


def write(entity, title, body):
    d = os.path.join(ROOT, entity)
    os.makedirs(os.path.join(d, "docs"), exist_ok=True)
    io.open(os.path.join(d, "mkdocs.yml"), "w", encoding="utf-8", newline="\n").write(
        "site_name: {}\n"
        "theme:\n"
        "  name: material\n"
        "plugins:\n"
        "  - techdocs-core\n"
        "nav:\n"
        "  - Overview: index.md\n".format(title)
    )
    io.open(os.path.join(d, "docs", "index.md"), "w", encoding="utf-8", newline="\n").write(body)
    print("wrote", entity)


write("oil-and-gas-edge", "Oil and Gas Edge", """# Oil and Gas Edge

A control-room Ignition Gateway on an OpenShift hub, talking to field sites that
run Red Hat Device Edge. This page is the map; each component has its own.

## How a reading reaches an operator

1. A Programmable Device Simulator on the control-room Gateway produces tag
   values. The three simulators are configuration resources staged onto the
   Gateway data volume before it starts, not something registered over the API.
2. The device events bridge publishes samples onto the Kafka topics
   `oilgas.devices.<site>` and `oilgas.devices.events`.
3. An operator opens the HMI at `ignition.<cluster domain>`. That name resolves
   to the OpenShift router, which passes the connection through to the
   Connectivity Link Gateway, which asks Keycloak for a login.

## The two logins people trip over

Keycloak only opens the public door. Once inside, the Ignition configuration
console asks again, for its own `admin` user. They are unrelated accounts, and
neither one is the OpenShift login.

    bash scripts/credentials.sh

prints every account with its password, read from Secrets at run time.

## Field sites are a separate layer

A VirtualMachine in `Running` is not yet a site in the control room. Each guest
still has to finish the cloud-init that installs MicroShift and Ignition Edge
and opens the outgoing Gateway Network connection, and that needs RHEL
repositories reachable from the guest.

## Where to look when something is missing

| Symptom | Start at |
| --- | --- |
| No devices in the Ignition console | Device Simulators |
| The HMI returns 503 | Control Room Gateway |
| No Kafka topics filling | Device Events Bridge |
| A site never connects | that site's own page |
""")

write("control-room", "Control Room Gateway", """# Control Room Gateway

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
""")

write("device-events", "Device Events Bridge", """# Device Events Bridge

A publisher in the `oilgas` namespace. Every five seconds it writes a sample to
the per-site Kafka topics and to the aggregate stream.

## Topics

| Topic | Contents |
| --- | --- |
| `oilgas.devices.wellpad-north` | well-pad readings |
| `oilgas.devices.compressor-station` | compression readings |
| `oilgas.devices.pipeline-segment` | pipeline readings |
| `oilgas.devices.events` | every site, one stream |

The tag names match the simulator programs on the control-room Gateway, so a
value in the HMI and a value on a topic refer to the same thing.

## Checking it

    oc get pods -n oilgas -l app.kubernetes.io/name=device-events
    oc get kafkatopic -n oilgas

The Streams console at `kafka-console.<cluster domain>` shows messages arriving.
It authenticates with your OpenShift login.

## What it is not

It does not read from the field sites. It stands in for the telemetry path so
the Kafka side of the pattern has traffic without waiting for the guests to
finish bootstrapping.
""")

SITES = [
    ("wellpad-north", "Well Pad North", "An upstream well pad",
     "wellhead pressure, flow rate, tank level"),
    ("compressor-station", "Compressor Station", "A midstream compression station",
     "suction pressure, discharge pressure, vibration"),
    ("pipeline-segment", "Pipeline Segment", "A pipeline segment",
     "line pressure, temperature, leak indicator"),
]

for site, title, role, tags in SITES:
    write(site, title, """# {title}

{role}. A RHEL virtual machine on OpenShift Virtualization in the `oilgas-edge`
namespace, running Red Hat Device Edge (MicroShift) with Ignition Edge on top.

Simulated tags: {tags}.

## Running is not the same as connected

The VirtualMachine reaching `Running` only means the guest booted. It becomes a
site in the control room once cloud-init has installed and started MicroShift,
installed Ignition Edge through Helm, and opened an outgoing Gateway Network
connection to `control-room-gan:8060`.

The first of those needs RHEL repositories reachable from the guest. Until all
three finish, **Config, Networking, Gateway Network** in the control room shows
nothing for this site, and that is expected rather than a fault.

    oc get vmi -n oilgas-edge {site}
    oc get vm -n oilgas-edge {site}

## Certificates

The site holds a client certificate issued by the device certificate authority,
pushed to Vault and projected back into `oilgas-edge`. cloud-init writes it onto
the guest. When the certificate is not there yet, cloud-init writes a
placeholder instead, and the bootstrap script reports that in the guest log
rather than failing.

## Disk

The root disk is cloned from the cluster `rhel9` DataSource. The DataVolume asks
CDI to populate immediately: the default storage class binds
`WaitForFirstConsumer`, and without that request CDI waits for a pod while Argo
CD waits for the volume to go healthy, so no virtual machine is ever created.
""".format(title=title, role=role, tags=tags, site=site))

write("hmi-kiosk", "HMI Kiosk", """# HMI Kiosk

A Firefox virtual machine in `oilgas-edge`, pointed at the control-room Gateway.
It is what a wall-mounted screen in a control room would be.

## What it is not

It runs no Ignition, holds no device certificate, and does not join the Gateway
Network. It is a browser. If you are looking for a site that should appear under
Gateway Network, this is not one of them: the three field sites are.

It is deliberately kept out of the field-site list in the catalog for that
reason. Entities from that list are tagged `device-edge` and declared to consume
the Gateway Network API, and none of that is true here.

## Checking it

    oc get vmi -n oilgas-edge hmi-kiosk

Open the console from Virtualization, VirtualMachines in the OpenShift console.
The guest user is `cloud-user`; `scripts/credentials.sh` prints its password.
""")

print("done")
