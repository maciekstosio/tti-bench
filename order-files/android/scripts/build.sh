#!/usr/bin/env bash
#
# Build one of the three variants.
#
#   ./scripts/build.sh --baseline            plain release, nothing added
#   ./scripts/build.sh --generate            instrumented, writes a profile
#   ./scripts/build.sh --consume [--route R] laid out from the recorded startup
#
#   --route auto        take the linker route where lld supports it (default)
#   --route linker      require --bp-startup-sort, and fail if it is missing
#   --route orderfile   ignore --bp-startup-sort and use config/order.txt
#
# EXAMPLES_NDK_VERSION overrides the NDK for one command, which is how the
# two routes can be compared on one machine. Products land in
# app/build/outputs/apk/<variant>/.
#
set -euo pipefail
cd "$(dirname "$0")/.."
. ../../shared/android/ndk-env.sh

route=auto
variant=""
while [ $# -gt 0 ]; do
  case "$1" in
    --baseline) variant=release; shift ;;
    --generate) variant=releaseGenerateOrderFile; shift ;;
    --consume)  variant=releaseConsumeOrderFile; shift ;;
    --route)    route="${2:?missing value for --route}"; shift 2 ;;
    -h|--help)  sed -n '2,/^set -euo/p' "$0" | sed 's/^# \{0,1\}//; $d'; exit 0 ;;
    *) echo "error: unexpected argument $1" >&2; exit 2 ;;
  esac
done
[ -n "$variant" ] || { echo "error: pick --baseline, --generate or --consume" >&2; exit 2; }
case "$route" in auto|linker|orderfile) ;; *)
  echo "error: --route takes auto, linker or orderfile" >&2; exit 2 ;;
esac

if [ "$variant" = releaseConsumeOrderFile ]; then
  have_profile=false; [ -s config/merged.profdata ] && have_profile=true
  have_order=false;   [ -s config/order.txt ]       && have_order=true
  if { [ "$route" = linker ] && ! $have_profile; } \
  || { [ "$route" = orderfile ] && ! $have_order; } \
  || { [ "$route" = auto ] && ! $have_profile && ! $have_order; }; then
    echo "error: the inputs for --route $route are not there yet." >&2
    echo "       ./scripts/build.sh --generate" >&2
    echo "       ./scripts/collect-profiles.sh <serial> 6" >&2
    echo "       ./scripts/merge-profiles.sh" >&2
    echo "       ./scripts/generate-order-file.sh > config/order.txt" >&2
    exit 1
  fi
fi

mkdir -p build
task="assemble$(printf '%s' "${variant:0:1}" | tr '[:lower:]' '[:upper:]')${variant:1}"
log=$(mktemp)
# Timestamp reference, so that a build which relinked the library can be told
# apart from one that found nothing to do. The log keeps being written to, so
# it cannot serve as its own reference.
marker=$(mktemp); trap 'rm -f "$log" "$marker"' EXIT
if ! ./gradlew "app:$task" \
     -PndkVersion="$NDK_VERSION" \
     -Porderfiles.route="$route" > "$log" 2>&1; then
  tail -40 "$log" >&2; exit 1
fi

# AGP configures CMake once per set of arguments, in a directory named by a
# hash of them, and keeps the configure and build logs beside it. A build that
# relinked leaves a library newer than the marker there. One that did not, for
# instance after switching back to an NDK that was configured earlier, leaves
# nothing new, and the library in the APK is then matched byte for byte against
# the ones built so far to find the configuration in force.
lib=$(find "app/build/intermediates/merged_native_libs/$variant" -name liborderfiles.so | head -1)
built=$(find app/build/intermediates/cxx -path '*/obj/*/liborderfiles.so' \
          -newer "$marker" 2>/dev/null | head -1)
relinked=true
if [ -z "$built" ]; then
  relinked=false
  for candidate in app/build/intermediates/cxx/RelWithDebInfo/*/obj/arm64-v8a/liborderfiles.so; do
    cmp -s "$lib" "$candidate" && built="$candidate" && break
  done
fi
[ -n "$built" ] || { echo "error: no configuration under app/.cxx produced $lib" >&2; exit 1; }
hash=$(basename "${built%/obj/*}")
logs="app/build/intermediates/cxx/RelWithDebInfo/$hash/logs/arm64-v8a"
configured="app/.cxx/RelWithDebInfo/$hash/arm64-v8a"

# CMake decides which flags to use at configure time and says so with
# message(STATUS), which Gradle keeps in its own log rather than printing. The
# decision is the interesting part of this build, so it gets surfaced here.
# A cached configure writes no new log, and the one kept beside it still
# describes the configuration in force.
grep -o 'orderfiles:.*' "$logs/configure_stdout.txt" | sed 's/^/  /' || true

apk=$(find "app/build/outputs/apk/$variant" -name '*.apk' | head -1)
echo "built $variant with NDK $NDK_VERSION -> $apk"

if [ "$variant" = releaseConsumeOrderFile ]; then
  # Both routes report on themselves, and the reports are worth keeping because
  # verify.sh reads them as the linker's own verdict. lld names every order file
  # entry it could not place, and --verbose-bp-section-orderer counts what the
  # linker route managed to order.
  # The order file warnings reach the Gradle console, but the balanced
  # partitioning report is written to the native build's stdout, which AGP
  # keeps in its own log rather than echoing. Both are read from where they
  # actually land, and stored beside the configuration they describe.
  if $relinked; then
    grep 'symbol ordering' "$log" > "$configured/order-file-warnings.txt" || true
    sed -n '/balanced partitioning/,/page fault curve/p' \
      "$logs/build_stdout_orderfiles.txt" > "$configured/bp-report.txt"
  else
    echo "  nothing to relink, so the linker's reports are the ones from its last run"
  fi
  # verify.sh reads these three from build/. Copying them out of the
  # configuration in force on every build keeps them describing the library in
  # the APK, also after a switch to another NDK or route and back.
  for report in route.txt order-file-warnings.txt bp-report.txt; do
    rm -f "build/$report"
    if [ -f "$configured/$report" ]; then cp "$configured/$report" build/; fi
  done
  echo "  layout route: $(cat build/route.txt)"
  cat build/order-file-warnings.txt build/bp-report.txt 2>/dev/null | sed 's/^/  /' || true
fi

if [ "$variant" = releaseGenerateOrderFile ]; then
  echo "  profile sections: $("$NDKBIN/llvm-readelf" -S "$lib" | grep -c llvm_prf)"
fi
