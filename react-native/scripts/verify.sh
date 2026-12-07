#!/usr/bin/env bash
#
# Check the two optimised builds against the baseline one. Reads artifacts
# only, and never builds, runs or generates anything.
#
#   ./scripts/verify.sh <ios|android>
#
# Expects the baseline build and whichever of the other two exist:
#
#   ./scripts/build.sh <platform> --baseline
#   ./scripts/build.sh <platform> --order-file-consume    checked for layout
#   ./scripts/build.sh <platform> --pgo-optimize          checked for branch placement
#
# The checks themselves are the ones the native examples run, on the same code,
# from order-files/shared and pgo/shared. What differs here is only where the
# code lives: on iOS inside the app's own binary, next to everything else that
# was linked into it, and on Android in the module's own library.
#
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/lib.sh
[ $# -eq 0 ] || { echo "error: unexpected argument $1" >&2; exit 2; }

order="config/$platform/order.txt"
merged="config/$platform/merged.profdata"
recordings="config/$platform/profiles-order-file"
fail=0
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT

case "$platform" in
  ios)
    profdata=(xcrun llvm-profdata)
    product() { ios_exe "$1"; }
    listing() { echo "build/ios/$1/StartupRN.asm"; }
    ;;
  android)
    android_tools
    profdata=("$NDKBIN/llvm-profdata")
    product() { android_lib "$1"; }
    listing() { echo "build/android/$1/libstartupwork.asm"; }
    syms() { "$NDKBIN/llvm-nm" -n "$1" 2>/dev/null \
             | sed -n 's/^\([0-9a-f]*\) \([tT]\) \(.*\)$/\1 \2 \3/p'; }
    ;;
esac

baseline=$(product baseline)
[ -f "$baseline" ] || {
  echo "error: no baseline build" >&2
  echo "       run: ./scripts/build.sh $platform --baseline" >&2
  exit 1
}

echo "== order file"
ordered=$(product orderfile_consume)
if [ ! -f "$ordered" ] || [ ! -s "$order" ]; then
  echo "SKIP: no build to check, ./scripts/build.sh $platform --order-file-consume"
else
  # 1. The linker's own account of what it placed, kept by build.sh.
  warnings="build/$platform/orderfile_consume/order-file-warnings.txt"
  if [ ! -f "$warnings" ]; then
    echo "SKIP: no linker report, rebuild with ./scripts/build.sh $platform --order-file-consume"
  elif [ ! -s "$warnings" ]; then
    echo "PASS: the linker placed every order file entry it was given"
  elif [ "$platform" = ios ]; then
    echo "FAIL: the linker could not place some entries:"
    sed 's/^/  /' "$warnings"; fail=1
  else
    # On Android two entries are expected here every time: functions the
    # profile recorded in the instrumented library that the shipping one does
    # not contain under that name. A count that climbs is what to watch for.
    echo "NOTE: lld named $(wc -l < "$warnings" | tr -d ' ') entries it could not place:"
    sed 's/^/  /' "$warnings"
  fi

  # 2. The startup functions sit at the front, on consecutive pages.
  # 3. Everything else kept the order it had in the baseline.
  if [ "$platform" = ios ]; then
    python3 ../order-files/shared/macho_layout.py placement \
      --ordered "$ordered" --order-file "$order" || fail=1
    python3 ../order-files/shared/macho_layout.py rest \
      --baseline "$baseline" --ordered "$ordered" --order-file "$order" || fail=1
    echo
    echo "startup functions BEFORE: $(python3 ../order-files/shared/macho_layout.py \
      spread --binary "$baseline" --order-file "$order")"
    echo "startup functions AFTER:  $(python3 ../order-files/shared/macho_layout.py \
      spread --binary "$ordered" --order-file "$order")"
  else
    syms "$baseline" > "$work/before.txt"
    syms "$ordered" > "$work/after.txt"
    python3 ../order-files/shared/elf_layout.py --rest --page-size 16384 \
      --startup "$order" --before "$work/before.txt" --after "$work/after.txt" || fail=1
  fi

  # 4. Did recording several launches buy anything?
  echo
  if compgen -G "$recordings/*.profraw" > /dev/null; then
    "${profdata[@]}" merge --temporal-profile-trace-reservoir-size=300 \
      -o "$work/orders.profdata" "$recordings"/*.profraw
    runs=$(ls "$recordings"/*.profraw | wc -l | tr -d ' ')
    distinct=$(distinct_orders "${profdata[@]}" -- "$work/orders.profdata")
    if [ "$runs" -eq 1 ]; then
      echo "NOTE: built from a single launch, so the layout follows one startup order"
    elif [ "$distinct" -gt 1 ]; then
      echo "PASS: the $runs recorded launches hold $distinct different startup orders, so"
      echo "      the layout is a consensus rather than a copy of one lucky launch"
    else
      echo "FAIL: all $runs recorded launches hold an identical startup order"; fail=1
    fi
  else
    echo "SKIP: no recordings in $recordings, so there is no telling how many"
    echo "      launches the order file was built from"
  fi
fi

echo
echo "== PGO"
optimized=$(product pgo_optimize)
if [ ! -f "$optimized" ] || [ ! -s "$merged" ]; then
  echo "SKIP: no build to check, ./scripts/build.sh $platform --pgo-optimize"
else
  echo "profile instrumentation level:" \
    "$("${profdata[@]}" show "$merged" | sed -n 's/^Instrumentation level: *//p')"

  # Did the compiler move the rare branch out of the common path? On iOS the
  # question is asked twice, because both compilers have to have picked the
  # profile up.
  for half in C Swift; do
    [ "$half" = Swift ] && [ "$platform" = android ] && continue
    [ "$half" = C ] && prefix="" || prefix="swift_"
    [ "$platform" = android ] || { echo; echo "---- $half"; }
    python3 ../pgo/shared/branch_layout.py --prefix "${prefix}classify_" \
      --before "$(listing baseline)" --after "$(listing pgo_optimize)" || fail=1
  done
  echo

  # Inlining and layout both move code around, so the sizes are worth a look.
  if [ "$platform" = ios ]; then
    size_of() { printf '%d' "0x$(xcrun llvm-objdump -h "$1" | awk '$2=="__text"{print $3}')"; }
    section=__text
  else
    size_of() { printf '%d' "0x$("$NDKBIN/llvm-objdump" -h "$1" | awk '$2==".text"{print $3}')"; }
    section=.text
  fi
  before_text=$(size_of "$baseline"); after_text=$(size_of "$optimized")
  printf "%s: %d bytes baseline, %d bytes profiled, %+d\n" \
    "$section" "$before_text" "$after_text" "$((after_text - before_text))"
fi

exit $fail
