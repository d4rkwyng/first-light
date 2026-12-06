# Sourced (bash or zsh) by Scripts/smoke-launch.sh.
#
#   smoke_term_status_ok RC IGNORED
#
# The smoke launch ends the app with SIGTERM (it has no Quit event). It
# passes only if the app went down by it: exit status 0 (it handled the signal
# and quit cleanly) or 143 (killed by SIGTERM), and it did not have to be
# SIGKILLed (IGNORED=1). Any other status is a crash or failed shutdown the
# script used to discard (`wait ... || true`).
smoke_term_status_ok() {
    [ "${2:-0}" = 0 ] || return 1
    case "${1:-}" in 0|143) return 0 ;; *) return 1 ;; esac
}
