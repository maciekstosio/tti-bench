#!/usr/bin/env bash
#
# Build one of the three configurations.
#
#   ./scripts/build.sh --baseline     plain Release, nothing added
#   ./scripts/build.sh --generate     instrumented, writes a profile at startup
#   ./scripts/build.sh --consume      links with config/order.txt
#
# Options
#   --device        build for a real device instead of the simulator
#   --quiet         only print the resulting .app path
#
# Products go to build/<Variant>/OrderFilesIOS.app. Each variant has its own
# directory, so a baseline and an ordered build can sit side by side and be
# compared with nm.
#
set -euo pipefail
cd "$(dirname "$0")/.."

config="" ; variant="" ; sdk=iphonesimulator ; sign=() ; quiet=0

while [ $# -gt 0 ]; do
  case "$1" in
    --baseline) config=Release;                  variant=Release; shift ;;
    --generate) config=ReleaseGenerateOrderFile; variant=Gen;     shift ;;
    --consume)  config=ReleaseConsumeOrderFile;  variant=Consume; shift ;;
    --device)   sdk=iphoneos
                # The projects never sign (simulator builds need no signature), but a
                # device refuses an unsigned app, so device builds sign with your team.
                sign=(CODE_SIGNING_ALLOWED=YES CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development"
                      "DEVELOPMENT_TEAM=${DEVELOPMENT_TEAM:?set DEVELOPMENT_TEAM to your Apple team ID to build for a device}"
                      -allowProvisioningUpdates)
                shift ;;
    --quiet)    quiet=1; shift ;;
    -h|--help)  sed -n '2,/^set -euo/p' "$0" | sed 's/^# \{0,1\}//; $d'; exit 0 ;;
    *)          echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

[ -n "$config" ] || { echo "error: pick --baseline, --generate or --consume" >&2; exit 2; }

if [ "$config" = ReleaseConsumeOrderFile ] && [ ! -s config/order.txt ]; then
  echo "error: config/order.txt is missing or empty. Generate it from your own runs:" >&2
  echo "         ./scripts/build.sh --generate" >&2
  echo "         ./scripts/collect-profiles.sh <udid> 6" >&2
  echo "         ./scripts/build.sh --baseline" >&2
  echo "         ./scripts/generate-order-file.sh --binary build/Release/OrderFilesIOS.app/OrderFilesIOS \\" >&2
  echo "             config/profiles/*.profraw > config/order.txt" >&2
  exit 1
fi

out="$PWD/build/$variant"
log=$(mktemp)
if xcodebuild -project OrderFilesIOS.xcodeproj -target OrderFilesIOS \
     -configuration "$config" -sdk "$sdk" ARCHS=arm64  ${sign[@]+"${sign[@]}"} \
     CONFIGURATION_BUILD_DIR="$out" build > "$log" 2>&1; then
  # The Consume configuration asks for -order_file_statistics, so the linker
  # reports any entry it could not place. Record the verdict next to the product
  # so verify.sh can read it, and show it here as well.
  grep 'ld: warning.*order_file' "$log" | sed 's/.*ld: warning/ld: warning/' \
    > "$out/order-file-warnings.txt" || true
  sed 's/^/  /' "$out/order-file-warnings.txt"
  rm -f "$log"
else
  tail -30 "$log" >&2; rm -f "$log"; exit 1
fi

app="build/$variant/OrderFilesIOS.app"    # relative, for readable output
if [ "$quiet" = 1 ]; then
  echo "$app"
else
  echo "built $config -> $app"
  if [ "$config" = ReleaseGenerateOrderFile ]; then
    echo "  profile sections: $(otool -l "$app/OrderFilesIOS" | grep -c llvm_prf)"
  fi
fi
