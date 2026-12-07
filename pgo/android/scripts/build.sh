#!/usr/bin/env bash
#
# Build one of the three variants.
#
#   ./scripts/build.sh --baseline              plain release, no profile
#   ./scripts/build.sh --generate [--family F] instrumented, writes a profile
#   ./scripts/build.sh --optimize [--family F] recompiled against the profile
#
#   --family ir         -fprofile-generate / -fprofile-use  (default)
#   --family frontend   -fprofile-instr-generate / -fprofile-instr-use
#
# The family has to match between the instrumented build and the optimised
# one. Clang accepts the wrong pairing without a word, which is the reason
# this demo carries both.
#
set -euo pipefail
cd "$(dirname "$0")/.."
. ../../shared/android/ndk-env.sh

family=$(gradle_property pgo.family ir)
variant=""
while [ $# -gt 0 ]; do
  case "$1" in
    --baseline) variant=release; shift ;;
    --generate) variant=releaseGenerate; shift ;;
    --optimize) variant=releaseOptimize; shift ;;
    --family)   family="${2:?missing value for --family}"; shift 2 ;;
    -h|--help)  sed -n '2,/^set -euo/p' "$0" | sed 's/^# \{0,1\}//; $d'; exit 0 ;;
    *) echo "error: unexpected argument $1" >&2; exit 2 ;;
  esac
done
[ -n "$variant" ] || { echo "error: pick --baseline, --generate or --optimize" >&2; exit 2; }
case "$family" in ir|frontend) ;; *) echo "error: --family takes ir or frontend" >&2; exit 2 ;; esac

if [ "$variant" = releaseOptimize ] && [ ! -s "config/merged-$family.profdata" ]; then
  echo "error: config/merged-$family.profdata is missing." >&2
  echo "       ./scripts/build.sh --generate --family $family" >&2
  echo "       ./scripts/collect-profiles.sh <serial> 5 --family $family" >&2
  echo "       ./scripts/merge-profiles.sh --family $family" >&2
  exit 1
fi

mkdir -p build
task="assemble$(printf '%s' "${variant:0:1}" | tr '[:lower:]' '[:upper:]')${variant:1}"
log=$(mktemp)
trap 'rm -f "$log"' EXIT
if ! ./gradlew "app:$task" -PndkVersion="$NDK_VERSION" -Ppgo.family="$family" \
        > "$log" 2>&1; then
  tail -40 "$log" >&2; exit 1
fi

# The flags CMakeLists.txt picks for this variant and family. CMake only prints
# its own choice when it reconfigures, which Gradle skips when nothing changed,
# so the choice is stated here instead and checked against the library below.
case "$variant:$family" in
  release:*)                echo "  pgo: none" ;;
  releaseGenerate:ir)       echo "  pgo: -fprofile-generate" ;;
  releaseGenerate:frontend) echo "  pgo: -fprofile-instr-generate" ;;
  releaseOptimize:ir)       echo "  pgo: -fprofile-use=config/merged-ir.profdata" ;;
  releaseOptimize:frontend) echo "  pgo: -fprofile-instr-use=config/merged-frontend.profdata" ;;
esac
grep -i 'warning:.*profile' "$log" | sed 's/^/  /' || true

# Keep the library for this variant, because the next build overwrites it.
lib=$(find "app/build/intermediates/merged_native_libs/$variant" -name 'libpgoworkload.so' | head -1)
case "$variant" in
  release)         keep=build/baseline.so ;;
  releaseGenerate) keep=build/instrumented-$family.so ;;
  releaseOptimize) keep=build/optimized-$family.so ;;
esac
cp "$lib" "$keep"
"$NDKBIN/llvm-objdump" -d "$keep" > "${keep%.so}.asm"

# Only the instrumented build may carry profile counters.
counters=$("$NDKBIN/llvm-objdump" -h "$keep" | grep -c '__llvm_prf_cnts' || true)
if [ "$variant" = releaseGenerate ] && [ "$counters" -eq 0 ]; then
  echo "error: the instrumented library has no profile counters" >&2; exit 1
elif [ "$variant" != releaseGenerate ] && [ "$counters" -ne 0 ]; then
  echo "error: $keep carries profile counters, so it is an instrumented build" >&2; exit 1
fi

apk=$(find "app/build/outputs/apk/$variant" -name '*.apk' | head -1)
echo "built $variant (family $family) -> $apk"
echo "  library kept at $keep, disassembly at ${keep%.so}.asm"
