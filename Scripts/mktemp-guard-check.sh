#!/bin/bash
# Scripts/mktemp-guard-check.sh: the self-test scripts must stop when mktemp fails.
# Without a guard, `mktemp -d` returning nothing leaves the temp dir variable empty:
# verify-stamp-check.sh then `cd ""` (a no-op) and runs its fixture (git init, config,
# commit) in the caller's checkout, and gate-tests-check.sh points its stub dir at "".
# Here a fake mktemp is put first on PATH, in two modes: one that fails (exit 1) and
# one that "succeeds" with no output (exit 0, empty), so each half of the guard is
# exercised; each script runs from a throwaway repo that must come out unchanged.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
real_tmp="$(mktemp -d)" || { echo "mktemp-guard-check: mktemp failed" >&2; exit 1; }
[ -n "$real_tmp" ] && [ -d "$real_tmp" ] || { echo "mktemp-guard-check: mktemp gave no directory" >&2; exit 1; }
trap 'rm -rf "$real_tmp"' EXIT
mkdir "$real_tmp/fail" "$real_tmp/empty" "$real_tmp/repo"
printf '#!/bin/sh\nexit 1\n' > "$real_tmp/fail/mktemp"; chmod +x "$real_tmp/fail/mktemp"
printf '#!/bin/sh\nexit 0\n' > "$real_tmp/empty/mktemp"; chmod +x "$real_tmp/empty/mktemp"
printf '#!/bin/bash\nexit 0\n' > "$real_tmp/stub-gate-tests.sh"
fails=0
check() { if [ "$1" = "$2" ]; then echo "ok   $3"; else echo "FAIL $3 (got $1, want $2)"; fails=$((fails+1)); fi; }

fixture_repo() { # fresh repo with one commit and no user config
    rm -rf "$real_tmp/repo"; mkdir "$real_tmp/repo"
    ( cd "$real_tmp/repo" && git init -q && echo a > f && git add f \
        && git -c user.email=x@x -c user.name=x commit -q -m base ) || return 1
}
snapshot() { ( cd "$real_tmp/repo" && git rev-list --count HEAD && git status --porcelain && git config --local --get user.email; true ); }

for mode in fail empty; do
    bin="$real_tmp/$mode"
    if [ "$mode" = fail ]; then msg="mktemp failed"; else msg="mktemp gave no directory"; fi

    fixture_repo; before="$(snapshot)"
    out="$(cd "$real_tmp/repo" && PATH="$bin:$PATH" bash "$root/Scripts/verify-stamp-check.sh" 2>&1)"; rc=$?
    [ "$rc" != 0 ]; check $? 0 "verify-stamp-check ($mode mktemp): non-zero exit (rc=$rc)"
    case "$out" in *"$msg"*) r=0 ;; *) r=1 ;; esac; check $r 0 "verify-stamp-check ($mode mktemp): reported ('$msg')"
    [ "$before" = "$(snapshot)" ]; check $? 0 "verify-stamp-check ($mode mktemp): caller's repo untouched"

    fixture_repo
    out="$(cd "$real_tmp/repo" && PATH="$bin:$PATH" GATE_TESTS_UNDER_CHECK="$real_tmp/stub-gate-tests.sh" bash "$root/Scripts/gate-tests-check.sh" 2>&1)"; rc=$?
    [ "$rc" != 0 ]; check $? 0 "gate-tests-check ($mode mktemp): non-zero exit (rc=$rc)"
    case "$out" in *"$msg"*) r=0 ;; *) r=1 ;; esac; check $r 0 "gate-tests-check ($mode mktemp): reported ('$msg')"
    case "$out" in *"ok   all required present"*) r=1 ;; *) r=0 ;; esac; check $r 0 "gate-tests-check ($mode mktemp): no case runs against an empty stub dir"
done
[ "$fails" = 0 ] && echo "=== mktemp-guard-check: PASS" || echo "=== mktemp-guard-check: $fails FAILED"
exit "$fails"
