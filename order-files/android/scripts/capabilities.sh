#!/usr/bin/env bash
#
# Report what the pinned NDK can do, and which route the build will take.
#
#   ./scripts/capabilities.sh
#
# The flags this technique needs moved around between NDK releases, and the
# release number is a poor guide because NDK numbers and LLVM numbers do not
# advance together. Everything below is probed by compiling and linking a tiny
# program, which is the same thing CMakeLists.txt does at configure time.
#
set -euo pipefail
cd "$(dirname "$0")/.."
. ../../shared/android/ndk-env.sh

work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
printf 'int main(void){return 0;}\n' > "$work/probe.c"
"$NDKBIN/clang" --target="$TARGET" -c "$work/probe.c" -o "$work/probe.o"

# A flag clang does not know is reported as an unknown argument. A flag it knows
# but has retired is reported as deprecated. Anything else counts as working,
# including the diagnostics an unrelated mistake would produce, so each probe
# passes a complete and otherwise valid command line.
probe_compiler() {   # probe_compiler <flag>...
  local out
  out=$("$NDKBIN/clang" --target="$TARGET" -c "$work/probe.c" -o /dev/null "$@" 2>&1) || true
  if   printf '%s' "$out" | grep -q 'unknown argument\|unsupported option'; then echo absent
  elif printf '%s' "$out" | grep -q 'deprecated';                           then echo deprecated
  else echo present; fi
}

probe_linker() {     # probe_linker <flag>...
  local out
  out=$("$NDKBIN/ld.lld" -shared "$@" "$work/probe.o" -o /dev/null 2>&1) || true
  if printf '%s' "$out" | grep -qi 'unknown argument'; then echo absent; else echo present; fi
}

temporal_driver=$(probe_compiler -fprofile-generate -ftemporal-profile)
temporal_llvm=$(probe_compiler -fprofile-generate -mllvm -pgo-temporal-instrumentation)
legacy=$(probe_compiler -forder-file-instrumentation)
ordering_file=$(probe_linker --symbol-ordering-file=/dev/null)
# Probed on its own. lld answers "must be used with --irpgo-profile" when it
# knows the option, which separates it from "unknown argument" without handing
# the linker an empty profile to choke on.
startup_sort=$(probe_linker --bp-startup-sort=function)

clang_version=$("$NDKBIN/clang" --version | sed -n '1s/.*clang version \([^ ]*\).*/\1/p')

printf 'NDK %s, clang %s, target %s\n\n' "$NDK_VERSION" "$clang_version" "$TARGET"
printf '  %-38s %s\n' \
  "-ftemporal-profile"                     "$temporal_driver" \
  "-mllvm -pgo-temporal-instrumentation"   "$temporal_llvm" \
  "-forder-file-instrumentation"           "$legacy" \
  "--symbol-ordering-file"                 "$ordering_file" \
  "--irpgo-profile --bp-startup-sort"      "$startup_sort"
echo

if [ "$temporal_driver" = present ]; then
  echo "instrumentation: -ftemporal-profile, the supported compiler flag"
elif [ "$temporal_llvm" = present ]; then
  echo "instrumentation: -mllvm -pgo-temporal-instrumentation, because this NDK"
  echo "                 predates the driver flag. The option goes straight to the"
  echo "                 LLVM backend, where it carries no stability promise."
else
  echo "instrumentation: unavailable, this NDK cannot record temporal profiles"
fi

if [ "$startup_sort" = present ]; then
  echo "layout:          lld reads the merged profile and clusters the functions"
  echo "                 itself, so no order file is generated"
elif [ "$ordering_file" = present ]; then
  echo "layout:          an order file built by llvm-profdata order, handed to lld"
  echo "                 through --symbol-ordering-file"
else
  echo "layout:          unavailable, this lld accepts neither route"
fi
