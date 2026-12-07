#!/usr/bin/env bash
#
# The launch loop shared by the iOS examples. Sourced by their
# collect-profiles.sh, never run on its own.
#
#   ios_install     <udid> <device 0|1> <app>
#   ios_launch_runs <udid> <device 0|1> <bundle> <staging> <tag> <runs> <wait>
#   ios_copy_out    <staging> <dest dir>
#
# ios_launch_runs launches the app <runs> times and leaves one profile per
# launch under <staging>, named after <tag>. On a simulator the app runs on the
# host, so LLVM_PROFILE_FILE can point straight into <staging>. On a device the
# profile stays in the app container and is copied out after each launch.
#
# ios_copy_out numbers every non-empty profile in <staging> as
# <dest dir>/run-NN.profraw and sets PROFILE_COUNT to how many there were.

ios_install() {
  local udid="$1" device="$2" app="$3"
  echo "installing $app"
  if [ "$device" = 1 ]; then
    xcrun devicectl device install app --device "$udid" "$app" >/dev/null
  else
    xcrun simctl install "$udid" "$app"
  fi
}

ios_launch_runs() {
  local udid="$1" device="$2" bundle="$3" staging="$4" tag="$5" runs="$6" wait="$7" i
  # On a device the app's tmp keeps every profile written into it, by this
  # session and by earlier ones (another family, say). Name each launch's file
  # after this session and copy back only that one.
  local session copy
  session=$(date +%s)
  for i in $(seq "$runs"); do
    printf "run %d/%d " "$i" "$runs"
    if [ "$device" = 1 ]; then
      xcrun devicectl device process launch --device "$udid" --terminate-existing \
        --environment-variables "{\"LLVM_PROFILE_FILE\":\"%t/$tag-$session-$i-%p.profraw\"}" \
        "$bundle" >/dev/null
      sleep "$wait"
      copy=$(mktemp -d)
      xcrun devicectl device copy from --device "$udid" --domain-type appDataContainer \
        --domain-identifier "$bundle" --source tmp --destination "$copy" >/dev/null
      mkdir -p "$staging/$tag-$i"
      find "$copy" -name "$tag-$session-$i-*.profraw" -exec mv {} "$staging/$tag-$i/" \;
      rm -rf "$copy"
    else
      xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || true
      SIMCTL_CHILD_LLVM_PROFILE_FILE="$staging/$tag-$i-%p.profraw" \
        xcrun simctl launch "$udid" "$bundle" >/dev/null
      sleep "$wait"
    fi
    echo "done"
  done
  [ "$device" = 1 ] || xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || true
}

ios_copy_out() {
  local staging="$1" dest="$2" i=1 f
  rm -rf "$dest"; mkdir -p "$dest"
  while IFS= read -r f; do
    cp "$f" "$(printf '%s/run-%02d.profraw' "$dest" "$i")"
    i=$((i + 1))
  done < <(find "$staging" -name '*.profraw' -size +0 | sort)
  PROFILE_COUNT=$((i - 1))
}
