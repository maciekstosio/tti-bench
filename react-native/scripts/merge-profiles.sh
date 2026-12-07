#!/usr/bin/env bash
#
# Merge the recorded PGO runs into the profile the optimised build reads.
#
#   ./scripts/merge-profiles.sh <ios|android>
#
# Takes every .profraw in config/<platform>/profiles-pgo and writes
# config/<platform>/merged.profdata.
#
# For a real app this is also where weights belong. Recording several different
# scenarios and combining them with --weighted-input is how you stop a profile
# taken only from startup convincing the compiler that everything else is cold.
# pgo/README.md shows how.
#
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/lib.sh

case "$platform" in
  ios)     profdata=(xcrun llvm-profdata) ;;
  android) android_tools; profdata=("$NDKBIN/llvm-profdata") ;;
esac

set -- "config/$platform/profiles-pgo"/*.profraw
[ -e "$1" ] || {
  echo "error: no profiles in config/$platform/profiles-pgo" >&2
  echo "       ./scripts/collect-profiles.sh $platform pgo <udid or serial>" >&2
  exit 1
}

out="config/$platform/merged.profdata"
"${profdata[@]}" merge -o "$out" "$@"
echo "merged $# profile(s) into $out"
echo "  instrumentation level: $("${profdata[@]}" show "$out" | sed -n 's/^Instrumentation level: *//p')"
echo "next: ./scripts/build.sh $platform --pgo-optimize"
