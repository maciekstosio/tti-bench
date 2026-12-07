#!/usr/bin/env bash
#
# Toolchain lookup shared by the Android examples. Sourced by their scripts,
# never run on its own.
#
# Every script needs the same three answers: which SDK, which NDK, and where the
# LLVM tools sit inside it. The NDK version is read from the example's
# gradle.properties, so the Gradle build and the scripts cannot disagree about
# which toolchain is in use. Override it for one command with
# EXAMPLES_NDK_VERSION.
#
# Callers are expected to have cd'd to the example's root already.

: "${ANDROID_HOME:=$HOME/Library/Android/sdk}"
export ANDROID_HOME

gradle_property() {   # gradle_property <key> [default]
  local value
  value=$(sed -n "s/^$1=//p" gradle.properties 2>/dev/null | tail -1)
  printf '%s' "${value:-${2:-}}"
}

NDK_VERSION="${EXAMPLES_NDK_VERSION:-$(gradle_property ndkVersion)}"
[ -n "$NDK_VERSION" ] || {
  echo "error: ndkVersion is not set in gradle.properties" >&2
  exit 1
}

case "$(uname -s)" in
  Darwin) NDK_HOST=darwin-x86_64 ;;
  Linux)  NDK_HOST=linux-x86_64 ;;
  *) echo "error: unsupported host $(uname -s)" >&2; exit 1 ;;
esac

NDK="$ANDROID_HOME/ndk/$NDK_VERSION"
NDKBIN="$NDK/toolchains/llvm/prebuilt/$NDK_HOST/bin"
[ -x "$NDKBIN/clang" ] || {
  echo "error: NDK $NDK_VERSION is not installed under $ANDROID_HOME/ndk" >&2
  echo "       sdkmanager 'ndk;$NDK_VERSION'" >&2
  exit 1
}

TARGET="$(gradle_property ndkTarget aarch64-linux-android24)"

export NDK_VERSION NDK NDKBIN NDK_HOST TARGET
