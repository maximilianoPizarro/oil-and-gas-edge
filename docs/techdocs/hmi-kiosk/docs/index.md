# HMI Kiosk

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
