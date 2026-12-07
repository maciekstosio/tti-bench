#!/usr/bin/env bash
#
# Turn the merged profile into a symbol ordering file for lld.
#
#   ./scripts/generate-order-file.sh [merged profile] > config/order.txt
#
# Defaults to config/merged.profdata, which ./scripts/merge-profiles.sh writes.
# Only the order file route needs this step. Where lld supports
# --bp-startup-sort it does the same clustering internally and the order file
# never has to exist.
#
# ELF needs no name translation: the symbols llvm-profdata prints are already
# the ones in the library, and lld skips comment lines, so the output could be
# used verbatim. It is passed through anyway to drop the comments and any
# repeats, which keeps the committed file easy to read and to diff.
#
set -euo pipefail
cd "$(dirname "$0")/.."
. ../../shared/android/ndk-env.sh

case "${1:-}" in
  -h|--help) sed -n '2,/^set -euo/p' "$0" | sed 's/^# \{0,1\}//; $d'; exit 0 ;;
esac

merged="${1:-config/merged.profdata}"
[ -s "$merged" ] || {
  echo "error: $merged is missing or empty" >&2
  echo "       ./scripts/merge-profiles.sh" >&2
  exit 1
}

"$NDKBIN/llvm-profdata" order "$merged" \
  | tee >(grep '^# Ordered' >&2) \
  | awk '!NF || /^#/ { next } seen[$0]++ { next } { print }'
