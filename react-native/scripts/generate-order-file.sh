#!/usr/bin/env bash
#
# Turn the recorded startup orders into the order file the linker takes.
#
#   ./scripts/generate-order-file.sh <ios|android>
#
# Takes every .profraw in config/<platform>/profiles-order-file and writes
# config/<platform>/order.txt. The work is done the way the native examples do
# it, because nothing about it is specific to React Native: the profiles name
# functions in the order they were first called, and the linker wants a list of
# symbols.
#
# The runs are merged first, keeping up to 300 startup orders apart rather than
# averaging them away. llvm-profdata's own default is 100.
#
# iOS needs the baseline app as well. The profile records names from the
# instrumented build, and some Swift ones do not survive into a build without
# instrumentation, so they are looked up in the binary the list will be linked
# into. order-files/ios/scripts/demangle.py explains why.
#
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/lib.sh

set -- "config/$platform/profiles-order-file"/*.profraw
[ -e "$1" ] || {
  echo "error: no profiles in config/$platform/profiles-order-file" >&2
  echo "       ./scripts/collect-profiles.sh $platform order-file <udid or serial>" >&2
  exit 1
}
out="config/$platform/order.txt"

case "$platform" in
  ios)
    exe=$(ios_exe baseline)
    [ -f "$exe" ] || { echo "error: no baseline app. Run ./scripts/build.sh ios --baseline" >&2; exit 1; }
    ../order-files/ios/scripts/generate-order-file.sh --binary "$exe" "$@" > "$out"
    ;;
  android)
    android_tools
    merged=$(mktemp); trap 'rm -f "$merged"' EXIT
    "$NDKBIN/llvm-profdata" merge --temporal-profile-trace-reservoir-size=300 -o "$merged" "$@"
    # ELF needs no name translation. The comments and repeats are dropped to
    # keep the committed file easy to read and to diff.
    "$NDKBIN/llvm-profdata" order "$merged" \
      | awk '!NF || /^#/ { next } seen[$0]++ { next } { print }' > "$out"
    ;;
esac
echo "wrote $(wc -l < "$out" | tr -d ' ') symbols to $out"
echo "next: ./scripts/build.sh $platform --order-file-consume"
