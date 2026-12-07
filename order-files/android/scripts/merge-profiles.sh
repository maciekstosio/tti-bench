#!/usr/bin/env bash
#
# Merge the recorded runs into one profile.
#
#   ./scripts/merge-profiles.sh [options] [profile]...
#
#   -r, --reservoir-size N    how many temporal traces the merged profile keeps
#                             (default 300). Above that llvm-profdata keeps a
#                             uniformly random sample rather than dropping the
#                             tail. llvm-profdata's own default is 100.
#
# With no profiles named, every .profraw in config/profiles is used. The result
# is written to config/merged.profdata, which is what both routes start from.
# The linker route hands this file to lld directly, and the order file route
# feeds it to ./scripts/generate-order-file.sh.
#
# Merging matters because part of the startup path runs on a worker thread, so
# each launch interleaves differently. Merging keeps the traces separate and
# weights them, which gives a layout that reflects what the app usually does
# rather than what it did on one lucky run.
#
set -euo pipefail
cd "$(dirname "$0")/.."
. ../../shared/android/ndk-env.sh

reservoir=300
while [ $# -gt 0 ]; do
  case "$1" in
    -r|--reservoir-size) reservoir="${2:?missing value for $1}"; shift 2 ;;
    -h|--help) sed -n '2,/^set -euo/p' "$0" | sed 's/^# \{0,1\}//; $d'; exit 0 ;;
    *) break ;;
  esac
done

if [ $# -eq 0 ]; then
  set -- config/profiles/*.profraw
  [ -e "$1" ] || {
    echo "error: no profiles in config/profiles" >&2
    echo "       ./scripts/collect-profiles.sh <serial> 6" >&2
    exit 1
  }
fi

out=config/merged.profdata
"$NDKBIN/llvm-profdata" merge \
  --temporal-profile-trace-reservoir-size="$reservoir" -o "$out" "$@"

traces=$("$NDKBIN/llvm-profdata" show --temporal-profile-traces "$out" \
         | sed -n 's/^Temporal Profile Traces (samples=\([0-9]*\).*/\1/p')
echo "merged $# profile(s) into $out, holding ${traces:-?} trace(s)"
