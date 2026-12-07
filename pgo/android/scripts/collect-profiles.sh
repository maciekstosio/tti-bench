#!/usr/bin/env bash
#
# Run the instrumented app and copy the profiles it writes into config/raw.
#
#   ./scripts/collect-profiles.sh <serial> [runs] [--family ir|frontend]
#
# One profile per launch. Unlike an order file, PGO does not care about the
# order things happened in, so a handful of runs is enough here. What matters
# is that the runs are representative of the work you want optimised.
#
set -euo pipefail
cd "$(dirname "$0")/.."
. ../../shared/android/ndk-env.sh
. ../../shared/android/collect.sh

PKG=com.swmansion.pgo
family=$(gradle_property pgo.family ir)
positional=()
while [ $# -gt 0 ]; do
  case "$1" in
    --family) family="${2:?missing value for --family}"; shift 2 ;;
    *) positional+=("$1"); shift ;;
  esac
done
set -- "${positional[@]:-}"
SERIAL="${1:?usage: $0 <serial> [runs] [--family ir|frontend]}"
RUNS="${2:-5}"
REMOTE=/sdcard/Android/data/$PKG/files/pgo.profraw

apk=$(find app/build/outputs/apk/releaseGenerate -name '*.apk' 2>/dev/null | head -1)
[ -n "$apk" ] || { echo "error: no instrumented APK. Run ./scripts/build.sh --generate" >&2; exit 1; }

collect_runs "$SERIAL" "$apk" "$PKG" "$REMOTE" "config/raw-$family" "$RUNS" 3
echo "next: ./scripts/merge-profiles.sh --family $family"
