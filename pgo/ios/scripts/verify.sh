#!/usr/bin/env bash
#
# Compare the optimised app against the baseline one. Reads artifacts only,
# and never builds, runs or generates anything.
#
#   ./scripts/verify.sh [--family ir|frontend]
#
# Expects, from the normal flow:
#   ./scripts/build.sh --baseline
#   ./scripts/build.sh --generate --family <f>
#   ./scripts/collect-profiles.sh <udid> 5 --family <f>
#   ./scripts/merge-profiles.sh --family <f>
#   ./scripts/build.sh --optimize --family <f>
#
# The layout check runs twice, once for the C half of the workload and once for
# the Swift half, because both compilers have to have picked the profile up.
#
set -euo pipefail
cd "$(dirname "$0")/.."

family=ir
[ "${1:-}" = "--family" ] && { family="${2:?missing value}"; shift 2; }
[ $# -eq 0 ] || { echo "error: unexpected argument $1" >&2; exit 2; }

baseline=build/baseline.asm
optimized=build/optimized-$family.asm
profile=config/merged-$family.profdata

missing() { echo "error: $1" >&2; echo "       run: $2" >&2; exit 1; }
[ -s "$baseline" ]  || missing "no baseline disassembly"  "./scripts/build.sh --baseline"
[ -s "$optimized" ] || missing "no optimised disassembly" "./scripts/build.sh --optimize --family $family"
[ -s "$profile" ]   || missing "no merged profile"        "./scripts/merge-profiles.sh --family $family"

fail=0
level=$(xcrun llvm-profdata show "$profile" | sed -n 's/^Instrumentation level: *//p')
echo "family: $family, profile instrumentation level: $level"
case "$family:$level" in
  ir:IR*|frontend:Front-end*) echo "PASS: the profile was produced by the family this build asked for" ;;
  *) echo "FAIL: the profile is $level, which is the other family"; fail=1 ;;
esac

for half in C Swift; do
  [ "$half" = C ] && prefix="" || prefix="swift_"
  echo
  echo "---- $half"
  python3 ../shared/branch_layout.py --prefix "${prefix}classify_" \
    --before "$baseline" --after "$optimized" || fail=1
done
echo

# Inlining and layout both move code around, so the sizes are worth a look.
# In a Mach-O executable the machine code lives in the __TEXT,__text section.
size_of() { printf '%d' "0x$(xcrun llvm-objdump -h "$1" | awk '$2=="__text"{print $3}')"; }
before_text=$(size_of build/baseline/PgoIOS.app/PgoIOS)
after_text=$(size_of "build/optimized-$family/PgoIOS.app/PgoIOS")
printf "__text: %d bytes baseline, %d bytes profiled, %+d\n" \
  "$before_text" "$after_text" "$((after_text - before_text))"

exit $fail
