# Oil and Gas Edge

Validated Pattern for oil and gas. A control-room Ignition 8.3 Gateway on the OpenShift hub connects over Gateway Network to field sites. Each site is a RHEL virtual machine on OpenShift Virtualization running Red Hat Device Edge (MicroShift) and Ignition Edge. Mock devices are Ignition Programmable Device Simulators, staged onto the control-room Gateway as configuration resources before it starts. Their events are stored in Kafka. Operators reach the HMI through Red Hat Connectivity Link, with certificates and identity from the same ingredients as [rhbk-cert](https://github.com/maximilianoPizarro/rhbk-cert).

Repository: [maximilianoPizarro/oil-and-gas-edge](https://github.com/maximilianoPizarro/oil-and-gas-edge).

Full documentation: <https://maximilianopizarro.github.io/oil-and-gas-edge/> ([español](https://maximilianopizarro.github.io/oil-and-gas-edge/es/)).

Target hub: an RHDP / Field Content cluster from
[from-3scale-to-connectivity-link](https://github.com/maximilianoPizarro/from-3scale-to-connectivity-link).
That catalog already installs GitOps, Service Mesh, Connectivity Link, Red Hat Build of Keycloak, the External Secrets operator, OpenShift Virtualization, OpenTelemetry, Tempo and Grafana. This pattern does not install those again. It leaves a defined slot for Ansible Automation Platform on top, described under [Where Ansible Automation Platform fits](#where-ansible-automation-platform-fits).

It does install two things the catalog leaves out, because every `ExternalSecret` here depends on them: Hashicorp Vault, and the `ExternalSecretsConfig` plus `vault-backend` `ClusterSecretStore` that put the External Secrets operator to work. The `clustergroup` chart does not provide either on its own. GitOps replaces the Podman unit push from [hmi-demo](https://github.com/maximilianoPizarro/hmi-demo). Podman stays on the guest only as an image tool. Ignition Edge runs on MicroShift.

Sizing and the test checklist are in [docs/sizing.md](docs/sizing.md).

## Architecture

![Twenty-two products in seven labelled planes, each card carrying the product's official mark, its name, and what it does on this cluster. The planes are platform, application, access and identity, secrets, observability, developer experience, and automation. Automation is drawn apart, in gold, holding the one product the pattern does not install.](docs/images/product-map-en.png)

Twenty-two products across seven planes. Ansible Automation Platform is the one the pattern does not
install: it keeps the seam open instead, described under
[Where Ansible Automation Platform fits](#where-ansible-automation-platform-fits).

```text
operator laptop or hmi-kiosk (Firefox only)
    -> Connectivity Link Gateway -> Keycloak realm oilgas
    -> Ignition's own admin login -> Config / Gateway Network
Ignition control room -- Gateway Network --> MicroShift Ignition Edge (3 sites)
leak-indicator on Kafka --> Ansible Automation Platform job on that field VM (the day-2 slot)
Programmable Device Simulators --> Kafka topics oilgas.devices.<site>
Service Mesh -- OpenTelemetry --> Grafana dashboard oil-and-gas-edge
Istio proxies --> user workload monitoring --> Kiali graph + Grafana
device CA --> Vault --> External Secrets --> field VM cloud-init
Developer Hub -- catalog graph + Topology --> every component above
```

| Site | Role | Simulator tags |
| --- | --- | --- |
| `wellpad-north` | Upstream well pad | wellhead pressure, flow rate, tank level |
| `compressor-station` | Midstream compression | suction pressure, discharge pressure, vibration |
| `pipeline-segment` | Pipeline segment | line pressure, temperature, leak indicator |

The control room registers all three simulators. Each edge gateway registers only its own, with the same name. The kiosk VM (`hmi-kiosk`, 2 vCPU / 4 GiB) is the operator's Firefox, pointed at the Gateway. It does not run Ignition and it does not join the Gateway Network.

Keycloak only opens the public door. The Ignition console that lists Gateway Network connections still asks for its own user `admin` (Secret `control-room-gateway-admin-password`). This pattern does not federate the realm into Ignition.

There is no Perspective project here, so `data/projects` is empty and the URL lands on the Ignition Gateway web application rather than an operator screen. Live process data is on **Config / OPC UA / Devices**, and on the Grafana dashboard. An operator HMI is a project in its own right and deliberately out of scope.

### Logins

Every password below is generated on the first sync and read back from a Secret. The one fixed default is
the guest password on the field VMs, which is a lab credential and is meant to be changed.

| Where | URL | User | Password |
| --- | --- | --- | --- |
| OpenShift console | `console-openshift-console.<domain>` | your cluster login | — |
| GitOps | `openshift-gitops-server-openshift-gitops.<domain>` | `admin` | Secret `openshift-gitops/openshift-gitops-cluster`, key `admin.password` |
| Keycloak admin | `sso.<domain>/admin` | `temp-admin` | Secret `keycloak/keycloak-initial-admin` — this is the **master** realm, not `oilgas` |
| Realm `oilgas` | `sso.<domain>/realms/oilgas` | `operator` | Secret `keycloak/oilgas-operator` |
| **Ignition Gateway** | `ignition.<domain>` | `operator` | the realm user above |
| **Ignition console** | same URL, after the realm login | `admin` | Secret `ignition/control-room-gateway-admin-password` |
| **Developer Hub** | `developer-hub.<domain>` | `operator` | the same realm user |
| Grafana | `grafana.<domain>` | — | none needed: anonymous `Viewer` is on |
| Streams console | `kafka-console.<domain>` | your cluster login | — |
| Service Mesh | `kiali-istio-system.<domain>` | your cluster login | — |
| Field VMs and kiosk | console or `virtctl ssh` | `cloud-user` | `oilgas`, from `vmDefaults.cloudUserPassword` |

Two things worth knowing before you go hunting. **Ignition asks twice**: Connectivity Link wants the
Keycloak realm user first, and the Gateway configuration console then wants Ignition's own `admin`, which
is a different account. And the realm user and Developer Hub share one account, because the Hub is a
second client of the same realm.

To make the realm user predictable across installs instead of generated, set
`realm.operatorUser.password` on `oilgas-identity`.

`bash scripts/credentials.sh` prints all of the above with the passwords filled in, read from the Secrets
at run time. It is the stopgap for everything in that table that is generated rather than fixed; nothing
is stored in git.

A realm import is create-only. Keycloak logs `Realm 'oilgas' already exists. Import skipped` and stops, so once the realm exists, later edits to `oilgas-identity` — a client attribute, a redirect URI, a new client, a user — change nothing, while the import Job still reports Complete and Argo CD still reports the application Synced and Healthy. On a cluster that already has the realm, delete it in Keycloak and let the operator import it again, or apply that one change with `kcadm`.

Developer Hub is the architecture view: the catalog graph for how the parts relate, and the Topology plugin for what is running behind each one. It is a second client of the same realm `oilgas`, so the operator signs in with the same Keycloak account as the HMI. The `oilgas-identity` chart owns that client secret and writes the same value into the realm import and into the Hub's namespace, so the two ends cannot drift apart. Each component also carries documentation: one mkdocs site per entity under `docs/techdocs/`, which the Hub builds on demand. The OpenShift console application menu carries a link to each entry point, with the product mark embedded in the `ConsoleLink` rather than fetched over the network.

### Where Ansible Automation Platform fits

GitOps reconciles declared state. It is very good at that and deliberately bounded by it: it will keep a
Gateway running and a certificate fresh, but it has nothing to say about *what to do when a reading goes
out of range*. That is the layer Ansible Automation Platform owns here, and the pattern is laid out so it
can be added without rearranging anything.

The seam is Kafka. Every site publishes to `oilgas.devices.<site>`, so an Event-Driven Ansible rulebook
subscribes to a topic that already exists, and the hosts it acts on are already there: the field VMs are
real machines with a known user and a known SSH path.

A worked example, the leak indicator on `oilgas.devices.pipeline-segment`:

| Step | Who |
| --- | --- |
| `leak-indicator` leaves zero on the topic | the site |
| A rulebook matches the event | Event-Driven Ansible |
| A job template runs against inventory host `pipeline-segment` | Automation Controller |
| The playbook re-runs `/usr/local/bin/oilgas-bootstrap-edge.sh` | the guest |
| If it stays high, a task disables the device through `http://control-room-http.ignition.svc:8088`, inside the cluster | the control room |
| A follow-up job waits for cert-manager to renew the site certificate and restarts the edge Gateway | both |
| The charts stay reconciled throughout | Argo CD |

The division is the point: Argo CD owns what the cluster *is*, AAP owns what someone *does* about it. The
rulebook and the job templates are not in this repository, so adding them is additive — no chart here has
to change to make room.


Field VMs default to 4 vCPU / 16 GiB, 80 GiB root and 40 GiB data.

## Repository layout

```text
values-global.yaml                 # pattern name + main.variant: hub
pattern-metadata.yaml
variants/hub/values-hub.yaml       # oil and gas applications, AMQ Streams subscription
charts/hub/control-room/           # Ignition 0.2.5 + SCC + GAN and HTTP Services + device simulators
charts/hub/oilgas-gateway/         # Gateway, TLSPolicy, HTTPRoute, AuthPolicy
charts/hub/oilgas-identity/        # realm oilgas, client ignition-hmi
charts/hub/device-certs/           # oilgas-device-ca, PushSecret, ExternalSecret
charts/hub/kafka/                  # single-node KRaft cluster and topics
charts/hub/device-events/          # publisher for device events
charts/hub/telemetry/              # Istio Telemetry + Grafana dashboard
charts/hub/kafka-console/          # Streams console for the oilgas cluster
charts/hub/mesh-console/           # OpenShift Service Mesh console plugin
charts/hub/tracing/                # TempoMonolithic, Kiali, mesh trace provider, Istio scrape
charts/hub/developer-hub/          # Red Hat Developer Hub 2, architecture catalog, Keycloak login
charts/hub/console-links/          # OpenShift console application menu entries
charts/hub/device-edge/            # field VMs, MicroShift cloud-init, kiosk
values-secret.yaml.template
docs/index.html                    # documentation site, English
docs/es/index.html                 # documentation site, Spanish
docs/images/                       # generated figures + attribution
docs/sizing.md
tools/diagrams/                    # source for the figures (node render.mjs)
```

`cert-manager-config` is pulled from `maximilianoPizarro/rhbk-cert` with ACME off and self-signed on. The Keycloak chart from that repo stays commented out because the Field Content template already runs Keycloak (`rhbk` in `rhbk-operator`).

## Install

On the virt-capable cluster.

Cluster facts live in `values-hub.yaml`, not in the charts. Argo CD renders Helm with no cluster connection, so the Helm `lookup` function always returns nothing there; a chart that decides a namespace or a URL that way takes its fallback branch on the cluster while still reporting Synced and Healthy. `scripts/preflight.sh` is what compares those values against the live cluster. Run it first and fix what it reports:

```bash
bash scripts/preflight.sh
```

It checks the four things that have silently broken an install here: a namespace with two OperatorGroups (which stops OLM reconciling that operator, and leaves GitOps itself unable to manage cluster-scoped resources), whether GitOps is allowed cluster-scoped access at all, whether a secrets backend exists, and whether `oilgas-identity` and `oilgas-gateway` point at the Keycloak CR and Route this cluster actually has. `--fix` removes duplicate OperatorGroups.

```bash
cp values-secret.yaml.template ~/values-secret-oil-and-gas-edge.yaml
# Every secret in it generates its own value, so this asks nothing.
# pattern.sh needs podman. Without it, helm-install the charts. Do not
# also create Argo Applications for releases Helm already owns.
bash scripts/prepare-cluster.sh   # KVM emulation, only if no node has /dev/kvm
./pattern.sh make install
```

Realm `oilgas` includes user `operator`. The password is in Secret `oilgas-operator` in the Keycloak namespace. Keycloak only opens the Connectivity Link door. Ignition's Gateway Network console is a second login, user `admin`, password in `control-room-gateway-admin-password`. **Designer → Connections** lists Designer sessions, not the field sites.

Watch the applications:

```bash
oc get applications -A
oc get pods -n ignition
oc get gateway,httproute,authpolicy,tlspolicy -n oilgas
oc get kafka,kafkatopic -n oilgas
oc get vm -n oilgas-edge
```

### Inside a field VM

The guest agent runs on all four machines, so `virtctl ssh` and the console both work. Nothing in
`oilgas-edge` is exposed as a Service or a Route: these are the only ways in.

```bash
virtctl ssh cloud-user@wellpad-north -n oilgas-edge
```

A VirtualMachine reaching `Running` only means the guest booted. It becomes a site in the control room
once cloud-init has installed MicroShift, installed Ignition Edge, and opened the outgoing Gateway Network
connection. These commands say how far it got:

```bash
# Did cloud-init finish, and what did it report?
sudo cloud-init status --long
sudo journalctl -u cloud-final --no-pager | tail -40

# What the pattern wrote onto the guest
cat /etc/oilgas/site.env
ls -l /etc/oilgas/

# MicroShift
rpm -q microshift
sudo systemctl status microshift

# The edge cluster
export KUBECONFIG=/var/lib/microshift/resources/kubeadmin/kubeconfig
sudo -E kubectl get nodes
sudo -E kubectl get pods -n ignition-edge

# Ignition Edge itself, and the simulator staged onto it
curl -s http://ignition-edge.ignition-edge.svc:8088/system/gwinfo
sudo -E kubectl logs -n ignition-edge statefulset/ignition-edge -c stage-device

# The bootstrap is idempotent; re-run it after fixing whatever it reported
sudo /usr/local/bin/oilgas-bootstrap-edge.sh
```

The bootstrap is deliberately forgiving: a missing MicroShift RPM, a deferred Helm install and an absent
certificate are all WARN rather than a hard failure, so the VM stays up and you can fix it in place. The
usual cause of a site that never connects is a guest with no RHEL repositories, which `rpm -q microshift`
will show immediately.

The kiosk is the exception: it runs no Ignition and joins no Gateway Network. It boots Xorg through
`xinit` and runs one Firefox in kiosk mode, so the useful check there is the unit, not the cluster:

```bash
systemctl status oilgas-kiosk.service
journalctl -u oilgas-kiosk.service -b --no-pager | tail -20
```

Operator URL: `https://ignition.<cluster-domain>`.

Admin password:

```bash
oc get secret -n ignition control-room-gateway-admin-password \
  --template='{{ printf "%s\n" (index .data "gateway-admin-password" | base64decode) }}'
```

Grafana: `https://grafana-observability.<cluster-domain>` (user `admin`, password `openshift` on the Field Content template). Dashboard name: `oil-and-gas-edge`.

## Gateway Network

1. `control-room` enables `certManager` and creates the shared issuer `oilgas-gan-issuer`.
2. Service `control-room-gan` exposes port `8060` for guests. Service `control-room-http` exposes port `8088` for the HTTPRoute. Both avoid the headless chart Service.
3. `device-edge` syncs later. Cloud-init copies the issuer CA and the site client certificate into each field VM.
4. Each guest installs Ignition Edge with an outgoing connection to `control-room-gan.ignition.svc.cluster.local:8060`.

## Certificates

Three planes:

- Operators: TLSPolicy on the Gateway, plus the `oilgas` realm for the HMI.
- Ignition gateways: issuer `oilgas-gan-issuer`.
- Field devices: ClusterIssuer `oilgas-device-ca`, one client certificate per site, stored in Vault at `pushsecrets/oilgas/devices/<site>` and projected back to `oilgas-edge`.

The lab issuer created by `cert-manager-config` is named `letsencrypt-prod` even though ACME is disabled. It is the self-signed CA from that chart.

## OpenShift notes

- The Ignition container runs as UID/GID 2003. The control-room chart creates SCC `ignition` and a ClusterRoleBinding.
- HyperConverged is not applied again. The template already owns OpenShift Virtualization. Set `cnv.enabled` true only on a cluster that does not have it.
- Operators this pattern subscribes, in `openshift-operators`: `amq-streams`, `amq-streams-console`, `kiali-ossm` and `tempo-product`. Drop the last two on a cluster that already runs Kiali and Tempo, and set `tracing.enabled` to false.

## Uninstall

```bash
./pattern.sh make uninstall
```
