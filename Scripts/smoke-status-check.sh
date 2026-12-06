#!/bin/bash
# Scripts/smoke-status-check.sh: checks that the smoke launch fails closed on
# the app's status after SIGTERM. smoke_term_status_ok must accept only exit
# status 0 or 143 from an app that obeyed SIGTERM, and Scripts/smoke-launch.sh
# must source the helper and call it before it reports "launch ok" (so the
# status is no longer discarded). The real smoke launch needs a packaged app
# and signals it, so it is not run here; this is a function test plus a check
# of the wiring, not an end-to-end run.
#
# FL_SCRIPTS_ROOT=<dir> points the check at another checkout (to show it
# failing against the unfixed script).
set -u
here="$(cd "$(dirname "$0")" && pwd)"
S="${FL_SCRIPTS_ROOT:-$here}"
fails=0
want() { if [ "$3" = "$2" ]; then echo "ok   $1 (got $3)"; else echo "FAIL $1 (got $3, want $2)"; fails=$((fails+1)); fi; }
if [ -f "$S/smoke-status.sh" ]; then
    . "$S/smoke-status.sh"
    smoke_term_status_ok 0 0; want "exit 0 after SIGTERM passes" 0 $?
    smoke_term_status_ok 143 0; want "exit 143 (killed by SIGTERM) passes" 0 $?
    smoke_term_status_ok 3 0; want "exit 3 after SIGTERM -> FAIL" 1 $?
    smoke_term_status_ok 134 0; want "exit 134 (abort) after SIGTERM -> FAIL" 1 $?
    smoke_term_status_ok 137 1; want "ignored SIGTERM, SIGKILLed -> FAIL" 1 $?
    smoke_term_status_ok 0 1; want "ignored SIGTERM even with status 0 -> FAIL" 1 $?
    smoke_term_status_ok "" 0; want "no status -> FAIL" 1 $?
else
    echo "FAIL no smoke-status.sh helper: the status after SIGTERM is not checked"; fails=$((fails+1))
fi
grep -q 'smoke-status.sh' "$S/smoke-launch.sh"; want "smoke-launch.sh sources the helper" 0 $?
awk '/smoke_term_status_ok/ { c = NR } /^echo "launch ok/ { o = NR } END { exit !(c && o && c < o) }' "$S/smoke-launch.sh"
want "smoke-launch.sh checks the status before 'launch ok'" 0 $?
exit $fails
