#!/bin/bash
# Scripts/gate-tests-check.sh: gate-tests.sh must FAIL when a required script test is missing
# (it used to pick them up only by glob, so a deleted or renamed one dropped out of CI silently).
set -u
here="$(cd "$(dirname "$0")" && pwd)"
req="smoke-status-check smoke-launch-stub-check verify-stamp-check gate-tests-check mktemp-guard-check"
bad=0
run() { # $1 = label, $2 = expected exit (0 or nonzero), $3.. = required names to leave out
    local label=$1 want=$2; shift 2
    local d; d=$(mktemp -d) || { echo "gate-tests-check: mktemp failed" >&2; exit 1; }
    [ -n "$d" ] && [ -d "$d" ] || { echo "gate-tests-check: mktemp gave no directory" >&2; exit 1; }
    for n in $req; do
        case " $* " in *" $n "*) continue ;; esac
        printf '#!/bin/bash\nexit 0\n' > "$d/$n.sh"
    done
    GATE_TESTS_DIR="$d" bash "${GATE_TESTS_UNDER_CHECK:-$here/gate-tests.sh}" >/dev/null 2>&1; rc=$?
    rm -r "$d"
    if { [ "$want" = 0 ] && [ "$rc" = 0 ]; } || { [ "$want" != 0 ] && [ "$rc" != 0 ]; }; then
        echo "ok   $label (exit $rc)"
    else
        echo "FAIL $label (exit $rc, want $want)"; bad=$((bad + 1))
    fi
}
run "all required present: passes" 0
for n in $req; do
    [ "$n" = gate-tests-check ] && continue
    run "$n missing: fails" 1 "$n"
done
[ "$bad" = 0 ] && echo "=== gate-tests-check: PASS" || echo "=== gate-tests-check: $bad FAILED"
exit "$bad"
