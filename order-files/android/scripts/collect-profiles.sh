#!/usr/bin/env bash
#
# Run the instrumented app and copy the profiles it writes into config/profiles.
#
#   ./scripts/collect-profiles.sh <serial> [runs]
#
# Each launch writes one temporal profile. Several launches are worth taking
# because part of the startup path runs on a worker thread, so the order differs
# between runs and the layout can be built from a consensus.
#
set -euo pipefail
cd "$(dirname "$0")/.."
. ../../shared/android/ndk-env.sh
. ../../shared/android/collect.sh

PKG=com.swmansion.orderfiles
SERIAL="${1:?usage: $0 <serial> [runs]}"
RUNS="${2:-6}"
REMOTE=/sdcard/Android/data/$PKG/files/orderfiles.profraw

apk=$(find app/build/outputs/apk/releaseGenerateOrderFile -name '*.apk' 2>/dev/null | head -1)
[ -n "$apk" ] || { echo "error: no instrumented APK. Run ./scripts/build.sh --generate" >&2; exit 1; }

collect_runs "$SERIAL" "$apk" "$PKG" "$REMOTE" config/profiles "$RUNS" 2
echo "next: ./scripts/merge-profiles.sh"
