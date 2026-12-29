#!/bin/zsh
# Fails when a selfTest() in Sources did not run: each definition prints "selftest ran: Notchly/<File>.swift"
# (selfTestRan() is its first line), so a lost call, or a definition without that line, shows up here.
# Usage: scripts/selftest-coverage.sh <selftest output file>
set -euo pipefail
cd "${0:A:h}/.."
log=$1
fail=0
for f in $(grep -rl --include='*.swift' 'func[[:space:]][[:space:]]*selfTest[[:space:]]*(' Sources); do
  id="Notchly/${f:t}"
  defs=$(grep -c 'func[[:space:]][[:space:]]*selfTest[[:space:]]*(' $f)
  marks=$(grep -c '^ *selfTestRan()$' $f || true)
  ran=$(grep -Fcx "selftest ran: $id" $log || true)
  if (( marks != defs )); then echo "selftest coverage: $f has $defs selfTest() but $marks selfTestRan() lines"; fail=1; fi
  if (( ran != defs )); then echo "selftest coverage: $id defines $defs selfTest() but $ran ran"; fail=1; fi
done
total=$(grep -rh --include='*.swift' 'func[[:space:]][[:space:]]*selfTest[[:space:]]*(' Sources | wc -l | tr -d ' ')
(( fail == 0 )) && echo "selftest coverage: all $total selfTest() definitions ran"
exit $fail
