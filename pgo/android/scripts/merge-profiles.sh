#!/usr/bin/env bash
#
# Merge the recorded runs into the profile the optimised build will read.
#
#   ./scripts/merge-profiles.sh [--family ir|frontend] [profile]...
#
# With no profiles named, everything in config/raw-<family> is used, and the
# result goes to config/merged-<family>.profdata. Every input must come from
# the asked-for family. The merge itself lives in pgo/shared/merge.sh.
#
# For a real app this is also where weights belong. Recording several different
# scenarios and combining them with --weighted-input is how you stop a profile
# taken only from startup convincing the compiler that everything else is cold.
# The README shows how.
#
set -euo pipefail
cd "$(dirname "$0")/.."
. ../../shared/android/ndk-env.sh

PROFDATA=("$NDKBIN/llvm-profdata")
RECORD_HINT="./scripts/collect-profiles.sh <serial>"
family=$(gradle_property pgo.family ir)
. ../shared/merge.sh

while [ $# -gt 0 ]; do
  case "$1" in
    --family) family="${2:?missing value for --family}"; shift 2 ;;
    -h|--help) sed -n '2,/^set -euo/p' "$0" | sed 's/^# \{0,1\}//; $d'; exit 0 ;;
    *) break ;;
  esac
done

pgo_merge "$family" "$@"
