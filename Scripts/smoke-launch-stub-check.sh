#!/bin/bash
# Scripts/smoke-launch-stub-check.sh: runs the REAL Scripts/smoke-launch.sh against stub
# "First Light.app" bundles (shell-script executables, no build, never the real app) and
# checks the gate fails closed:
#   - a stub that runs fine and goes down on SIGTERM with exit 3 -> smoke-launch exits non-zero,
#     and never prints "SMOKE PASS"
#   - a stub that exits 0 on SIGTERM (control) -> smoke-launch exits 0 and prints "SMOKE PASS"
#   - a stub that ignores SIGTERM (has to be SIGKILLed) -> non-zero
#
# SMOKE_LAUNCH_UNDER_CHECK=<path> runs the check against another copy of smoke-launch.sh
# (it must sit next to its smoke-status.sh), to show the check going RED on a gutted gate.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
SL="${SMOKE_LAUNCH_UNDER_CHECK:-$here/smoke-launch.sh}"
work=$(mktemp -d /tmp/fl-smoke-stub.XXXXXX) || { echo "mktemp failed" >&2; exit 1; }
[ -n "$work" ] && [ -d "$work" ] || { echo "mktemp gave no directory" >&2; exit 1; }
trap 'rm -rf "$work"' EXIT
fails=0
want() { if [ "$3" = "$2" ]; then echo "ok   $1 (got $3)"; else echo "FAIL $1 (got $3, want $2)"; fails=$((fails+1)); fi; }

# make_app <name> <sigterm-body>: a bundle with the layout smoke-launch.sh checks and a script executable.
make_app() {
    local app="$work/$1.app" body="$2"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/first-light_Apple1Core.bundle/ROMs" \
             "$app/Contents/Resources/first-light_Apple1Software.bundle/ROMs" \
             "$app/Contents/Resources/first-light_FirstLight.bundle"
    : > "$app/Contents/Resources/first-light_Apple1Core.bundle/ROMs/wozmon.bin"
    : > "$app/Contents/Resources/first-light_Apple1Software.bundle/ROMs/apple1basic.bin"
    cat > "$app/Contents/MacOS/First Light" <<STUB
#!/bin/bash
if [ "\${1:-}" = "--resource-check" ]; then
    echo "resource-check PASS Apple1Core stub"
    echo "resource-check PASS Apple1Software stub"
    echo "resource-check PASS FirstLight stub"
    exit 0
fi
$body
while :; do sleep 0.2; done
STUB
    chmod +x "$app/Contents/MacOS/First Light"
    echo "$app"
}

run_smoke() { # $1 = app; sets rc and out
    out=$(zsh "$SL" "$1" 1 2>&1); rc=$?
}

app=$(make_app exit3 "trap 'exit 3' TERM")
run_smoke "$app"
[ "$rc" != 0 ] && r=nonzero || r=zero
want "app exiting 3 on SIGTERM -> smoke-launch exits non-zero" nonzero "$r"
case "$out" in *"SMOKE PASS"*) r=printed ;; *) r=absent ;; esac
want "app exiting 3 on SIGTERM -> no SMOKE PASS" absent "$r"

app=$(make_app good "trap 'exit 0' TERM")
run_smoke "$app"
want "app exiting 0 on SIGTERM -> smoke-launch exits 0" 0 "$rc"
case "$out" in *"SMOKE PASS"*) r=printed ;; *) r=absent ;; esac
want "app exiting 0 on SIGTERM -> SMOKE PASS printed" printed "$r"

app=$(make_app deaf "trap '' TERM")
run_smoke "$app"
[ "$rc" != 0 ] && r=nonzero || r=zero
want "app ignoring SIGTERM -> smoke-launch exits non-zero" nonzero "$r"

[ "$fails" = 0 ] && echo "=== smoke-launch-stub-check: PASS" || echo "=== smoke-launch-stub-check: $fails FAILED"
exit "$fails"
