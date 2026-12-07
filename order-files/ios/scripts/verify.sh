#!/usr/bin/env bash
#
# Check an order file against the binaries that were built with and without it.
# This script only reads, it never builds, runs or generates anything.
#
#   ./scripts/verify.sh
#
# Takes no arguments. It checks the artifacts the normal flow leaves behind:
#
#   ./scripts/build.sh --baseline              writes build/Release
#   ./scripts/collect-profiles.sh <udid> 6     writes config/profiles
#   ./scripts/generate-order-file.sh \
#       --binary build/Release/OrderFilesIOS.app/OrderFilesIOS \
#       config/profiles/*.profraw > config/order.txt
#   ./scripts/build.sh --consume               writes build/Consume
#
set -euo pipefail
cd "$(dirname "$0")/.."

[ $# -eq 0 ] || { echo "error: verify.sh takes no arguments" >&2; exit 2; }

PROFILES="config/profiles/*.profraw"

baseline=build/Release/OrderFilesIOS.app/OrderFilesIOS
ordered=build/Consume/OrderFilesIOS.app/OrderFilesIOS
warnings=build/Consume/order-file-warnings.txt

missing() { echo "error: $1" >&2; echo "       run: $2" >&2; exit 1; }
[ -f "$baseline" ]        || missing "no baseline build at $baseline" "./scripts/build.sh --baseline"
[ -f "$ordered" ]         || missing "no ordered build at $ordered"   "./scripts/build.sh --consume"
[ -s config/order.txt ]   || missing "config/order.txt is missing or empty" \
                                     "./scripts/generate-order-file.sh --binary build/Release/OrderFilesIOS.app/OrderFilesIOS config/profiles/*.profraw > config/order.txt"

n=$(wc -l < config/order.txt | tr -d ' ')
fail=0

# 1. The linker's own verdict, recorded by build.sh from -order_file_statistics.
if [ ! -f "$warnings" ]; then
  echo "SKIP: no linker report at $warnings, rebuild with ./scripts/build.sh --consume"
elif [ ! -s "$warnings" ]; then
  echo "PASS: ld64 placed all $n order file entries (-order_file_statistics silent)"
else
  echo "FAIL: the linker could not place some entries:"
  sed 's/^/  /' "$warnings"; fail=1
fi

# 2. Every function the profile named sits at the front of __text. Checked by
#    address rather than by comparing names in sequence, because ld64 folds
#    identical bodies and then several names share one address, which makes a
#    name-by-name comparison meaningless.
python3 ../shared/macho_layout.py placement \
  --ordered "$ordered" --order-file config/order.txt || fail=1

# 3. Nothing outside the order file moved. The functions that run after the
#    profile is written are that set, so this also shows they stay put.
#    Symbols sharing an address with an ordered one are excluded: ld64 folds
#    identical bodies, so those names are aliases of placed code and travel
#    with it by definition.
python3 ../shared/macho_layout.py rest \
  --baseline "$baseline" --ordered "$ordered" --order-file config/order.txt || fail=1

# 4. Was the order file built from more than one observed startup order?
# shellcheck disable=SC2086
if compgen -G "$PROFILES" > /dev/null; then
  merged=$(mktemp)
  xcrun llvm-profdata merge --temporal-profile-trace-reservoir-size=300 -o "$merged" $PROFILES
  runs=$(ls $PROFILES | wc -l | tr -d ' ')
  distinct=$(xcrun llvm-profdata show --temporal-profile-traces "$merged" \
    | awk '/Trace [0-9]+ \(/{if(t)print t; t=""; next} /^    /{t=t" "$0} END{if(t)print t}' \
    | sort -u | wc -l | tr -d ' ')
  rm -f "$merged"
  if [ "$runs" -eq 1 ]; then
    echo "NOTE: built from a single run, so the layout follows one startup order"
  elif [ "$distinct" -gt 1 ]; then
    echo "PASS: the $runs profiles hold $distinct different startup orders, so the"
    echo "      layout is a consensus rather than a copy of one lucky launch"
  else
    echo "FAIL: all $runs profiles recorded an identical startup order, so the extra"
    echo "      runs added nothing"; fail=1
  fi
else
  echo "SKIP: no profiles in config/profiles, cannot tell how many runs went in"
  echo "      collect some with ./scripts/collect-profiles.sh <udid> 6"
fi

# How many 16 KB pages do the profiled startup functions span, before and after?
spread() { python3 ../shared/macho_layout.py spread --binary "$1" --order-file config/order.txt; }
echo
echo "startup functions BEFORE: $(spread "$baseline")"
echo "startup functions AFTER:  $(spread "$ordered")"

exit $fail
