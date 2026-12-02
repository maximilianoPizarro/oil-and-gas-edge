# Compressor Station

A midstream compression station. A RHEL virtual machine on OpenShift Virtualization in the `oilgas-edge`
namespace, running Red Hat Device Edge (MicroShift) with Ignition Edge on top.

Simulated tags: suction pressure, discharge pressure, vibration.

## Running is not the same as connected

The VirtualMachine reaching `Running` only means the guest booted. It becomes a
site in the control room once cloud-init has installed and started MicroShift,
installed Ignition Edge through Helm, and opened an outgoing Gateway Network
connection to `control-room-gan:8060`.

The first of those needs RHEL repositories reachable from the guest. Until all
three finish, **Config, Networking, Gateway Network** in the control room shows
nothing for this site, and that is expected rather than a fault.

    oc get vmi -n oilgas-edge compressor-station
    oc get vm -n oilgas-edge compressor-station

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
