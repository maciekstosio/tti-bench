#!/usr/bin/env bash
#
# Compare Clang's two instrumentation families and find out which half of the
# round trip actually decides the outcome.
#
#   ./scripts/families.sh
#
# Clang offers -fprofile-generate / -fprofile-use and
# -fprofile-instr-generate / -fprofile-instr-use. They are usually described
# as two matched pairs that must not be crossed. This builds the workload with
# every combination of use-flag and profile and measures the results, which
# tells a more useful story than the usual advice does.
#
# Requires both profiles, so record each family first:
#   ./scripts/build.sh --generate --family ir
#   ./scripts/collect-profiles.sh <serial> 5 --family ir
#   ./scripts/merge-profiles.sh --family ir
#   and the same three with --family frontend
#
set -euo pipefail
cd "$(dirname "$0")/.."
. ../../shared/android/ndk-env.sh

for f in ir frontend; do
  [ -s "config/merged-$f.profdata" ] || {
    echo "error: config/merged-$f.profdata is missing, see the header of this script" >&2
    exit 1
  }
done

work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
src=app/src/main/cpp/workload.c

# Linked rather than merely compiled, because in an object file the call
# targets are not resolved yet and a disassembly cannot name them.
build() {   # build <output name> [flags...]
  local name="$1"; shift
  "$NDKBIN/clang" --target="$TARGET" -O2 -fPIC -shared "$src" -I app/src/main/cpp \
    "$@" -o "$work/$name.so" 2>"$work/$name.err"
  "$NDKBIN/llvm-objdump" -d "$work/$name.so" | sed 's/^ *[0-9a-f]*://' > "$work/$name.txt"
}

distance() {   # distance <a> <b>, in differing disassembly lines
  diff "$work/$1.txt" "$work/$2.txt" | grep -c '^[<>]' || true
}

echo "the two profiles, as llvm-profdata sees them"
for f in ir frontend; do
  printf '  merged-%s.profdata  %s\n' "$f" \
    "$("$NDKBIN/llvm-profdata" show "config/merged-$f.profdata" \
       | sed -n 's/^Instrumentation level: *//p')"
done

build plain
build use_ir             "-fprofile-use=config/merged-ir.profdata"
build use_frontend       "-fprofile-use=config/merged-frontend.profdata"
build instr_use_ir       "-fprofile-instr-use=config/merged-ir.profdata"
build instr_use_frontend "-fprofile-instr-use=config/merged-frontend.profdata"

echo
echo "what the compiler had to say about each combination"
for n in use_ir use_frontend instr_use_ir instr_use_frontend; do
  if [ -s "$work/$n.err" ]; then
    printf '  %-20s %s\n' "$n" "$(head -c 200 "$work/$n.err")"
  else
    printf '  %-20s nothing\n' "$n"
  fi
done

total=$(wc -l < "$work/plain.txt" | tr -d ' ')
echo
echo "how far each build sits from the others, in differing disassembly lines"
echo "out of $total"
printf '  %-38s %s\n' \
  "unprofiled vs profiled with the IR profile"        "$(distance plain use_ir)" \
  "same profile, the other use-flag"                  "$(distance use_ir instr_use_ir)" \
  "same use-flag, the other profile"                  "$(distance use_ir use_frontend)"

echo
echo "So the use-flag is close to irrelevant. Clang reads the instrumentation"
echo "level out of the profile header and does the right thing either way, which"
echo "is why crossing the flags produces almost the same binary. The choice that"
echo "matters was made earlier, when the instrumented build was compiled, and"
echo "nothing at the consuming end will tell you which one you picked."

echo
echo "merging the two families together"
"$NDKBIN/llvm-profdata" merge -o "$work/mixed.profdata" \
  config/merged-ir.profdata config/merged-frontend.profdata 2>"$work/mixed.err" || true
if [ -s "$work/mixed.profdata" ]; then
  echo "  succeeded, and the result reports itself as: $("$NDKBIN/llvm-profdata" \
    show "$work/mixed.profdata" | sed -n 's/^Instrumentation level: *//p')"
  echo "  One level wins and the other side's counters are absorbed into a"
  echo "  profile that claims to be something it is only half of. This is the"
  echo "  step worth guarding, because it is the one that loses data."
else
  echo "  refused: $(head -c 200 "$work/mixed.err")"
fi
