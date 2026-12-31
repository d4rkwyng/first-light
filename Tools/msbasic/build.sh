#!/bin/bash
# Builds ios/Tapes/microsoft-basic.bin: Microsoft's own 6502 BASIC 1.1 source
# (MIT, github.com/microsoft/BASIC-M6502) with apple1.patch, which adds the
# Apple-1 as one more machine it supports.
# build.sh          rebuild the file
# build.sh --check  fail if the committed file is not what this builds
set -euo pipefail
cd "$(dirname "$0")"
commit=7460af2c03ae19c0e60ff327489229d2005b9357
blob=51c07c918deb2c9ff2c13c6c472d1a5826be6a9e
out=../../ios/Tapes/microsoft-basic.bin
work=$(mktemp -d "${TMPDIR:-/tmp}/msbasic.XXXXXX")
trap 'rm -rf "$work"' EXIT
curl -sSfL -o "$work/m6502.asm" "https://raw.githubusercontent.com/microsoft/BASIC-M6502/$commit/m6502.asm"
[ "$(git hash-object "$work/m6502.asm")" = "$blob" ] || { echo "error: not the expected source" >&2; exit 1; }
patch -s "$work/m6502.asm" apple1.patch
python3 assemble.py "$work/m6502.asm" "$work/out.bin"
if [ "${1:-}" = --check ]; then
  cmp "$work/out.bin" "$out" && echo "microsoft-basic.bin matches its source"
else
  cp "$work/out.bin" "$out"
fi
