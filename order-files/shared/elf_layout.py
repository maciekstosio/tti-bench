#!/usr/bin/env python3
"""Judge where the startup functions ended up in a laid out library.

Comparing symbol names position by position only works for the order file
route, where the linker is handed an exact list. The linker route runs its own
clustering, so the resulting order is its own and will not match the list the
profile produced. What both routes promise is the same thing, and it is the
thing that matters for paging: the functions that run during startup sit
together at the front of the text section, instead of being spread across the
whole library.

So the check here is about addresses rather than names. It reads the symbol
tables of the two libraries, finds the startup functions in each, and asks how
many distinct pages they touch and whether those pages run consecutively from
the first page of the text section.

With --rest it also asks whether everything outside the startup set kept the
relative order it had in the baseline. The functions that run after the profile
is written are in that set, so this is also what shows they never move.
"""

import argparse
import sys


def symbols(path):
    """Read 'address name' pairs out of a saved llvm-nm listing."""
    out = {}
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            parts = line.split(None, 2)
            if len(parts) == 3 and parts[1] in ("t", "T"):
                out[parts[2].strip()] = int(parts[0], 16)
    return out


def names_in_order(path):
    """The text symbols of a saved llvm-nm -n listing, lowest address first."""
    out = []
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            parts = line.split(None, 2)
            if len(parts) == 3 and parts[1] in ("t", "T"):
                out.append(parts[2].strip())
    return out


def pages(addresses, page_size):
    return sorted({address // page_size for address in addresses})


def describe(addresses, page_size):
    if not addresses:
        return "no startup functions found"
    return "%d functions across %d distinct %d KB page(s), %.1f KB first to last" % (
        len(addresses), len(pages(addresses, page_size)), page_size // 1024,
        (max(addresses) - min(addresses)) / 1024.0,
    )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--page-size", type=int, required=True)
    parser.add_argument("--startup", required=True, help="one symbol name per line")
    parser.add_argument("--before", required=True, help="llvm-nm listing, baseline")
    parser.add_argument("--after", required=True, help="llvm-nm listing, laid out")
    parser.add_argument("--rest", action="store_true",
                        help="also check that the other symbols kept their order")
    args = parser.parse_args()

    with open(args.startup, encoding="utf-8") as handle:
        wanted = [line.strip() for line in handle if line.strip()]

    before, after = symbols(args.before), symbols(args.after)
    hot_before = [before[name] for name in wanted if name in before]
    hot_after = [after[name] for name in wanted if name in after]

    if not hot_after:
        print("FAIL: none of the %d startup functions are in the laid out library"
              % len(wanted))
        return 1

    # The lowest text address is where the section begins, near enough for this.
    text_start = min(after.values())
    touched = pages(hot_after, args.page_size)
    first_page = text_start // args.page_size
    consecutive = touched == list(range(touched[0], touched[0] + len(touched)))

    failed = 0
    if consecutive and touched[0] == first_page:
        print("PASS: all %d startup functions sit on the first %d page(s) of text, "
              "within %.1f KB of its start"
              % (len(hot_after), len(touched), (max(hot_after) - text_start) / 1024.0))
    elif consecutive:
        print("FAIL: the startup functions are packed together but start %d page(s) "
              "into the text section rather than at its beginning"
              % (touched[0] - first_page))
        failed = 1
    else:
        print("FAIL: the startup functions are scattered over %d non-consecutive "
              "page(s)" % len(touched))
        failed = 1

    print()
    print("startup functions BEFORE: %s" % describe(hot_before, args.page_size))
    print("startup functions AFTER:  %s" % describe(hot_after, args.page_size))

    if args.rest:
        placed = {name for name in wanted if name in after}
        rest_before = [name for name in names_in_order(args.before) if name not in placed]
        rest_after = [name for name in names_in_order(args.after) if name not in placed]
        print()
        if rest_before == rest_after:
            print("PASS: the other %d symbols keep their baseline relative order"
                  % len(rest_after))
        else:
            print("FAIL: symbols outside the startup set were reshuffled")
            shown = 0
            for index in range(max(len(rest_before), len(rest_after))):
                was = rest_before[index] if index < len(rest_before) else "(end)"
                now = rest_after[index] if index < len(rest_after) else "(end)"
                if was != now:
                    print("  #%d before: %s" % (index, was[:70]))
                    print("  #%d after:  %s" % (index, now[:70]))
                    shown += 1
                    if shown == 5:
                        break
            failed = 1
    return failed


if __name__ == "__main__":
    sys.exit(main())
