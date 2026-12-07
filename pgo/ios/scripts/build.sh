#!/usr/bin/env bash
#
# Build one of the three configurations.
#
#   ./scripts/build.sh --baseline              plain Release, no profile
#   ./scripts/build.sh --generate [--family F] instrumented, writes a profile
#   ./scripts/build.sh --optimize [--family F] recompiled against the profile
#
#   --family ir         Clang -fprofile-generate,
#                       Swift -Xfrontend -ir-profile-generate (default)
#   --family frontend   Clang -fprofile-instr-generate, Swift -profile-generate
#
# The family is a single build setting, PGO_FAMILY, from which the project
# derives the flags for both compilers, so Swift and C can never end up
# instrumented differently. It also has to match between the instrumented
# build and the optimised one.
#
# Options
#   --device      build for a real device instead of the simulator
#
# Products go to build/<variant>/PgoIOS.app, with the executable's disassembly
# next to it for verify.sh.
#
set -euo pipefail
cd "$(dirname "$0")/.."

config="" ; variant="" ; family=ir ; sdk=iphonesimulator ; sign=()
while [ $# -gt 0 ]; do
  case "$1" in
    --baseline) config=Release;         variant=baseline; shift ;;
    --generate) config=ReleaseGenerate; variant=instrumented; shift ;;
    --optimize) config=ReleaseOptimize; variant=optimized; shift ;;
    --family)   family="${2:?missing value for --family}"; shift 2 ;;
    --device)   sdk=iphoneos
                # The projects never sign (simulator builds need no signature), but a
                # device refuses an unsigned app, so device builds sign with your team.
                sign=(CODE_SIGNING_ALLOWED=YES CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development"
                      "DEVELOPMENT_TEAM=${DEVELOPMENT_TEAM:?set DEVELOPMENT_TEAM to your Apple team ID to build for a device}"
                      -allowProvisioningUpdates)
                shift ;;
    -h|--help)  sed -n '2,/^set -euo/p' "$0" | sed 's/^# \{0,1\}//; $d'; exit 0 ;;
    *) echo "error: unexpected argument $1" >&2; exit 2 ;;
  esac
done
[ -n "$config" ] || { echo "error: pick --baseline, --generate or --optimize" >&2; exit 2; }
case "$family" in ir|frontend) ;; *) echo "error: --family takes ir or frontend" >&2; exit 2 ;; esac
[ "$variant" = baseline ] || variant="$variant-$family"

if [ "$config" = ReleaseOptimize ] && [ ! -s "config/merged-$family.profdata" ]; then
  echo "error: config/merged-$family.profdata is missing." >&2
  echo "       ./scripts/build.sh --generate --family $family" >&2
  echo "       ./scripts/collect-profiles.sh <udid> 5 --family $family" >&2
  echo "       ./scripts/merge-profiles.sh --family $family" >&2
  exit 1
fi

out="$PWD/build/$variant"
# Always from scratch. Xcode does not treat the profile as an input, so after
# merging again with different weights an incremental build would keep the old
# optimisation decisions. Each variant gets its own intermediates directory, so
# starting over never touches the products of the others.
obj="$PWD/build/obj/$variant"
rm -rf "$obj" "$out"
log=$(mktemp); trap 'rm -f "$log"' EXIT
if ! xcodebuild -project PgoIOS.xcodeproj -target PgoIOS -configuration "$config" \
       -sdk "$sdk" ARCHS=arm64 PGO_FAMILY="$family"  ${sign[@]+"${sign[@]}"} \
       OBJROOT="$obj" SYMROOT="$obj" CONFIGURATION_BUILD_DIR="$out" build > "$log" 2>&1; then
  grep -E 'error:' "$log" | sort -u >&2 || true
  tail -20 "$log" >&2; exit 1
fi
# A stale or mismatched profile shows up only as a compiler warning, easy to
# miss in a full build log, so surface it here.
grep -E 'warning:.*(profile|hash mismatch)' "$log" | sort -u | sed 's/^/  /' || true

case "$config:$family" in
  Release:*)                echo "  pgo: none" ;;
  ReleaseGenerate:ir)       echo "  pgo: clang -fprofile-generate, swift -Xfrontend -ir-profile-generate" ;;
  ReleaseGenerate:frontend) echo "  pgo: clang -fprofile-instr-generate, swift -profile-generate" ;;
  ReleaseOptimize:ir)       echo "  pgo: clang -fprofile-use, swift -Xfrontend -ir-profile-use, config/merged-ir.profdata" ;;
  ReleaseOptimize:frontend) echo "  pgo: clang -fprofile-instr-use, swift -profile-use, config/merged-frontend.profdata" ;;
esac

app="build/$variant/PgoIOS.app"
exe="$app/PgoIOS"

# Only the instrumented build may carry profile counters.
counters=$(xcrun llvm-objdump -h "$exe" | grep -c '__llvm_prf_cnts' || true)
if [ "$config" = ReleaseGenerate ] && [ "$counters" -eq 0 ]; then
  echo "error: the instrumented build has no profile counters" >&2; exit 1
elif [ "$config" != ReleaseGenerate ] && [ "$counters" -ne 0 ]; then
  echo "error: $exe carries profile counters, so it is an instrumented build" >&2; exit 1
fi

xcrun llvm-objdump -d --no-show-raw-insn "$exe" > "build/$variant.asm"
echo "built $config (family $family) -> $app"
echo "  disassembly at build/$variant.asm"
