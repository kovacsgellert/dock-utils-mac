#!/bin/bash
# Run the tests. With only the Command Line Tools installed (no Xcode),
# SwiftPM doesn't find Swift Testing on its own: point it there.
# Usage: ./scripts/test.sh [swift test options]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEV="$(xcode-select -p)"
if [[ "$DEV" == */CommandLineTools ]]; then
  FW="$DEV/Library/Developer/Frameworks"
  LIB="$DEV/Library/Developer/usr/lib"
  # Newer Command Line Tools keep the @Test macro plugin in a folder of its own.
  PLUGINS=()
  TESTING_PLUGINS="$DEV/usr/lib/swift/host/plugins/testing"
  [ -d "$TESTING_PLUGINS" ] && PLUGINS=(-Xswiftc -plugin-path -Xswiftc "$TESTING_PLUGINS")
  exec swift test --package-path "$ROOT" \
    ${PLUGINS[@]+"${PLUGINS[@]}"} \
    -Xswiftc -F -Xswiftc "$FW" \
    -Xlinker -F -Xlinker "$FW" -Xlinker -rpath -Xlinker "$FW" -Xlinker -rpath -Xlinker "$LIB" \
    "$@"
fi
exec swift test --package-path "$ROOT" "$@"
