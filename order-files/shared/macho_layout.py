#!/usr/bin/env python3
"""Judge where an order file put things in a Mach-O binary.

    macho_layout.py placement --ordered BIN --order-file FILE
    macho_layout.py rest --baseline BIN --ordered BIN --order-file FILE
    macho_layout.py spread --binary BIN --order-file FILE

placement asks whether every function the order file names sits at the front
of the text, on consecutive pages. It is checked by address rather than by
comparing names in sequence, because ld64 folds identical bodies and then
several names share one address, which makes a name-by-name comparison
meaningless.

rest asks whether everything the order file does not name kept the relative
order it had in the baseline. Symbols sharing an address with an ordered one
are left out: they are aliases of placed code and travel with it by definition.
So is anything else that ended up inside the ordered block, which happens when
listed functions are nothing but a jump into a body they share. The linker
keeps that body with them, and the check names it rather than failing on it.

spread counts the pages the named functions touch in one binary, which is the
before and after of the whole exercise.

Each mode prints its verdict and exits non-zero when it is a failure.
"""
import argparse
import re
import subprocess
import sys

PAGE = 16384
SYMBOL = re.compile(r"^([0-9a-f]+) ([tT]) (.+)$")


def text_symbols(binary):
    """(address, name) for every text symbol, in address order."""
    out = subprocess.run(["xcrun", "nm", "-n", binary],
                         capture_output=True, text=True).stdout
    return [(int(m.group(1), 16), m.group(3))
            for m in (SYMBOL.match(line) for line in out.split("\n")) if m]


def ordered_names(path):
    """The symbols an order file names. A local function is written as
    "<object file>:<symbol>", and nm knows only the symbol."""
    with open(path, encoding="utf-8") as handle:
        return [re.sub(r"^[A-Za-z0-9_.+-]+\.o:", "", line.strip())
                for line in handle if line.strip()]


def placement(args):
    order = ordered_names(args.order_file)
    # The Mach-O header is listed as a text symbol at the start of the segment,
    # which in a device build lies a whole page before __text, so it must not
    # be where the pages are counted from.
    rows = [row for row in text_symbols(args.ordered) if row[1] != "__mh_execute_header"]
    addr = {}
    for address, name in rows:
        addr.setdefault(name, address)
    base = min(address for address, _ in rows)
    offs = [addr[name] - base for name in order if name in addr]
    missing = [name for name in order if name not in addr]
    pages = sorted({off // PAGE for off in offs})
    if missing:
        print(f"FAIL: {len(missing)} order file entries are absent from the binary")
        for name in missing[:5]:
            print("  ", name)
        return 1
    if pages != list(range(len(pages))):
        print(f"FAIL: startup functions are scattered across pages {pages}")
        return 1
    print(f"PASS: all {len(offs)} startup functions sit on the first {len(pages)} "
          f"page(s), within {max(offs)/1024:.1f} KB of the start of __text")
    return 0


def rest(args):
    header = "__mh_execute_header"
    before = [row for row in text_symbols(args.baseline) if row[1] != header]
    after = [row for row in text_symbols(args.ordered) if row[1] != header]
    order = set(ordered_names(args.order_file))
    placed = {address for address, name in after if name in order}
    alias = {name for address, name in after if address in placed}
    carried = [name for address, name in after
               if placed and min(placed) < address < max(placed) and name not in alias]
    moved = alias | set(carried)
    tail_before = [name for _, name in before if name not in moved]
    tail_after = [name for _, name in after if name not in moved]
    if carried:
        print(f"NOTE: {len(carried)} symbol(s) the order file does not name sit inside "
              "the ordered block and moved with it:")
        for name in carried[:5]:
            print("  ", name[:90])
    if tail_before == tail_after:
        print(f"PASS: the other {len(tail_after)} symbols keep their baseline relative order")
        return 0
    first = next((i for i, (x, y) in enumerate(zip(tail_before, tail_after)) if x != y),
                 min(len(tail_before), len(tail_after)))
    print(f"FAIL: symbols outside the order file were reshuffled, first at #{first}")
    print("   before:", (tail_before[first] if first < len(tail_before) else "(end)")[:70])
    print("   after: ", (tail_after[first] if first < len(tail_after) else "(end)")[:70])
    return 1


def spread(args):
    order = ordered_names(args.order_file)
    found = [address for address, name in text_symbols(args.binary)
             if any(wanted in name for wanted in order)]
    if not found:
        print("no startup functions found")
        return 0
    pages = {address // PAGE for address in found}
    print(f"{len(found)} functions across {len(pages)} distinct 16 KB page(s), "
          f"{(max(found) - min(found)) / 1024:.1f} KB first to last")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    modes = parser.add_subparsers(dest="mode", required=True)
    p = modes.add_parser("placement")
    p.add_argument("--ordered", required=True)
    p.add_argument("--order-file", required=True)
    p.set_defaults(run=placement)
    p = modes.add_parser("rest")
    p.add_argument("--baseline", required=True)
    p.add_argument("--ordered", required=True)
    p.add_argument("--order-file", required=True)
    p.set_defaults(run=rest)
    p = modes.add_parser("spread")
    p.add_argument("--binary", required=True)
    p.add_argument("--order-file", required=True)
    p.set_defaults(run=spread)
    args = parser.parse_args()
    return args.run(args)


if __name__ == "__main__":
    sys.exit(main())
