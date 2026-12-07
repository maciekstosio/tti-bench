#!/usr/bin/env bash
#
# The profile merge shared by the PGO examples. Sourced by their
# merge-profiles.sh, never run on its own.
#
#   pgo_merge <family> [profile]...
#
# Callers set PROFDATA to the llvm-profdata command of their toolchain, as an
# array, and RECORD_HINT to the command that records profiles, for the error
# message when there are none.
#
# With no profiles named, everything in config/raw-<family> is used. The
# result goes to config/merged-<family>.profdata, and the family is part of
# the name on purpose, because the two kinds are not interchangeable and
# nothing downstream will notice if they are swapped.

pgo_level() {   # pgo_level <profile>, the instrumentation level in its header
  "${PROFDATA[@]}" show "$1" | sed -n 's/^Instrumentation level: *//p'
}

pgo_merge() {
  local family="$1" input level out
  shift
  case "$family" in
    ir|frontend) ;;
    *) echo "error: --family takes ir or frontend" >&2; exit 2 ;;
  esac

  if [ $# -eq 0 ]; then
    set -- "config/raw-$family"/*.profraw
    [ -e "$1" ] || { echo "error: no profiles in config/raw-$family" >&2
                     echo "       $RECORD_HINT --family $family" >&2; exit 1; }
  fi

  # Every input has to come from the asked-for family. llvm-profdata merges the
  # two families without complaint and labels the result with just one of
  # them, so a mix would go unnoticed after this point.
  for input in "$@"; do
    level=$(pgo_level "$input")
    case "$family:$level" in
      ir:IR*|frontend:Front-end*) ;;
      *) echo "error: $input was recorded with the ${level%% *} family, not $family" >&2
         exit 1 ;;
    esac
  done

  out="config/merged-$family.profdata"
  "${PROFDATA[@]}" merge -o "$out" "$@"
  echo "merged $# profile(s) into $out"
  echo "  instrumentation level: $(pgo_level "$out")"
}
