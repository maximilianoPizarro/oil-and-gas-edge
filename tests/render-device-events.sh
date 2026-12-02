#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(helm template device-events "$root/charts/hub/device-events")

grep -q 'kind: Deployment' <<<"$out"
grep -q 'kind: ConfigMap' <<<"$out"

# Sync wave is an annotation. A syncWave: key is accepted by the YAML parser
# and ignored by Argo, so the publisher would come up before the topics.
grep -q 'argocd.argoproj.io/sync-wave' <<<"$out"
if grep -q 'syncWave:' <<<"$out"; then
  echo "syncWave: is silently ignored; use the annotation" >&2
  exit 1
fi

# The payload claims UTC with a Z suffix. printf %()T renders in the node's
# local zone and EPOCHREALTIME follows the locale's decimal separator, so
# without both of these the ts is a lie that every consumer believes.
grep -q 'export LC_ALL=C TZ=UTC' <<<"$out"

# Four long-lived producers must fit under the memory limit. -Xmx512M is the
# console producer's own default; four of those against a 1Gi limit is an
# OOMKill loop in the middle of a walkthrough.
python -I -c "
import sys, yaml, re
docs=[d for d in yaml.safe_load_all(sys.stdin) if d]
dep=[d for d in docs if d['kind']=='Deployment'][0]
cm=[d for d in docs if d['kind']=='ConfigMap'][0]
c=dep['spec']['template']['spec']['containers'][0]
env={e['name']: e['value'] for e in c['env']}
script=cm['data']['publish.sh']
table=[l.split() for l in cm['data']['devices.txt'].split(chr(10)) if l.strip()]

def k8s_mib(s):   # Kubernetes quantity: Mi/Gi binary, M/G decimal
    n=float(re.sub(r'[^0-9.]','',s)); u=re.sub(r'[0-9.]','',s.strip()).lower()
    return n*{'gi':1024,'mi':1,'ki':1/1024.0,'g':953.7,'m':0.954,'':1/1048576.0}[u]
def jvm_mib(s):   # -Xmx suffix: m and g are always binary, unlike k8s
    n=float(re.sub(r'[^0-9.]','',s)); u=re.sub(r'[0-9.]','',s.strip()).lower()
    return n*{'g':1024,'m':1,'k':1/1024.0,'':1/1048576.0}[u]

# buffer.memory is a byte count and Helm round-trips values.yaml through
# JSON, so an unguarded 4194304 comes back a float and renders
# '4.194304e+06'. The producer rejects that as a malformed config and exits
# on startup, which makes the topics silent rather than merely slow.
assert re.match(r'^[0-9]+\$', env['PRODUCER_BUFFER_BYTES']), \
    'PRODUCER_BUFFER_BYTES rendered as %r; the producer needs a plain integer' % env['PRODUCER_BUFFER_BYTES']

ntopics=len(set(r[0] for r in table))+1   # device topics + the fan-in topic
xmx=re.search(r'-Xmx(\S+)', env['PRODUCER_HEAP_OPTS']).group(1)
heap=jvm_mib(xmx)*ntopics
limit=k8s_mib(c['resources']['limits']['memory'])
assert heap < limit*0.75, 'ntopics=%d x %s = %.0fMi of heap under a %.0fMi limit: OOMKill' % (ntopics, xmx, heap, limit)

# No JVM per message. Starting kafka-console-producer.sh for each record cost
# 4.4 CPU-seconds a message, pinned the container in CFS throttle 96% of the
# time and held the topics to 4 messages a minute. The producer may only be
# launched from the per-topic setup, never from inside the scan loop.
lines=script.split(chr(10))
scan=[i for i,l in enumerate(lines) if l.strip()=='while true; do'][0]
# Every mention of the binary, wherever it sits on the line - a regression
# reads just as naturally inline as on a continuation line.
calls=[i for i,l in enumerate(lines) if '\${PRODUCER}' in l and not l.strip().startswith('#')]
assert calls, 'nothing ever launches the producer'
assert max(calls) < scan, 'kafka-console-producer is launched inside the scan loop (line %d): that is one JVM per message again' % (max(calls)+1)
assert 'mkfifo' in script, 'producers are fed over FIFOs; without one there is nothing to hold open'

# The FIFO write end has to stay open. A FIFO reports EOF as soon as its last
# writer closes, so the producer would exit after the first scan and the next
# write would kill the pod with SIGPIPE.
assert re.search(r'exec \{fd\}>', script), 'nothing holds the FIFO write end open'

# Every reading is stamped where it is written, inside the per-tag loop. The
# old script took one date(1) per scan and reused it for all 18 messages, so
# readings shared a timestamp and the last one was stale by a whole scan -
# up to three minutes once the container was throttled.
inner=[i for i,l in enumerate(lines) if i>scan and l.strip().startswith('for ((i = 0')][0]
ind=len(lines[inner])-len(lines[inner].lstrip())
end=[i for i,l in enumerate(lines) if i>inner and l.strip()=='done' and len(l)-len(l.lstrip())==ind][0]
body=chr(10).join(lines[inner:end])
assert 'EPOCHREALTIME' in body and 'printf -v ts' in body, 'ts is not computed per reading inside the scan'
assert 'EPOCHREALTIME' not in chr(10).join(lines[scan:inner]), 'ts is hoisted out of the per-tag loop; readings will share it'
assert not re.search(r'ts=\\\$\(date', script), 'date(1) per message is a fork per message at this rate'

# Fast enough to draw a line rather than a stair. The Grafana panel rates
# kafka_server_brokertopicmetrics_messagesin_total over 5m and the Streams
# console throughput graph buckets per minute; the topics used to advance 4
# messages a minute in total, which renders as a flat zero.
interval=float(env['INTERVAL_SECONDS'])
per_topic={}
for r in table: per_topic[r[0]]=per_topic.get(r[0],0)+1
slowest=min(per_topic.values())*60.0/interval
assert slowest >= 60, 'slowest device topic is %.1f msg/min; too sparse to draw a line' % slowest
print('render-device-events: %d topics, %.0f msg/min on the slowest device topic, %.0f msg/min fan-in'
      % (ntopics, slowest, len(table)*60.0/interval))
" <<<"$out"

# Generated shell inside generated YAML.
python -I -c "
import sys, yaml, subprocess, os
for d in yaml.safe_load_all(sys.stdin):
    if d and d.get('kind')=='ConfigMap':
        p='.device-events-check.sh'
        open(p,'w',newline=chr(10)).write(d['data']['publish.sh'])
        rc=subprocess.run(['bash','-n',p]).returncode
        os.remove(p)
        sys.exit(rc)
sys.exit('no ConfigMap to check')
" <<<"$out"

# A ConfigMap edit does not touch the pod template, so without a hash of it
# in the pod annotations Argo syncs a new publish.sh and the pod keeps running
# the old one - silently, which is the worst way to find out.
# The || true matters: without it set -e kills the script on grep's empty
# exit status and the operator never sees which assertion failed.
a=$(helm template device-events "$root/charts/hub/device-events" | grep -m1 'checksum/config:' || true)
b=$(helm template device-events "$root/charts/hub/device-events" --set devices[0].tags[0].base=1500 | grep -m1 'checksum/config:' || true)
test -n "$a" || { echo "no checksum/config annotation: script changes will not roll the pod" >&2; exit 1; }
test "$a" != "$b" || { echo "checksum/config did not change when publish.sh did" >&2; exit 1; }

grep -q 'path: charts/hub/device-events' "$root/variants/hub/values-hub.yaml"
echo "render-device-events: ok"
