#!/usr/bin/env bash
#
# What the scripts in this folder have in common. Sourced by them, after they
# have cd'd to the example's root, never run on its own.
#
# The first argument of every script is the platform. It is taken off the
# argument list here and left in $platform.

platform="${1:-}"
case "$platform" in
  ios|android) shift ;;
  *) echo "error: the first argument is the platform, ios or android" >&2; exit 2 ;;
esac

BUNDLE_ID=com.swmansion.StartupRN
PACKAGE=com.swmansion.startuprn

# What a build needs before it can start. React Native's own tooling runs under
# node during a build, and an old one fails deep inside Metro with an error that
# says nothing about the cause.
require_build_tools() {
  local major
  major=$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)
  [ "$major" -ge 22 ] || {
    echo "error: React Native 0.88 needs Node 22.11 or newer, and this shell has" >&2
    echo "       $(node --version 2>/dev/null || echo none)." >&2
    exit 1
  }
  [ -d node_modules/react-native ] || {
    echo "error: the JavaScript dependencies are not installed. Run: npm install" >&2
    exit 1
  }
}

# Where a build of one mode keeps its products.
ios_app()     { echo "build/ios/$1/Build/Products/Release-iphonesimulator/StartupRN.app"; }
ios_exe()     { echo "$(ios_app "$1")/StartupRN"; }
android_lib() { echo "build/android/$1/libstartupwork.so"; }

# The NDK the app pins in android/build.gradle, and the LLVM tools inside it,
# so that the scripts read the libraries with the toolchain that built them.
android_tools() {
  EXAMPLES_NDK_VERSION=$(sed -n 's/.*ndkVersion = "\(.*\)".*/\1/p' android/build.gradle)
  export EXAMPLES_NDK_VERSION
  . ../shared/android/ndk-env.sh
}

# How many different startup orders a merged profile holds.
distinct_orders() {   # distinct_orders <llvm-profdata command...> -- <profile>
  local tool=()
  while [ "$1" != "--" ]; do tool+=("$1"); shift; done
  "${tool[@]}" show --temporal-profile-traces "$2" \
    | awk '/Trace [0-9]+ \(/{if(t)print t; t=""; next} /^    /{t=t" "$0} END{if(t)print t}' \
    | sort -u | wc -l | tr -d ' '
}
