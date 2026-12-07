#!/usr/bin/env bash
#
# Write the module's native sources.
#
#   ./scripts/gen-sources.sh
#
# The module carries the same code as the four native examples, and it comes
# from their own generators, pointed at this module instead of at their apps.
# The result is committed, so this only needs running after a generator changes.
#
set -euo pipefail
cd "$(dirname "$0")/.."

ios=modules/startup-work/ios/generated
android=modules/startup-work/android/src/main/cpp/generated
rm -rf "$ios" "$android"

# Swift names its Objective-C header after the module it is compiled into, and
# inside a pod that is the pod's name.
python3 ../order-files/ios/scripts/gen_sources.py --out "$ios" --swift-header StartupWork-Swift.h
python3 ../pgo/ios/scripts/gen_sources.py --out "$ios"
python3 ../order-files/android/scripts/gen_sources.py --out "$android"
python3 ../pgo/android/scripts/gen_sources.py --out "$android"
