#!/usr/bin/env bash
#
# Run the instrumented app and copy the profiles it writes into config/profiles.
#
#   ./scripts/collect-profiles.sh <simulator-udid> [runs]
#   ./scripts/collect-profiles.sh --device <device-udid> [runs]
#
# Each launch writes one temporal profile. Several launches are worth taking
# because part of the startup path runs on a concurrent queue, so the order
# differs from run to run and the layout can be built from a consensus.
#
# Profiles land in config/profiles/run-NN.profraw, replacing whatever was there.
# Turn them into an order file with:
#
#   ./scripts/build.sh --baseline
#   ./scripts/generate-order-file.sh \
#       --binary build/Release/OrderFilesIOS.app/OrderFilesIOS \
#       config/profiles/*.profraw > config/order.txt
#
set -euo pipefail
cd "$(dirname "$0")/.."
. ../../shared/ios/collect.sh

BUNDLE=com.swmansion.OrderFilesIOS
device=0
if [ "${1:-}" = "--device" ]; then device=1; shift; fi
UDID="${1:?usage: $0 [--device] <udid> [runs]}"
RUNS="${2:-6}"

app=build/Gen/OrderFilesIOS.app
[ -d "$app" ] || { echo "error: $app not found. Build it first:" >&2
                   echo "         ./scripts/build.sh --generate" >&2; exit 1; }

dest=config/profiles
staging=$(mktemp -d); trap 'rm -rf "$staging"' EXIT

ios_install "$UDID" "$device" "$app"
ios_launch_runs "$UDID" "$device" "$BUNDLE" "$staging" run "$RUNS" 2
ios_copy_out "$staging" "$dest"
n=$PROFILE_COUNT
[ "$n" -gt 0 ] || { echo "error: no profiles were written. The app writes its" >&2
                    echo "       profile from order_file_dump_profile(); check the" >&2
                    echo "       on-screen banner and the device log." >&2; exit 1; }

# Part of the startup path runs on a concurrent queue, so the runs should not
# all record the same order. If they do, the extra launches taught the layout
# algorithm nothing, and the remedy is a bigger sample rather than a warning.
distinct_traces() {
  local merged; merged=$(mktemp)
  xcrun llvm-profdata merge --temporal-profile-trace-reservoir-size=300 \
    -o "$merged" "$dest"/*.profraw
  xcrun llvm-profdata show --temporal-profile-traces "$merged" \
    | awk '/Trace [0-9]+ \(/{if(t)print t; t=""; next} /^    /{t=t" "$0} END{if(t)print t}' \
    | sort -u | wc -l | tr -d ' '
  rm -f "$merged"
}

distinct=$(distinct_traces)
attempt=0
while [ "$RUNS" -gt 1 ] && [ "$distinct" -le 1 ] && [ "$attempt" -lt 2 ]; do
  attempt=$((attempt + 1))
  echo "all $n runs recorded the same startup order, taking $RUNS more"
  ios_launch_runs "$UDID" "$device" "$BUNDLE" "$staging" "extra$attempt" "$RUNS" 2
  ios_copy_out "$staging" "$dest"
  n=$PROFILE_COUNT
  distinct=$(distinct_traces)
done

echo
echo "$n profile(s) in $dest, $distinct distinct startup order(s)"
ls -1 "$dest" | sed 's/^/  /'
if [ "$RUNS" -gt 1 ] && [ "$distinct" -le 1 ]; then
  echo
  echo "warning: every run recorded the same order, so the layout will follow"
  echo "         one scheduling outcome. Collect more runs, or check that the"
  echo "         concurrent part of startup is still racing."
fi

echo
echo "next: ./scripts/build.sh --baseline"
echo "      ./scripts/generate-order-file.sh --binary build/Release/OrderFilesIOS.app/OrderFilesIOS \\"
echo "          $dest/*.profraw > config/order.txt"
