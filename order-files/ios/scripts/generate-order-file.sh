#!/usr/bin/env bash
#
# Turn temporal profiles into an ld64 order file.
#
#   ./scripts/generate-order-file.sh --binary <app-binary> <profile>... \
#       > config/order.txt
#
# Options
#   -b, --binary PATH         The binary the order file will be linked into,
#                             normally the baseline build. Required, because the
#                             profile records names from the instrumented build
#                             and some of them do not survive into this one.
#   -r, --reservoir-size N    How many temporal traces the merged profile keeps
#                             (default 300). Above that llvm-profdata keeps a
#                             uniformly random sample rather than dropping the
#                             tail. llvm-profdata's own default is 100.
#   -l, --max-trace-length N  Longest single trace (default 10000, the tool's
#                             own default). This one truncates for real.
#
# Statistics go to stderr, the order file to stdout. Verify the result at link
# time with -Wl,-order_file_statistics, which makes ld64 name every entry it
# could not place. It is silent otherwise.
#
set -euo pipefail

reservoir=300
max_trace_length=10000
binary=""

usage() { sed -n '2,/^set -euo/p' "$0" | sed 's/^# \{0,1\}//; $d'; }

while [ $# -gt 0 ]; do
  case "$1" in
    -b|--binary)           binary="${2:?missing value for $1}"; shift 2 ;;
    -r|--reservoir-size)   reservoir="${2:?missing value for $1}"; shift 2 ;;
    -l|--max-trace-length) max_trace_length="${2:?missing value for $1}"; shift 2 ;;
    -h|--help)             usage; exit 0 ;;
    --)                    shift; break ;;
    -*)                    echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
    *)                     break ;;
  esac
done

[ -n "$binary" ] || { echo "error: --binary is required" >&2; usage >&2; exit 2; }
[ -f "$binary" ] || { echo "error: no binary at $binary" >&2; exit 2; }
[ $# -gt 0 ]     || { echo "error: no profile given" >&2; usage >&2; exit 2; }

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

# llvm-profdata order takes exactly one profile, so the runs are merged first.
xcrun llvm-profdata merge \
  --temporal-profile-trace-reservoir-size="$reservoir" \
  --temporal-profile-max-trace-length="$max_trace_length" \
  -o "$tmp/merged.profdata" "$@"

xcrun llvm-profdata show --temporal-profile-traces "$tmp/merged.profdata" \
  | sed -n 's/^\(Temporal Profile Traces .*\)$/\1/p' >&2
xcrun llvm-profdata order "$tmp/merged.profdata" > "$tmp/order_raw.txt"
grep '^# Ordered' "$tmp/order_raw.txt" >&2 || true

# The mapping itself lives in demangle.py, because the profile and the binary
# do not always spell the same function the same way. See that file for why.
python3 "$(dirname "$0")/demangle.py" "$binary" "$tmp/order_raw.txt"
