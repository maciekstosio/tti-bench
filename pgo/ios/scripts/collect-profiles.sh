#!/usr/bin/env bash
#
# Run the instrumented app and copy the profiles it writes into config/raw.
#
#   ./scripts/collect-profiles.sh <simulator-udid> [runs] [--family ir|frontend]
#   ./scripts/collect-profiles.sh --device <udid> [runs] [--family ir|frontend]
#
# One profile per launch. PGO does not care about the order things happened in,
# so a handful of runs is enough. What matters is that the runs are
# representative of the work you want optimised.
#
# Profiles land in config/raw-<family>/run-NN.profraw, replacing whatever was
# there.
#
set -euo pipefail
cd "$(dirname "$0")/.."
. ../../shared/ios/collect.sh

BUNDLE=com.swmansion.PgoIOS
device=0 ; family=ir
positional=()
while [ $# -gt 0 ]; do
  case "$1" in
    --device)   device=1; shift ;;
    --family)   family="${2:?missing value for --family}"; shift 2 ;;
    *) positional+=("$1"); shift ;;
  esac
done
set -- "${positional[@]:-}"
UDID="${1:?usage: $0 [--device] <udid> [runs] [--family ir|frontend]}"
RUNS="${2:-5}"

case "$family" in ir|frontend) ;; *) echo "error: --family takes ir or frontend" >&2; exit 2 ;; esac

app=build/instrumented-$family/PgoIOS.app
[ -d "$app" ] || { echo "error: $app not found. Build it first:" >&2
                   echo "         ./scripts/build.sh --generate --family $family" >&2; exit 1; }

dest=config/raw-$family
staging=$(mktemp -d); trap 'rm -rf "$staging"' EXIT

ios_install "$UDID" "$device" "$app"
ios_launch_runs "$UDID" "$device" "$BUNDLE" "$staging" run "$RUNS" 3
ios_copy_out "$staging" "$dest"
n=$PROFILE_COUNT
[ "$n" -gt 0 ] || { echo "error: no profiles were written. The app writes its" >&2
                    echo "       profile from pgo_write_profile(); check the" >&2
                    echo "       on-screen banner and the device log." >&2; exit 1; }

echo
echo "$n profile(s) in $dest"
echo "next: ./scripts/merge-profiles.sh --family $family"
