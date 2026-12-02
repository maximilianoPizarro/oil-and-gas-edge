// Diagram definitions for the oil-and-gas-edge documentation site.
//
// Layout geometry is shared between languages; only the strings change, so the
// English and Spanish figures stay pixel-comparable. Coordinates are absolute
// on the stage, which is the 1280x720 default from theme.mjs unless the entry
// in DIAGRAMS declares a `width` / `height` of its own.

import { COLOR, arrow, card, glyph, panel, pill, text, wideCard } from './theme.mjs';

/* ------------------------------------------------------------------ *
 * 1. Pattern architecture
 * ------------------------------------------------------------------ */

const ARCH = {
  panelL: { x: 32, y: 118, w: 552, h: 524 },
  panelR: { x: 732, y: 118, w: 512, h: 524 },
  cardCL: { x: 56, y: 156, w: 240, h: 190 },
  cardId: { x: 316, y: 156, w: 240, h: 190 },
  cardIg: { x: 56, y: 404, w: 500, h: 216 },
  rows: [164, 282, 400, 518],
  rowBox: { x: 756, w: 464, h: 104 },
};

function architecture(A, t) {
  const r = (i) => ({ ...ARCH.rowBox, y: ARCH.rows[i] });
  return {
    title: t.title,
    subtitle: t.subtitle,
    caption: t.caption,
    arrows: [
      arrow({ d: 'M 176,352 L 176,398', label: t.route, lx: 176, ly: 375 }),
      arrow({ d: 'M 436,352 L 436,398', label: t.jwt, lx: 436, ly: 375, dashed: true }),
      arrow({ d: 'M 562,498 C 622,498 652,456 726,440', label: t.gan, lx: 656, ly: 384 }),
    ],
    body: [
      panel({ ...ARCH.panelL, label: t.hub }),
      panel({ ...ARCH.panelR, label: t.field }),
      card({
        ...ARCH.cardCL,
        icon: A('connectivity-link.png'),
        iconSize: 66,
        name: 'Connectivity Link',
        role: t.gatewayRole,
      }),
      card({
        ...ARCH.cardId,
        icon: A('keycloak-operator.png'),
        iconSize: 66,
        name: 'Red Hat build of Keycloak',
        role: 'realm oilgas',
      }),
      wideCard({
        ...ARCH.cardIg,
        icon: A('ignition.svg'),
        iconSize: 64,
        name: 'Ignition 8.3',
        role: t.controlRoom,
        note: t.controlRoomNote,
      }),
      wideCard({
        ...r(0),
        icon: A('device-edge.svg'),
        iconSize: 46,
        name: 'wellpad-north',
        role: t.siteRole,
      }),
      wideCard({
        ...r(1),
        icon: A('device-edge.svg'),
        iconSize: 46,
        name: 'compressor-station',
        role: t.siteRole,
      }),
      wideCard({
        ...r(2),
        icon: A('device-edge.svg'),
        iconSize: 46,
        name: 'pipeline-segment',
        role: t.siteRole,
      }),
      wideCard({
        ...r(3),
        icon: A('rhel.svg'),
        iconSize: 46,
        name: 'hmi-kiosk',
        role: t.kioskRole,
      }),
    ].join('\n'),
  };
}

/* ------------------------------------------------------------------ *
 * 2. Gateway Network bootstrap
 * ------------------------------------------------------------------ */

const GAN_X = [56, 358, 660, 962];
const GAN_BOX = { y: 226, w: 262, h: 260 };

function gatewayNetwork(A, t) {
  const steps = [
    { icon: 'cert-manager.png', name: 'oilgas-gan-issuer', role: 'cert-manager', note: t.s1 },
    { icon: 'openshift.svg', name: 'control-room-gan', role: 'Service :8060', note: t.s2 },
    { icon: 'external-secrets.png', name: 'cloud-init', role: 'device-edge', note: t.s3 },
    { icon: 'ignition.svg', name: 'Ignition Edge', role: t.outgoing, note: t.s4 },
  ];
  return {
    title: t.title,
    subtitle: t.subtitle,
    caption: t.caption,
    arrows: [0, 1, 2].map((i) =>
      arrow({ d: `M ${GAN_X[i] + 266},356 L ${GAN_X[i + 1] - 4},356` }),
    ),
    body: steps
      .map((s, i) =>
        card({
          ...GAN_BOX,
          x: GAN_X[i],
          step: String(i + 1),
          icon: A(s.icon),
          iconSize: 68,
          name: s.name,
          role: s.role,
          note: s.note,
        }),
      )
      .join('\n'),
  };
}

/* ------------------------------------------------------------------ *
 * 3. Three certificate planes
 * ------------------------------------------------------------------ */

const PLANE_X = [40, 452, 864];
const PLANE = { y: 132, w: 376, h: 470 };

function certificatePlanes(A, t) {
  const planes = [
    {
      label: t.p1,
      icon: 'connectivity-link.png',
      name: 'TLSPolicy',
      role: 'oilgas-gateway',
      pills: ['ClusterIssuer letsencrypt-prod', 'secret oilgas-gateway-tls', 'realm oilgas · ignition-hmi'],
      foot: t.f1,
    },
    {
      label: t.p2,
      icon: 'ignition.svg',
      name: 'oilgas-gan-issuer',
      role: 'namespace ignition',
      pills: ['control-room certManager', 'issuer CA into every guest', 'trust for GAN :8060'],
      foot: t.f2,
    },
    {
      label: t.p3,
      icon: 'external-secrets.png',
      name: 'oilgas-device-ca',
      role: 'ClusterIssuer',
      pills: ['Certificate per site · ECDSA', 'PushSecret oilgas/devices/*', 'ExternalSecret oilgas-edge'],
      foot: t.f3,
    },
  ];
  return {
    title: t.title,
    subtitle: t.subtitle,
    caption: t.caption,
    arrows: [],
    body: planes
      .map((p, i) => {
        const x = PLANE_X[i];
        const inner = x + 28;
        return [
          panel({ ...PLANE, x, label: p.label }),
          card({
            x: inner,
            y: 172,
            w: 320,
            h: 186,
            icon: A(p.icon),
            iconSize: 62,
            name: p.name,
            role: p.role,
          }),
          ...p.pills.map((value, k) => pill({ x: inner, y: 386 + k * 46, text: value })),
          text({ x: inner, y: 536, w: 320, value: p.foot, cls: 'small' }),
        ].join('\n');
      })
      .join('\n'),
  };
}

/* ------------------------------------------------------------------ *
 * 4. Device event and telemetry flow
 * ------------------------------------------------------------------ */

const FLOW_X = [46, 362, 678, 994];
const TOPIC_X = [70, 365, 699, 1018];
const TOPICS = [
  'oilgas.devices.wellpad-north',
  'oilgas.devices.compressor-station',
  'oilgas.devices.pipeline-segment',
  'oilgas.devices.events',
];

function dataFlow(A, t) {
  const stageCards = [
    { icon: 'ignition.svg', name: t.simulator, role: t.simulatorRole, w: 276 },
    { icon: 'openshift.svg', name: 'device-events', role: t.publisherRole, w: 276 },
    { icon: 'amq.svg', name: 'Kafka oilgas', role: 'single-node KRaft', w: 276 },
    { icon: 'grafana.svg', name: 'Grafana', role: 'oil-and-gas-edge', w: 240 },
  ];
  return {
    title: t.title,
    subtitle: t.subtitle,
    caption: t.caption,
    arrows: [
      arrow({ d: 'M 326,245 L 358,245' }),
      arrow({ d: 'M 642,245 L 674,245' }),
      arrow({ d: 'M 958,245 L 990,245' }),
      arrow({ d: 'M 816,344 L 816,388' }),
    ],
    body: [
      ...stageCards.map((c, i) =>
        card({
          x: FLOW_X[i],
          y: 150,
          w: c.w,
          h: 190,
          icon: A(c.icon),
          iconSize: 62,
          name: c.name,
          role: c.role,
        }),
      ),
      panel({ x: 46, y: 392, w: 1188, h: 100, label: t.topics }),
      ...TOPICS.map((value, i) => pill({ x: TOPIC_X[i], y: 420, text: value })),
      panel({ x: 46, y: 546, w: 1188, h: 112, label: t.mesh }),
      glyph({ x: 72, y: 574, size: 56, icon: A('openshift-service-mesh.svg') }),
      pill({ x: 148, y: 568, text: 'Istio Telemetry' }),
      pill({ x: 148, y: 610, text: 'ServiceMonitor · JMX' }),
      text({ x: 384, y: 578, w: 826, value: t.meshNote, cls: 'body' }),
    ].join('\n'),
  };
}

/* ------------------------------------------------------------------ *
 * 5. Extended product map
 * ------------------------------------------------------------------ */

// Twenty-two products at the type size the other figures use need more room
// than 1280x720, so this one declares a bigger stage. Only the stage grows:
// the cards, the type and the spacing are the shared ones, so the map still
// reads as part of the set rather than a blown-up version of it.
const MAP = {
  width: 1360,
  height: 1060,
  colX: [28, 470, 912],
  panelW: 420,
  cardW: 388,
  cardH: 90,
  pitch: 100, // card height plus the gap below it
  headInset: 22, // panel top to the first card
  footInset: 16, // last card to the panel bottom
  top: 112, // first panel, clear of the header
  colGap: 22, // between stacked panels in a column
};

/** Height of a group panel holding `n` cards, plus any room for a footnote. */
const groupH = (n, extra = 0) =>
  MAP.headInset + n * MAP.pitch - (MAP.pitch - MAP.cardH) + MAP.footInset + extra;

/**
 * One column of the map: labelled group panels stacked top to bottom, each
 * holding one card per product. Marks that are dark-on-transparent or carry a
 * baked-in white background go on a white tile; the rest ship their own.
 */
function mapColumn(A, col, groups) {
  const x = MAP.colX[col];
  const out = [];
  let y = MAP.top;
  for (const g of groups) {
    const h = groupH(g.items.length, g.extraH ?? 0);
    // A group may run its cards wider than the column default. Only one does:
    // "Red Hat Ansible Automation Platform" is the longest name in the figure
    // and at the standard width its chip overflowed and was cut off by
    // .card { overflow: hidden }, which reads as a typo rather than a layout
    // problem. That group is alone in its panel, so it can spend the margin.
    const inset = g.inset ?? 16;
    const cardW = g.cardW ?? MAP.cardW;
    out.push(panel({ x, y, w: MAP.panelW, h, label: g.label, accent: g.accent }));
    g.items.forEach((item, i) =>
      out.push(
        wideCard({
          x: x + inset,
          y: y + MAP.headInset + i * MAP.pitch,
          w: cardW,
          h: MAP.cardH,
          icon: A(item.icon),
          // A white tile adds 9px of padding on each side, so the tiled marks
          // are set 18px smaller. Every icon box then measures the same and
          // the name chips line up down the column.
          iconSize: item.iconSize ?? (item.tile ? 38 : 56),
          tile: Boolean(item.tile),
          name: item.name,
          role: item.role,
        }),
      ),
    );
    if (g.note) {
      out.push(
        text({
          x: x + inset + 2,
          y: y + MAP.headInset + g.items.length * MAP.pitch + 2,
          w: cardW - 6,
          value: g.note,
          cls: 'small',
        }),
      );
    }
    y += h + MAP.colGap;
  }
  return out.join('\n');
}

function productMap(A, t) {
  return {
    title: t.title,
    subtitle: t.subtitle,
    caption: t.caption,
    arrows: [],
    body: [
      mapColumn(A, 0, [
        {
          label: t.gPlatform,
          items: [
            { icon: 'openshift.svg', name: 'Red Hat OpenShift', role: t.rOpenshift },
            {
              icon: 'openshift-gitops.png',
                            name: 'Red Hat OpenShift GitOps',
              role: t.rGitops,
            },
            {
              icon: 'validated-patterns.png',
              tile: true,
              name: 'Validated Patterns Operator',
              role: t.rPatterns,
            },
            {
              icon: 'openshift-virtualization.svg',
              name: 'Red Hat OpenShift Virtualization',
              role: t.rVirt,
            },
            { icon: 'rhel.svg', name: 'Red Hat Enterprise Linux', role: t.rRhel },
            { icon: 'device-edge.svg', name: 'Red Hat Device Edge', role: t.rDeviceEdge },
          ],
        },
        {
          label: t.gSecrets,
          items: [
            { icon: 'vault.svg', name: 'HashiCorp Vault', role: t.rVault },
            { icon: 'external-secrets.png', name: 'External Secrets Operator', role: t.rEso },
          ],
        },
      ]),
      mapColumn(A, 1, [
        {
          label: t.gApplication,
          items: [
            { icon: 'ignition.svg', name: 'Ignition 8.3', role: t.rIgnition },
            {
              icon: 'streams-for-apache-kafka.svg',
              name: 'Streams for Apache Kafka',
              role: t.rKafka,
            },
            {
              icon: 'streams-for-apache-kafka.svg',
              name: 'Streams for Apache Kafka Console',
              role: t.rKafkaConsole,
            },
          ],
        },
        {
          label: t.gAccess,
          items: [
            { icon: 'connectivity-link.png', name: 'Red Hat Connectivity Link', role: t.rLink },
            { icon: 'keycloak-operator.png', name: 'Red Hat build of Keycloak', role: t.rKeycloak },
            { icon: 'cert-manager.png', name: 'cert-manager Operator', role: t.rCertManager },
          ],
        },
        {
          label: t.gDevex,
          items: [{ icon: 'developer-hub.png', name: 'Red Hat Developer Hub', role: t.rRhdh }],
        },
      ]),
      mapColumn(A, 2, [
        {
          label: t.gObservability,
          items: [
            {
              icon: 'openshift-service-mesh.svg',
              name: 'Red Hat OpenShift Service Mesh 3',
              role: t.rMesh,
            },
            { icon: 'kiali.svg', tile: true, name: 'Kiali', role: t.rKiali },
            {
              icon: 'opentelemetry.png',
                            name: 'Red Hat build of OpenTelemetry',
              role: t.rOtel,
            },
            { icon: 'tempo.png', name: 'Tempo Operator', role: t.rTempo },
            {
              icon: 'cluster-observability.svg',
              name: 'Cluster Observability Operator',
              role: t.rCoo,
            },
            { icon: 'grafana.svg', name: 'Grafana', role: t.rGrafana },
          ],
        },
        {
          // Not a running component here, so it gets the gold border of the
          // plane above the pattern rather than a card among the installed.
          label: t.gAutomation,
          accent: COLOR.gold,
          // Sized per language. The note wraps to four lines in Spanish and
          // three in English, and a single shared value left about 45px of
          // empty panel in the English render - in the bottom-right corner,
          // which is the last place a reader's eye lands.
          extraH: t.ansibleNoteH,
          note: t.ansibleNote,
          // Widest name in the figure, so this card takes the panel margin
          // and a slightly smaller mark to fit it without clipping.
          inset: 8,
          cardW: 404,
          items: [
            {
              icon: 'ansible-automation-platform.svg',
              iconSize: 48,
              name: 'Red Hat Ansible Automation Platform',
              role: t.rAap,
            },
          ],
        },
      ]),
    ].join('\n'),
  };
}

/* ------------------------------------------------------------------ *
 * Strings
 * ------------------------------------------------------------------ */


/* ------------------------------------------------------------------ */

const SIZE = { width: 1280, height: 760 };

/**
 * What to ask for, and why. Three columns for the three things an order
 * form asks about - control plane, workers, storage - with the RAM
 * arithmetic underneath, because that total is the reason the worker count
 * is not negotiable.
 */
function sizing(A, t) {
  const col = [40, 450, 860];
  const w = 380;
  const card = (x, y, icon, name, role, note) =>
    wideCard({ x, y, w, h: 112, icon: A(icon), iconSize: 50, name, role, note });

  return {
    title: t.title,
    subtitle: t.subtitle,
    caption: t.caption,
    body: [
      panel({ x: col[0] - 12, y: 104, w: w + 24, h: 272, label: t.gControl }),
      card(col[0], 138, 'openshift.svg', '3 x m5a.2xlarge', '8 vCPU - 32 GiB', t.nControl),
      card(col[0], 254, 'redhat-logo-on-dark.svg', 'OpenShift 4.20', t.nVersionRole, t.nVersion),

      panel({ x: col[1] - 12, y: 104, w: w + 24, h: 272, label: t.gWorkers, accent: COLOR.gold }),
      card(col[1], 138, 'openshift.svg', '3 x m5a.4xlarge', '16 vCPU - 64 GiB', t.nWorkers),
      card(col[1], 254, 'openshift-virtualization.svg', t.vmRam, '3 x 16 GiB + 1 x 4 GiB', t.nVms),

      panel({ x: col[2] - 12, y: 104, w: w + 24, h: 272, label: t.gStorage }),
      card(col[2], 138, 'openshift.svg', 'gp3-csi (RWO)', '500 GiB', t.nStorage),
      card(col[2], 254, 'streams-for-apache-kafka.svg', 'Kafka', '2 vCPU - 4 GiB - 20 GiB PVC', t.nKafka),

      panel({ x: col[0] - 12, y: 404, w: 1212, h: 140, label: t.gWhy, accent: COLOR.red }),
      text({ x: col[0] + 8, y: 442, w: 1180, value: t.why, cls: 'body' }),

      panel({ x: col[0] - 12, y: 566, w: 1212, h: 124, label: t.gNot }),
      text({ x: col[0] + 8, y: 606, w: 1180, value: t.not, cls: 'small' }),
    ],
  };
}

export const STRINGS = {
  en: {
    architecture: {
      title: 'Oil and Gas Edge — pattern architecture',
      subtitle: 'A control room on the OpenShift hub and three Device Edge field sites',
      hub: 'OpenShift hub',
      field: 'Field sites · OpenShift Virtualization',
      gatewayRole: 'Gateway · TLSPolicy',
      controlRoom: 'control room · namespace ignition',
      controlRoomNote: 'Standard edition. Registers all three site simulators and owns the Gateway Network issuer.',
      siteRole: 'RHEL VM · MicroShift · Ignition Edge',
      kioskRole: 'Firefox kiosk · 2 vCPU / 4 GiB',
      route: 'HTTPRoute :8088',
      jwt: 'JWT',
      gan: 'Gateway Network',
      caption:
        'Operators open the HMI from the kiosk VM through the gateway. Field sites dial out to the control room on port 8060.',
    },
    gatewayNetwork: {
      title: 'Gateway Network bootstrap',
      subtitle: 'How a field site earns its trust and dials in to the control room',
      outgoing: 'outgoing connection',
      s1: 'control-room enables certManager and creates the shared Gateway Network issuer.',
      s2: 'A ClusterIP Service in namespace ignition, so guests never depend on the headless chart Service.',
      s3: 'cloud-init writes the issuer CA and the site client certificate under /etc/oilgas on the guest.',
      s4: 'MicroShift installs the edge gateway pointing at control-room-gan.ignition.svc.cluster.local:8060.',
      caption:
        'device-edge syncs last. Re-sync it once the issuer and the site ExternalSecret are Ready, or cloud-init ships placeholders.',
    },
    certificatePlanes: {
      title: 'Three certificate planes',
      subtitle: 'Operators, Ignition gateways and field devices are issued separately',
      p1: 'Operators',
      p2: 'Ignition gateways',
      p3: 'Field devices',
      f1: 'The lab issuer is self-signed and still carries the name letsencrypt-prod.',
      f2: 'control-room creates the issuer. device-edge copies its CA on the next sync.',
      f3: 'One client-auth certificate per site, parked in Vault and projected back to the edge namespace.',
      caption: 'Nothing is shared between the planes. A failure in one of them does not take the other two down.',
    },
    dataFlow: {
      title: 'Device event and telemetry flow',
      subtitle: 'Simulator samples land in Kafka; mesh metrics land on the shared Grafana',
      simulator: 'Device Simulator',
      simulatorRole: '3 sites · 9 tags',
      publisherRole: 'publisher · 5 s',
      topics: 'Kafka topics',
      mesh: 'Service mesh telemetry',
      meshNote:
        'Istio keeps request rate and latency for namespaces ignition and oilgas. The GrafanaDashboard oil-and-gas-edge is loaded into the Grafana the cluster already runs.',
      caption:
        'The stock Ignition image has no Kafka module, so device-events is the bridge that stores every sample.',
    },
    sizing: {
      title: 'Sizing an MVP',
      subtitle: 'What to ask for, and the one number that decides it',
      caption:
        'Order from the Field Content template: it already carries GitOps, Service Mesh, Connectivity Link, Keycloak, External Secrets, Vault, Virtualization, OpenTelemetry, Tempo and Grafana.',
      gControl: 'CONTROL PLANE',
      gWorkers: 'WORKERS',
      gStorage: 'STORAGE',
      gWhy: 'WHY THREE WORKERS',
      gNot: 'WHAT THIS DOES NOT INCLUDE',
      nControl: 'Three nodes, as the template ships them. Nothing in this pattern runs here.',
      nWorkers: 'Do not take a smaller instance; the margin here is already thin.',
      nVersionRole: 'or the template version',
      nVersion: 'The pattern installs nothing the template already provides.',
      vmRam: 'Virtual machines',
      nVms: 'Four guests, reserved before any workload starts.',
      nStorage: 'One RWO class. The pattern asks for no RWX and no object store.',
      nKafka: 'One KRaft node. Four topics, retained for the demo rather than for a year.',
      why:
        'The four guests reserve 52 GiB of RAM before Ignition claims its 8 GiB limit and Kafka its 4. That total, not the vCPU count, is what sets the floor: on two workers the three field VMs cannot be scheduled at the same time, and the third one sits Pending with an event nobody reads. Three workers of this size leave room to lose one.',
      not:
        'No Route53 and no public DNS: the demo uses the cluster wildcard and the self-signed issuer from cert-manager-config. No Red Hat subscription for the guests either, which is what decides whether the field VMs can finish installing MicroShift and Ignition Edge.',
    },
    productMap: {
      title: 'Oil and Gas Edge — product map',
      subtitle: 'Every product the pattern runs, grouped by the job it does here',
      gPlatform: 'Platform',
      gApplication: 'Application',
      gAccess: 'Access and identity',
      gSecrets: 'Secrets',
      gObservability: 'Observability',
      gDevex: 'Developer experience',
      gAutomation: 'Automation · adjacent plane',
      rOpenshift: 'the hub cluster',
      rGitops: 'Argo CD · 18 applications',
      rPatterns: 'owns the pattern itself',
      rVirt: 'four VMs · sites and kiosk',
      rRhel: 'guest OS on every VM',
      rDeviceEdge: 'MicroShift · Ignition Edge',
      rIgnition: 'control room · 3 simulators',
      rKafka: 'four topics',
      rKafkaConsole: 'the topic browser',
      rLink: 'Gateway API · the public door',
      rKeycloak: 'realm oilgas',
      rCertManager: 'GAN and device certificates',
      rVault: 'community · secret backend',
      rEso: 'projects Vault into Secrets',
      rMesh: 'Istio ambient · one waypoint',
      rKiali: 'the mesh graph',
      rOtel: 'the collector',
      rTempo: 'multi-tenant traces',
      rCoo: 'the console Observe plugins',
      rGrafana: 'community · anonymous read',
      rRhdh: 'catalog and TechDocs',
      rAap: 'day 2 · not installed here',
      ansibleNoteH: 80,
      ansibleNote:
        'The seam is Kafka: an Event-Driven Ansible rulebook subscribes to oilgas.devices.<site>, and every field VM is already a real host with a known login. Nothing here has to change to make room.',
      caption:
        'Twenty-two products across seven planes. Ansible Automation Platform is the one not installed here; the pattern keeps its seam open.',
    },
  },
  es: {
    architecture: {
      title: 'Oil and Gas Edge — arquitectura del patrón',
      subtitle: 'Una sala de control en el hub de OpenShift y tres sitios de campo con Device Edge',
      hub: 'Hub de OpenShift',
      field: 'Sitios de campo · OpenShift Virtualization',
      gatewayRole: 'Gateway · TLSPolicy',
      controlRoom: 'sala de control · namespace ignition',
      controlRoomNote:
        'Edición standard. Registra los tres simuladores de sitio y es dueña del issuer de Gateway Network.',
      siteRole: 'VM RHEL · MicroShift · Ignition Edge',
      kioskRole: 'Kiosco Firefox · 2 vCPU / 4 GiB',
      route: 'HTTPRoute :8088',
      jwt: 'JWT',
      gan: 'Gateway Network',
      caption:
        'El operador abre la HMI desde la VM kiosco a través del gateway. Los sitios de campo marcan hacia la sala de control por el puerto 8060.',
    },
    gatewayNetwork: {
      title: 'Arranque de Gateway Network',
      subtitle: 'Cómo un sitio de campo obtiene su confianza y marca a la sala de control',
      outgoing: 'conexión saliente',
      s1: 'control-room habilita certManager y crea el issuer compartido de Gateway Network.',
      s2: 'Un Service ClusterIP en el namespace ignition, para que los guests no dependan del Service headless del chart.',
      s3: 'cloud-init escribe la CA del issuer y el certificado de cliente del sitio bajo /etc/oilgas en el guest.',
      s4: 'MicroShift instala el gateway de borde apuntando a control-room-gan.ignition.svc.cluster.local:8060.',
      caption:
        'device-edge sincroniza al final. Hay que volver a sincronizarlo cuando el issuer y el ExternalSecret del sitio estén Ready, o cloud-init escribe marcadores.',
    },
    certificatePlanes: {
      title: 'Tres planos de certificados',
      subtitle: 'Operadores, gateways de Ignition y dispositivos de campo se emiten por separado',
      p1: 'Operadores',
      p2: 'Gateways de Ignition',
      p3: 'Dispositivos de campo',
      f1: 'El issuer de laboratorio es self-signed y conserva el nombre letsencrypt-prod.',
      f2: 'control-room crea el issuer. device-edge copia su CA en la siguiente sincronización.',
      f3: 'Un certificado de cliente por sitio, guardado en Vault y proyectado de vuelta al namespace de borde.',
      caption: 'Los planos no comparten nada. Una falla en uno no se lleva puestos a los otros dos.',
    },
    dataFlow: {
      title: 'Flujo de eventos de dispositivo y telemetría',
      subtitle: 'Las muestras del simulador caen en Kafka; las métricas de malla caen en el Grafana compartido',
      simulator: 'Simulador de dispositivo',
      simulatorRole: '3 sitios · 9 tags',
      publisherRole: 'publicador · 5 s',
      topics: 'Tópicos de Kafka',
      mesh: 'Telemetría de service mesh',
      meshNote:
        'Istio conserva tasa de pedidos y latencia para los namespaces ignition y oilgas. El GrafanaDashboard oil-and-gas-edge se carga en el Grafana que el clúster ya ejecuta.',
      caption:
        'La imagen estándar de Ignition no trae módulo de Kafka, así que device-events es el puente que almacena cada muestra.',
    },
    sizing: {
      title: 'Dimensionar un MVP',
      subtitle: 'Qué pedir, y el número que lo decide',
      caption:
        'Se pide con el template de Field Content: ya trae GitOps, Service Mesh, Connectivity Link, Keycloak, External Secrets, Vault, Virtualization, OpenTelemetry, Tempo y Grafana.',
      gControl: 'CONTROL PLANE',
      gWorkers: 'WORKERS',
      gStorage: 'ALMACENAMIENTO',
      gWhy: 'POR QUÉ TRES WORKERS',
      gNot: 'QUÉ NO INCLUYE',
      nControl: 'Tres nodos, como los entrega el template. Nada de este patrón corre acá.',
      nWorkers: 'No achicar la instancia; el margen acá ya es justo.',
      nVersionRole: 'o la del template',
      nVersion: 'El patrón no instala nada que el template ya provea.',
      vmRam: 'Máquinas virtuales',
      nVms: 'Cuatro guests, reservados antes de que arranque cualquier carga.',
      nStorage: 'Una sola clase RWO. El patrón no pide RWX ni almacenamiento de objetos.',
      nKafka: 'Un nodo KRaft. Cuatro tópicos, con retención de demo y no de un año.',
      why:
        'Los cuatro guests reservan 52 GiB de RAM antes de que Ignition tome su límite de 8 GiB y Kafka los suyos. Ese total, y no la cuenta de vCPU, es lo que fija el piso: con dos workers las tres VMs de campo no entran a la vez, y la tercera queda en Pending con un evento que nadie lee. Tres workers de este tamaño dejan margen para perder uno.',
      not:
        'Sin Route53 ni DNS público: la demo usa el wildcard del clúster y el issuer self-signed de cert-manager-config. Tampoco incluye suscripción de Red Hat para los guests, que es lo que decide si las VMs de campo pueden terminar de instalar MicroShift e Ignition Edge.',
    },
    productMap: {
      title: 'Oil and Gas Edge — mapa de productos',
      subtitle: 'Todos los productos que el patrón usa, agrupados por la función que cumplen aquí',
      gPlatform: 'Plataforma',
      gApplication: 'Aplicación',
      gAccess: 'Acceso e identidad',
      gSecrets: 'Secretos',
      gObservability: 'Observabilidad',
      gDevex: 'Experiencia del desarrollador',
      gAutomation: 'Automatización · plano adyacente',
      rOpenshift: 'el clúster hub',
      rGitops: 'Argo CD · 18 aplicaciones',
      rPatterns: 'es dueño del patrón',
      rVirt: 'cuatro VMs · sitios y kiosco',
      rRhel: 'el SO guest de cada VM',
      rDeviceEdge: 'MicroShift · Ignition Edge',
      rIgnition: 'sala de control · 3 simuladores',
      rKafka: 'cuatro tópicos',
      rKafkaConsole: 'el explorador de tópicos',
      rLink: 'Gateway API · la puerta pública',
      rKeycloak: 'realm oilgas',
      rCertManager: 'certificados GAN y de dispositivo',
      rVault: 'comunidad · backend de secretos',
      rEso: 'proyecta Vault en Secrets',
      rMesh: 'Istio ambient · un waypoint',
      rKiali: 'el grafo de la malla',
      rOtel: 'el collector',
      rTempo: 'trazas multi-tenant',
      rCoo: 'los plugins Observe de la consola',
      rGrafana: 'comunidad · lectura anónima',
      rRhdh: 'catálogo y TechDocs',
      rAap: 'día 2 · no está instalado aquí',
      ansibleNoteH: 80,
      ansibleNote:
        'El enganche es Kafka: un rulebook de Event-Driven Ansible se suscribe a oilgas.devices.<sitio>, y cada VM de campo ya es un host real con un login conocido. Nada de lo que está aquí cambia para darle lugar.',
      caption:
        'Veintidós productos en siete planos. Ansible Automation Platform es el único que no está instalado aquí; el patrón le deja el enganche listo.',
    },
  },
};

export const DIAGRAMS = [
  { id: 'architecture', key: 'architecture', build: architecture },
  { id: 'gateway-network', key: 'gatewayNetwork', build: gatewayNetwork },
  { id: 'certificate-planes', key: 'certificatePlanes', build: certificatePlanes },
  { id: 'data-flow', key: 'dataFlow', build: dataFlow },
  { id: 'product-map', key: 'productMap', build: productMap, width: MAP.width, height: MAP.height },
  { id: 'sizing', key: 'sizing', build: sizing, width: SIZE.width, height: SIZE.height },
];
