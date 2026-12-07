#!/usr/bin/env bash
#
# The launch loop shared by the Android examples. Sourced by their
# collect-profiles.sh, after ndk-env.sh, never run on its own.
#
#   collect_runs <serial> <apk> <package> <remote profile> <dest> <runs> <wait>
#
# Installs the instrumented APK, then launches it <runs> times. Before each
# launch the app is stopped and the previous profile deleted, so every run
# starts cold and writes a fresh file. After <wait> seconds the profile is
# pulled into <dest>/run-NN.profraw.
#
# The profile has to sit somewhere adb can read without a debuggable build,
# which is why the examples write it into the app's external files directory.

collect_runs() {
  local serial="$1" apk="$2" pkg="$3" remote="$4" dest="$5" runs="$6" wait="$7"
  local adb="$ANDROID_HOME/platform-tools/adb" i

  rm -rf "$dest"; mkdir -p "$dest"
  echo "installing $apk"
  "$adb" -s "$serial" install -r "$apk" >/dev/null

  for i in $(seq "$runs"); do
    printf "run %d/%d " "$i" "$runs"
    "$adb" -s "$serial" shell am force-stop "$pkg"
    "$adb" -s "$serial" shell rm -f "$remote"
    "$adb" -s "$serial" shell am start -n "$pkg/.MainActivity" >/dev/null
    sleep "$wait"
    "$adb" -s "$serial" pull "$remote" "$(printf '%s/run-%02d.profraw' "$dest" "$i")" >/dev/null
    echo "done"
  done

  echo
  echo "$(ls "$dest"/*.profraw 2>/dev/null | wc -l | tr -d ' ') profile(s) in $dest"
}
