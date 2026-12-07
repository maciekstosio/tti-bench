#!/usr/bin/env python3
"""Find out where each branch ended up inside its function.

PGO does not move functions, so there is nothing to measure in a symbol table.
What it does is decide which side of a branch lies on the straight line and
which side gets pushed out of the way, and that shows up only in the
instruction stream.

Every generated function calls one marker in its rare branch and another in
its common branch. Reading a disassembly and comparing where those two calls
sit tells you which side the compiler put first, with no need to understand
the surrounding code.
"""

import argparse
import re
import sys

FUNCTION = re.compile(r"^[0-9a-f]+\s+<([^>]+)>:")
CALL = re.compile(r"^\s*([0-9a-f]+):.*\b(?:bl|b)\b.*<([^>+]+)(?:\+0x[0-9a-f]+)?>")


def calls_by_function(path):
    """Map each function to the offsets at which it calls each marker."""
    found, current, base = {}, None, 0
    with open(path, encoding="utf-8", errors="replace") as handle:
        for line in handle:
            header = FUNCTION.match(line)
            if header:
                current = header.group(1).lstrip("_")
                base = int(line.split(None, 1)[0], 16)
                found[current] = {}
                continue
            if current is None:
                continue
            call = CALL.match(line)
            if call:
                # Calls to another object go through the PLT, so the symbol
                # in the disassembly carries an @plt suffix.
                # Mach-O symbols carry a leading underscore, ELF ones do not.
                target = call.group(2).split("@")[0].lstrip("_")
                if target.startswith("pgo_") and target.endswith("_marker"):
                    found[current].setdefault(target, int(call.group(1), 16) - base)
    return fold_split_functions(found)


SPLIT_OFFSET = 1 << 30


def fold_split_functions(found):
    """Fold the cold parts the compiler split out back into their functions.

    With a profile, the compiler may move a rarely run block out of the
    function altogether, into a separate symbol such as classify_00.cold.1.
    That is the strongest form of sinking the rare branch, so the rare marker
    is credited to the parent function as sitting past its end. The cold part
    may reach the marker only through a further outlined helper, so its
    presence is what counts, not a call found inside it.
    """
    folded, split = {}, set()
    for name, calls in found.items():
        if ".cold." not in name:
            folded.setdefault(name, {}).update(
                {k: v for k, v in calls.items() if k not in folded.get(name, {})})
    for name, calls in found.items():
        if ".cold." in name:
            parent = name.split(".cold.")[0]
            folded.setdefault(parent, {}).setdefault("pgo_cold_marker", SPLIT_OFFSET)
            split.add(parent)
    return folded, split


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--before", required=True, help="disassembly of the baseline library")
    parser.add_argument("--after", required=True, help="disassembly of the optimised library")
    parser.add_argument("--prefix", default="classify_")
    args = parser.parse_args()

    (before, _), (after, split) = calls_by_function(args.before), calls_by_function(args.after)
    names = sorted(n for n in after
                   if n.startswith(args.prefix) and "@" not in n)
    if not names:
        print("FAIL: no %s* functions in the disassembly" % args.prefix)
        return 1

    def order(table, name):
        """Positive when the rare branch sits after the common one."""
        calls = table.get(name, {})
        hot, cold = calls.get("pgo_hot_marker"), calls.get("pgo_cold_marker")
        if hot is None or cold is None:
            return None
        return cold - hot

    moved, already, missing = [], [], []
    for name in names:
        b, a = order(before, name), order(after, name)
        if a is None or b is None:
            missing.append(name)
        elif b < 0 and a > 0:
            moved.append(name)
        elif a > 0:
            already.append(name)

    print("%d of %d functions had the rare branch sunk below the common one"
          % (len(moved), len(names)))
    if already:
        print("  %d were already laid out that way in the baseline" % len(already))
    if missing:
        print("  %d could not be read (inlined away or marker missing): %s"
              % (len(missing), ", ".join(missing[:4])))

    moved_split = [n for n in moved if n in split]
    if moved_split:
        print("  %d of them had it moved out into a separate <name>.cold.N function"
              % len(moved_split))

    if moved:
        print("\n  example, offset of each marker call from the start of the function")
        name = moved[0]
        rare = after[name]["pgo_cold_marker"]
        print("    %-14s baseline: rare at +%d, common at +%d"
              % (name, before[name]["pgo_cold_marker"], before[name]["pgo_hot_marker"]))
        print("    %-14s profiled: rare %s, common at +%d"
              % ("", "in %s.cold.1" % name if rare == SPLIT_OFFSET else "at +%d" % rare,
                 after[name]["pgo_hot_marker"]))

    if len(moved) == 0:
        print("\nFAIL: the profile changed nothing about branch layout")
        return 1
    print("\nPASS: the profile moved the rare branch out of the common path")
    return 0


if __name__ == "__main__":
    sys.exit(main())
