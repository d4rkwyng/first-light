#!/bin/bash
# Scripts/build-shader.sh: compile Shaders/CRT.metal into the CRT.metallib that
# ships in the app. Run it after editing the shader, and commit the result.
#
# The deployment target matters: without it, metal compiles for the macOS of
# the build machine, and the shader does not load on an older one (the monitor
# is black). CRTShaderTests checks it. Needs Xcode with the Metal toolchain.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
xcrun -sdk macosx metal -mmacosx-version-min=15.0 Shaders/CRT.metal \
    -o Sources/FirstLight/Resources/CRT.metallib
echo "built Sources/FirstLight/Resources/CRT.metallib for macOS 15"
