#!/usr/bin/env python3
"""Map the function names in a temporal profile onto the symbols a binary
actually contains.

    demangle.py <binary> <llvm-profdata-order-output> > order.txt

The profile is recorded from an instrumented build and the order file is linked
into a different one, so the two have to agree on names. For C, C++ and
Objective-C they always do: identical functions are deduplicated by ld64, which
folds them to a single address and keeps every name as an alias.

Swift deduplicates earlier, in an LLVM IR pass inside the compiler, and the
surviving function is renamed. Instrumentation is what makes the builds
disagree, because every function gets its own profile counter, so bodies that
were identical no longer are and the merge does not happen. The instrumented
build keeps names the shipping build folded away, and the profile records them.

The demangler resolves that. A Swift specialisation demangles to
"<variant> of <function>", so the function it stands for can be read out of the
description and looked up in the binary:

    $s…swiftStep18yyFZTf4d_n    function signature specialization <Arg[0] = Dead> of static SwiftWork.swiftStep18() -> ()
    $s…swiftStep25yyFZTf4d_nTm  merged function signature specialization <Arg[0] = Dead> of static SwiftWork.swiftStep25() -> ()
    $s…swiftStep18yyFZ          static SwiftWork.swiftStep18() -> ()

Local functions need a second translation. The profile names a `static`
function, or one in an anonymous namespace, as "<source file>;<function>", so
that two files can each have a helper of the same name. ld64 spells the same
thing "<object file>:<symbol>", so "CModule.c;helper" becomes
"CModule.o:_helper". The demo app has no such functions, so none appear in its
order file, but a real app has plenty, and without this step they would be
reported as absent and silently left out.

Statistics go to stderr, the order file to stdout.
"""
import os
import re
import subprocess
import sys

SYMBOL = re.compile(r"^([0-9a-f]+) ([tT]) (.+)$")

# IRPGO separates the source file from a local function's name with ';'. Older
# compilers used ':', which this script does not handle, because Objective-C
# selectors contain ':' and the two cannot be told apart.
LOCAL = ";"


def demangle(names):
    """One line in, one line out. Fed through stdin rather than argv, because
    Objective-C method names start with '-' and argv treats them as flags.
    Names that are not Swift come back unchanged, which is what makes it safe
    to run the whole list through."""
    if not names:
        return []
    result = subprocess.run(["xcrun", "swift", "demangle", "--compact"],
                            input="\n".join(names), capture_output=True, text=True)
    lines = result.stdout.split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    if len(lines) != len(names):
        sys.exit(f"error: demangler returned {len(lines)} lines "
                 f"for {len(names)} symbols")
    return lines


def function(description):
    """The function a description ultimately stands for. Specialisations read
    "<variant> of <function>" and the variants nest, so it is whatever follows
    the last ' of '. That part survives the optimiser renaming things, which is
    what lets the two builds be compared."""
    while " of " in description:
        description = description.split(" of ", 1)[1]
    return description


def text_symbols(binary):
    out = subprocess.run(["xcrun", "nm", "-n", binary],
                         capture_output=True, text=True).stdout
    return [(m.group(1), m.group(3))
            for m in (SYMBOL.match(l) for l in out.split("\n")) if m]


def macho(name):
    """Mach-O prefixes C-linkage symbols with one underscore and leaves
    Objective-C methods alone, since their symbol name is the selector."""
    return name if name[:2] in ("-[", "+[") else "_" + name


def parse(entry):
    """Split a profile entry into the source file, if the function is local to
    one, and the function's name."""
    source, sep, name = entry.partition(LOCAL)
    return (source, name) if sep else (None, entry)


def object_file(source):
    """The object file a source file compiles to, by its leaf name, which is
    how ld64 wants it in an order file."""
    return os.path.splitext(os.path.basename(source))[0] + ".o"


def main(binary, order_raw):
    rows = text_symbols(binary)
    address, by_function = {}, {}
    for (addr, name), desc in zip(rows, demangle([n for _, n in rows])):
        address.setdefault(name, addr)
        by_function.setdefault(function(desc), []).append((addr, name, desc))

    profile = [parse(l.strip()) for l in open(order_raw)
               if l.strip() and not l.startswith("#")]

    out, seen = [], set()
    stat = dict(exact=0, local=0, resolved=0, ambiguous=0, absent=0)

    for (source, name), desc in zip(profile, demangle([n for _, n in profile])):
        symbol = macho(name)

        if symbol in address:
            stat["exact"] += 1
            if source is not None:
                stat["local"] += 1
                symbol = f"{object_file(source)}:{symbol}"
        else:
            candidates = by_function.get(function(desc), [])
            addresses = {a for a, _, _ in candidates}
            if len(addresses) == 1:
                # Prefer the candidate that is the bare function rather than
                # another variant of it.
                symbol = next((n for _, n, d in candidates if d == function(desc)),
                              candidates[0][1])
                stat["resolved"] += 1
            elif addresses:
                print(f"  ambiguous, skipped: {name}", file=sys.stderr)
                stat["ambiguous"] += 1
                continue
            else:
                stat["absent"] += 1
                continue

        if symbol not in seen:
            seen.add(symbol)
            out.append(symbol)

    print("\n".join(out))
    print("resolved: {exact} by name ({local} local, written as object:symbol), "
          "{resolved} through the demangled function, "
          "skipped: {ambiguous} ambiguous, {absent} absent from the binary"
          .format(**stat), file=sys.stderr)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
