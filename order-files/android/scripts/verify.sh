#!/usr/bin/env bash
#
# Check a laid out library against the baseline one. Reads artifacts only, and
# never builds, runs or generates anything.
#
#   ./scripts/verify.sh
#
# Expects, from the normal flow:
#   ./scripts/build.sh --baseline
#   ./scripts/build.sh --generate
#   ./scripts/collect-profiles.sh <serial> 6
#   ./scripts/merge-profiles.sh
#   ./scripts/generate-order-file.sh > config/order.txt  (order file route)
#   ./scripts/build.sh --consume
#
set -euo pipefail
cd "$(dirname "$0")/.."
. ../../shared/android/ndk-env.sh

# Both the linker alignment and the page arithmetic below depend on this.
PAGE_SIZE="$(gradle_property orderfiles.pageSize 16384)"
[ $# -eq 0 ] || { echo "error: verify.sh takes no arguments" >&2; exit 2; }

work=$(mktemp -d); trap 'rm -rf "$work"' EXIT

lib_for() {   # lib_for <variant>
  find "app/build/intermediates/merged_native_libs/$1" -name liborderfiles.so 2>/dev/null | head -1
}
baseline=$(lib_for release)
ordered=$(lib_for releaseConsumeOrderFile)

missing() { echo "error: $1" >&2; echo "       run: $2" >&2; exit 1; }
[ -n "$baseline" ] || missing "no baseline library" "./scripts/build.sh --baseline"
[ -n "$ordered" ]  || missing "no laid out library" "./scripts/build.sh --consume"
[ -s config/merged.profdata ] || missing "config/merged.profdata is missing" \
    "./scripts/merge-profiles.sh"

# Both libraries have to come from the toolchain this run is using. Otherwise
# the checks below compare two different programs, and read them with the wrong
# tools. lld signs everything it links, in the .comment section.
this_lld=$("$NDKBIN/ld.lld" --version | sed 's/ (compatible with GNU linkers)$//')
for lib in "$baseline" "$ordered"; do
  its_lld=$("$NDKBIN/llvm-readelf" -p .comment "$lib" 2>/dev/null | sed -n 's/.*Linker: //p' || true)
  [ "$its_lld" = "$this_lld" ] && continue
  echo "error: $lib" >&2
  echo "       was linked by a different NDK than the one this run uses." >&2
  echo "         the library:  ${its_lld:-unknown linker}" >&2
  echo "         NDK $NDK_VERSION:  $this_lld" >&2
  echo "       Rebuild it with this NDK, or set EXAMPLES_NDK_VERSION to the one that" >&2
  echo "       built it, on this command and on every build.sh before it." >&2
  exit 1
done

route=$(cat build/route.txt 2>/dev/null || echo unknown)
echo "route: $route, NDK $NDK_VERSION, $((PAGE_SIZE / 1024)) KB pages"
echo

# The startup set is the same whichever route was taken. Only the way it
# reaches the linker differs, so both are judged against this one list.
"$NDKBIN/llvm-profdata" order config/merged.profdata 2>/dev/null \
  | awk '!NF || /^#/ { next } seen[$0]++ { next } { print }' > "$work/startup.txt"

syms() { "$NDKBIN/llvm-nm" -n "$1" 2>/dev/null \
         | sed -n 's/^\([0-9a-f]*\) \([tT]\) \(.*\)$/\1 \2 \3/p'; }
syms "$baseline" > "$work/before.txt"
syms "$ordered"  > "$work/after.txt"

n=$(wc -l < "$work/startup.txt" | tr -d ' ')
fail=0

# 1. The linker's own report on what it was asked to do.
case "$route" in
  orderfile)
    warnings=build/order-file-warnings.txt
    if [ ! -f "$warnings" ]; then
      echo "SKIP: no linker report, rebuild with ./scripts/build.sh --consume"
    elif [ ! -s "$warnings" ]; then
      echo "PASS: lld placed every order file entry it was given"
    else
      echo "NOTE: lld named $(wc -l < "$warnings" | tr -d ' ') entries it could not place:"
      sed 's/^/  /' "$warnings"
    fi
    ;;
  linker)
    if [ -s build/bp-report.txt ]; then
      echo "PASS: lld reported on its own ordering pass:"
      sed 's/^/  /' build/bp-report.txt
    else
      echo "NOTE: lld produced no ordering report, so its work is judged by the"
      echo "      addresses below rather than by its own account of it"
    fi
    ;;
  *)
    echo "SKIP: no route recorded, rebuild with ./scripts/build.sh --consume"
    ;;
esac

# 2. Where the startup functions ended up, measured in pages.
# 3. Everything else keeps the order it had. The functions that run after the
#    profile is written are in that set, so this also shows they never move.
echo
if ! python3 ../shared/elf_layout.py --rest \
       --page-size "$PAGE_SIZE" --startup "$work/startup.txt" \
       --before "$work/before.txt" --after "$work/after.txt"; then
  fail=1
fi

# 4. Did collecting several runs buy anything?
if compgen -G "config/profiles/*.profraw" > /dev/null; then
  runs=$(ls config/profiles/*.profraw | wc -l | tr -d ' ')
  distinct=$("$NDKBIN/llvm-profdata" show --temporal-profile-traces config/merged.profdata \
    | awk '/Trace [0-9]+ \(/{if(t)print t; t=""; next} /^    /{t=t" "$0} END{if(t)print t}' \
    | sort -u | wc -l | tr -d ' ')
  if [ "$runs" -eq 1 ]; then
    echo "NOTE: built from a single run, so the layout follows one startup order"
  elif [ "$distinct" -gt 1 ]; then
    echo "PASS: the $runs profiles hold $distinct different startup orders, so the"
    echo "      layout is a consensus rather than a copy of one lucky launch"
  else
    echo "FAIL: all $runs profiles recorded an identical startup order"; fail=1
  fi
else
  echo "SKIP: no profiles in config/profiles"
fi

echo
echo "($n functions in the startup set)"
exit $fail
