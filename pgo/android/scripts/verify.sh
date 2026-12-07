#!/usr/bin/env bash
#
# Compare the optimised library against the baseline one. Reads artifacts only,
# and never builds, runs or generates anything.
#
#   ./scripts/verify.sh [--family ir|frontend]
#
# Expects, from the normal flow:
#   ./scripts/build.sh --baseline
#   ./scripts/build.sh --generate --family <f>
#   ./scripts/collect-profiles.sh <serial>
#   ./scripts/merge-profiles.sh --family <f>
#   ./scripts/build.sh --optimize --family <f>
#
set -euo pipefail
cd "$(dirname "$0")/.."
. ../../shared/android/ndk-env.sh

family=$(gradle_property pgo.family ir)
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
level=$("$NDKBIN/llvm-profdata" show "$profile" | sed -n 's/^Instrumentation level: *//p')
echo "family: $family, profile instrumentation level: $level"
case "$family:$level" in
  ir:IR*|frontend:Front-end*) echo "PASS: the profile was produced by the family this build asked for" ;;
  *) echo "FAIL: the profile is $level, which is the other family"; fail=1 ;;
esac
echo

# What PGO actually did, read out of the instruction stream.
if ! python3 ../shared/branch_layout.py --before "$baseline" --after "$optimized"; then
  fail=1
fi
echo

# Inlining and layout both move code around, so the sizes are worth a look.
size_of() { printf '%d' "0x$("$NDKBIN/llvm-objdump" -h "$1" | awk '$2==".text"{print $3}')"; }
before_text=$(size_of build/baseline.so)
after_text=$(size_of "build/optimized-$family.so")
printf ".text: %d bytes baseline, %d bytes profiled, %+d\n" \
  "$before_text" "$after_text" "$((after_text - before_text))"

exit $fail
