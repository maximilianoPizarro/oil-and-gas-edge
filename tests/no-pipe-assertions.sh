#!/usr/bin/env bash
# Guards the test suite against its own worst failure mode.
#
# `printf '%s\n' "$out" | grep -q X` looks harmless and is not. grep -q exits
# at the first match; printf is then killed by SIGPIPE and returns 141; and
# set -o pipefail at the top of every test turns that into a failed
# assertion. So the test reports that X is missing at exactly the moment X is
# present - a false negative that points at the chart instead of at itself.
#
# It only fires once the rendered output passes the 64KB pipe buffer, so the
# assertion passes for months and then one added resource flips it. That is
# what happened: control-room grew to 72KB when the trial-reset CronJob
# landed, and render-control-room.sh started insisting the StatefulSet was
# gone while `helm template | grep` found it on line 1100. console-links is
# at 56KB and would have been next.
#
# A herestring has no upstream process to kill: `grep -q X <<<"$out"`.
#
# grep -c and bare grep read their input to the end, so they never raise the
# signal and are allowed here.
#
# The detection is in Python rather than grep -P, partly for portability and
# partly because writing this check in the shell is how you reintroduce the
# very trap it looks for: `hits=$(grep ... | wc -l)` under pipefail aborts
# the moment grep matches nothing, which is the common case.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)

python - "$root" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
# printf, a pipe, then a grep whose flag cluster contains q. The \n may be
# written as an escape or as a literal newline inside the single quotes.
pattern = re.compile(
    r"""printf\s+'%s(?:\\n|\n)'\s+"\$\{?\w+\}?"\s*\|\s*grep\s+-[A-Za-z]*q""",
)

bad = []
for path in sorted((root / "tests").glob("*.sh")):
    if path.name == "no-pipe-assertions.sh":
        continue
    text = path.read_text(encoding="utf-8")
    for m in pattern.finditer(text):
        bad.append((path.name, text[: m.start()].count("\n") + 1))

for name, line in bad:
    print(f"{name}:{line}: pipes printf into an early-exiting grep -q", file=sys.stderr)
if bad:
    print('  use a herestring instead:  grep -q \'pattern\' <<<"$out"', file=sys.stderr)
    print("  see the comment at the top of tests/no-pipe-assertions.sh", file=sys.stderr)
    sys.exit(1)
PY

echo "no-pipe-assertions: ok"
