#!/usr/bin/env bash
#
# Run an instrumented build and keep the profiles it writes.
#
#   ./scripts/collect-profiles.sh <ios|android> order-file <udid or serial> [runs]
#   ./scripts/collect-profiles.sh <ios|android> pgo <udid or serial> [runs]
#
# The second argument says which recording build to run, the one made by
# --order-file-generate or the one made by --pgo-generate. Each launch writes
# one profile, from the moment the first screen is up.
#
# For an order file six launches are taken by default, because part of the
# startup path runs on other threads, so the order differs from launch to
# launch and the layout can be built from a consensus. For PGO it is five.
#
# Profiles land in config/<platform>/profiles-order-file or profiles-pgo, as
# run-NN.profraw, replacing whatever was there.
#
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/lib.sh

usage="usage: $0 <ios|android> <order-file|pgo> <udid or serial> [runs]"
case "${1:-}" in
  order-file) mode=orderfile_generate; flag=--order-file-generate; runs=6
              next="./scripts/generate-order-file.sh $platform" ;;
  pgo)        mode=pgo_generate; flag=--pgo-generate; runs=5
              next="./scripts/merge-profiles.sh $platform" ;;
  *) echo "$usage" >&2; exit 2 ;;
esac
dest="config/$platform/profiles-$1"
target="${2:?$usage}"
runs="${3:-$runs}"
# Long enough for the JavaScript to load and the first screen to appear, which
# is when the app writes its profile.
wait=4

case "$platform" in
  ios)
    . ../shared/ios/collect.sh
    app=$(ios_app "$mode")
    [ -d "$app" ] || { echo "error: no instrumented app. Run ./scripts/build.sh ios $flag" >&2; exit 1; }
    staging=$(mktemp -d); trap 'rm -rf "$staging"' EXIT
    ios_install "$target" 0 "$app"
    ios_launch_runs "$target" 0 "$BUNDLE_ID" "$staging" run "$runs" "$wait"
    ios_copy_out "$staging" "$dest"
    [ "$PROFILE_COUNT" -gt 0 ] || {
      echo "error: no profiles were written. The app writes its profile once the" >&2
      echo "       first screen is up, and says so in the banner at the top." >&2
      exit 1
    }
    echo
    echo "$PROFILE_COUNT profile(s) in $dest"
    ;;
  android)
    android_tools
    . ../shared/android/collect.sh
    apk="build/android/$mode/app.apk"
    [ -f "$apk" ] || { echo "error: no instrumented APK. Run ./scripts/build.sh android $flag" >&2; exit 1; }
    collect_runs "$target" "$apk" "$PACKAGE" \
      "/sdcard/Android/data/$PACKAGE/files/startup.profraw" "$dest" "$runs" "$wait"
    ;;
esac
echo "next: $next"
