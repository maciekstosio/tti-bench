#!/usr/bin/env bash
#
# Build the app in one of its modes.
#
#   ./scripts/build.sh <ios|android> --baseline              nothing added
#
#   ./scripts/build.sh <ios|android> --order-file-generate   instrumented, records the startup order
#   ./scripts/build.sh <ios|android> --order-file-consume    linked with the order file
#
#   ./scripts/build.sh <ios|android> --pgo-generate          instrumented, records a profile
#   ./scripts/build.sh <ios|android> --pgo-optimize          compiled against the profile
#
# Each technique has its own pair, a build that records and a build that uses
# the recording, exactly as in the native examples. The baseline is shared.
#
# Every mode is the stock Release build with one setting changed. On iOS that
# is the build setting STARTUP_MODE, read by the settings ios/Podfile writes.
# On Android it is the Gradle property startup.mode, read by
# modules/startup-work/android/build.gradle.
#
# Products land in build/<platform>/<mode>/, one folder per mode, so the builds
# sit side by side and can be compared.
#
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/lib.sh

mode=""
while [ $# -gt 0 ]; do
  case "$1" in
    --baseline)            mode=baseline;           shift ;;
    --order-file-generate) mode=orderfile_generate; shift ;;
    --order-file-consume)  mode=orderfile_consume;  shift ;;
    --pgo-generate)        mode=pgo_generate;       shift ;;
    --pgo-optimize)        mode=pgo_optimize;       shift ;;
    -h|--help)             sed -n '2,/^set -euo/p' "$0" | sed 's/^# \{0,1\}//; $d'; exit 0 ;;
    *) echo "error: unexpected argument $1" >&2; exit 2 ;;
  esac
done
[ -n "$mode" ] || {
  echo "error: pick --baseline, --order-file-generate, --order-file-consume," >&2
  echo "       --pgo-generate or --pgo-optimize" >&2
  exit 2
}

needs() {   # needs <file> <the command that makes it>
  [ -s "$1" ] && return
  echo "error: $1 is missing, and this build reads it. Make it with:" >&2
  echo "         $2" >&2
  exit 1
}
case "$mode" in
  orderfile_consume) needs "config/$platform/order.txt" "./scripts/generate-order-file.sh $platform" ;;
  pgo_optimize)      needs "config/$platform/merged.profdata" "./scripts/merge-profiles.sh $platform" ;;
esac

require_build_tools
out="build/$platform/$mode"
log=$(mktemp)
# Timestamp reference, so that a build which relinked can be told apart from
# one that found nothing to do.
marker=$(mktemp); trap 'rm -f "$log" "$marker"' EXIT

build_ios() {
  [ -d ios/Pods ] || {
    echo "error: the pods are not installed. Run:" >&2
    echo "         bundle install && (cd ios && bundle exec pod install)" >&2
    exit 1
  }

  # Xcode does not treat the profile as an input, so after merging again an
  # incremental build would keep the old optimisation decisions. Dropping the
  # module's own objects makes it recompile, and nothing else has to.
  rm -rf "$out/Build/Intermediates.noindex/Pods.build/Release-iphonesimulator/StartupWork.build"

  if ! xcodebuild -workspace ios/StartupRN.xcworkspace -scheme StartupRN \
         -configuration Release -sdk iphonesimulator \
         -destination 'generic/platform=iOS Simulator' ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
         -derivedDataPath "$PWD/$out" STARTUP_MODE="$mode" build > "$log" 2>&1; then
    grep -E 'error:' "$log" | sort -u >&2 || true
    tail -20 "$log" >&2; exit 1
  fi

  # A stale or mismatched profile shows up only as a compiler warning, easy to
  # miss in a full build log, so surface it here.
  grep -E 'warning:.*(profile|hash mismatch)' "$log" | sort -u | sed 's/^/  /' || true

  local exe; exe=$(ios_exe "$mode")
  if [ "$mode" = orderfile_consume ]; then
    # -order_file_statistics makes ld64 name every entry it could not place,
    # and it says nothing when it placed them all. The verdict is kept next to
    # the product for verify.sh, and only when the linker actually ran.
    if [ "$exe" -nt "$marker" ]; then
      grep 'ld: warning.*order_file' "$log" | sed 's/.*ld: warning/ld: warning/' \
        > "$out/order-file-warnings.txt" || true
    fi
    [ ! -f "$out/order-file-warnings.txt" ] || sed 's/^/  /' "$out/order-file-warnings.txt"
  fi

  check_counters "$(xcrun llvm-objdump -h "$exe" | grep -c '__llvm_prf_cnts' || true)" "$exe"
  xcrun llvm-objdump -d --no-show-raw-insn "$exe" > "$out/StartupRN.asm"
  echo "built $mode -> $(ios_app "$mode")"
}

build_android() {
  android_tools
  if ! (cd android && ./gradlew app:assembleRelease \
          -Pstartup.mode="$mode" -PreactNativeArchitectures=arm64-v8a) > "$log" 2>&1; then
    tail -40 "$log" >&2; exit 1
  fi
  grep -i 'warning:.*profile' "$log" | sort -u | sed 's/^/  /' || true

  # The next build overwrites both of these, so each mode keeps its own copy.
  mkdir -p "$out"
  local merged lib cxx built
  merged=$(find android/app/build/intermediates/merged_native_libs/release \
             -name libstartupwork.so | head -1)
  lib=$(android_lib "$mode")
  cp "$merged" "$lib"
  cp android/app/build/outputs/apk/release/app-release.apk "$out/app.apk"

  # AGP configures CMake once per set of arguments, in a directory named by a
  # hash of them, and keeps the logs beside it. A build that relinked leaves a
  # library newer than the marker there. One that did not leaves nothing new,
  # and the library in the APK is then matched byte for byte against the ones
  # built so far to find the configuration in force.
  cxx=modules/startup-work/android/build/intermediates/cxx
  built=$(find "$cxx" -path '*/obj/*/libstartupwork.so' -newer "$marker" 2>/dev/null | head -1)
  local relinked=true
  if [ -z "$built" ]; then
    relinked=false
    for candidate in "$cxx"/*/*/obj/arm64-v8a/libstartupwork.so; do
      cmp -s "$lib" "$candidate" && built="$candidate" && break
    done
  fi
  # CMake says which flags it chose with message(STATUS), which Gradle keeps in
  # its own log rather than printing.
  [ -z "$built" ] || grep -o 'startupwork:.*' \
    "${built%/obj/*}/logs/arm64-v8a/configure_stdout.txt" | sed 's/^/  /' || true

  if [ "$mode" = orderfile_consume ]; then
    # lld names every order file entry it could not place. Kept for verify.sh,
    # and only when the linker actually ran, because a build that relinked
    # nothing has no verdict to give.
    if $relinked; then
      grep 'symbol ordering' "$log" > "$out/order-file-warnings.txt" || true
    else
      echo "  nothing to relink, so the linker's report is the one from its last run"
    fi
    [ ! -f "$out/order-file-warnings.txt" ] || sed 's/^/  /' "$out/order-file-warnings.txt"
  fi

  check_counters "$("$NDKBIN/llvm-objdump" -h "$lib" | grep -c '__llvm_prf_cnts' || true)" "$lib"
  "$NDKBIN/llvm-objdump" -d "$lib" > "${lib%.so}.asm"
  echo "built $mode with NDK $NDK_VERSION -> $out/app.apk"
  echo "  the module's library kept at $lib"
}

# Only the two recording builds may carry profile counters.
check_counters() {   # check_counters <count> <binary>
  case "$mode" in
    *_generate)
      [ "$1" -gt 0 ] || { echo "error: the instrumented build has no profile counters" >&2; exit 1; } ;;
    *)
      [ "$1" -eq 0 ] || { echo "error: $2 carries profile counters, so it is an instrumented build" >&2; exit 1; } ;;
  esac
}

"build_$platform"
