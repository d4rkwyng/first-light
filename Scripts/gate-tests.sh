#!/bin/bash
# Scripts/gate-tests.sh: runs the shell tests of the release and test GATES
# and the repo's other script tests. Run by CI (tests.yml).
#
#   Scripts/gate-tests.sh
#
# Exit status: 0 when every test passed. Script tests are named explicitly or
# match *-hook-check.sh / verify-*-check.sh (verify-stamp-check.sh and a
# prepush-hook-check.sh are picked up on landing). Scripts that are not script
# tests (verify-tapes.sh, smoke-launch.sh) do not match.
set -u
here="${GATE_TESTS_DIR:-$(cd "$(dirname "$0")" && pwd)}"   # GATE_TESTS_DIR: only for gate-tests-check.sh
# REQUIRED tests are listed explicitly: a missing or renamed one fails (bash cannot open it) instead of
# silently dropping out of CI. The glob below only ADDS new ones.
# REQUIRED tests are listed explicitly: a missing or renamed one fails (bash cannot open it) instead of
# silently dropping out of CI. The glob below only ADDS new ones.
tests=" smoke-status-check smoke-launch-stub-check verify-stamp-check gate-tests-check mktemp-guard-check "
for f in "$here"/*-hook-check.sh "$here"/verify-*-check.sh; do
    [ -f "$f" ] || continue
    n="$(basename "$f" .sh)"
    case "$tests" in *" $n "*) ;; *) tests="$tests$n " ;; esac
done
bad=0
for t in $tests; do
    echo "=== $t"
    if bash "$here/$t.sh"; then echo "=== $t: PASS"; else echo "=== $t: FAIL"; bad=$((bad + 1)); fi
done
[ "$bad" = 0 ] && echo "gate-tests: all passed" || echo "gate-tests: $bad FAILED" >&2
exit "$bad"
