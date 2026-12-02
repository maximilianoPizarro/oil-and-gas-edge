# Oil and Gas Edge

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
