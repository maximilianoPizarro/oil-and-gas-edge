# Device Events Bridge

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
