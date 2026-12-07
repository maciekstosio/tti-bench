#!/usr/bin/env python3
"""Generate 30 C + 30 C++ + 30 Objective-C + 30 Swift functions whose source order is
independent of their call order, so an order file's effect is unambiguous.

Deterministic (fixed seed). Only 10% of each language's functions run during
startup, interleaved across languages. the realistic case, where the startup
path is a thin slice scattered through a large binary. The other 90% run only
after the profile has been written, so they must never appear in the order file.

Each body is padded with volatile arithmetic so that 90 functions span many
16 KB pages; otherwise the whole demo fits in one page and the layout change,
while real, is invisible in page-fault terms.

Writes into this example by default. --out sends the same sources somewhere
else, which is how the React Native example gets an identical copy.
--swift-header names the header Swift generates for Objective-C, which is
<module name>-Swift.h and so differs wherever the sources are compiled.
"""
import argparse
import random
import pathlib

SEED = 1337
PER_LANG = 30
STARTUP_PER_LANG = 3      # 10%
BACKGROUND_PER_LANG = 1   # of those, how many run off the main thread
PAD_OPS = 60              # ~3 KB of code per function

root = pathlib.Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
parser.add_argument("--out", type=pathlib.Path, default=root / "Sources")
parser.add_argument("--swift-header", default="OrderFilesIOS-Swift.h")
args = parser.parse_args()

rnd = random.Random(SEED)
src = args.out
src.mkdir(parents=True, exist_ok=True)


def body(tag, log):
    """Volatile arithmetic: survives -Os, and differs per function so the
    linker's identical-code folding cannot merge the 90 bodies together."""
    ops = "".join(
        " v ^= {}; v += {}; v *= 3; v -= {};".format(i * 7 + 1, i * 13 + 3, i + len(tag))
        for i in range(PAD_OPS))
    return "{{ volatile long v = {};{} {} }}".format(len(tag), ops, log)


c_names = ["c_fn_{:02d}".format(i) for i in range(PER_LANG)]
cpp_names = ["cppStage{:02d}".format(i) for i in range(PER_LANG)]
swift_names = ["swiftStep{:02d}".format(i) for i in range(PER_LANG)]

# Varied selector shapes: no-arg, one-arg, two-arg with colons.
objc = []
for i in range(PER_LANG):
    base = "objcStep{:02d}".format(i)
    if i % 3 == 0:
        objc.append((base, base, ""))
    elif i % 3 == 1:
        objc.append((base + ":", base, "(NSInteger)n"))
    else:
        objc.append((base + ":withFlag:", base, "(NSInteger)n withFlag:(BOOL)f"))


def pick(names):
    chosen = rnd.sample(names, STARTUP_PER_LANG)
    return chosen, [n for n in names if n not in chosen]


c_start, c_late = pick(c_names)
cpp_start, cpp_late = pick(cpp_names)
swift_start, swift_late = pick(swift_names)
objc_idx = rnd.sample(range(PER_LANG), STARTUP_PER_LANG)
objc_start = [objc[i] for i in objc_idx]
objc_late = [objc[i] for i in range(PER_LANG) if i not in objc_idx]

# C.
order = c_names[:]
rnd.shuffle(order)
src.joinpath("CModule.h").write_text(
    '#pragma once\n#ifdef __cplusplus\nextern "C" {\n#endif\n'
    + "".join("void {}(void);\n".format(n) for n in order)
    + '#ifdef __cplusplus\n}\n#endif\n')
src.joinpath("CModule.c").write_text(
    '#include "CModule.h"\n#include <stdio.h>\n\n'
    '#define NOINLINE __attribute__((noinline))\n\n'
    + "".join(
        'NOINLINE void {}(void) {}\n'.format(
            n, body(n, 'printf("{} %ld\\n", v);'.format(n)))
        for n in order))

# C++.
order = cpp_names[:]
rnd.shuffle(order)
src.joinpath("CppModule.hpp").write_text(
    "#pragma once\nnamespace engine {\nclass Pipeline {\npublic:\n"
    + "".join("    void {}() const;\n".format(n) for n in order)
    + "};\n}\n")
src.joinpath("CppModule.cpp").write_text(
    '#include "CppModule.hpp"\n#include <cstdio>\n\n'
    '#define NOINLINE __attribute__((noinline))\n\nnamespace engine {\n'
    + "".join(
        'NOINLINE void Pipeline::{}() const {}\n'.format(
            n, body(n, 'std::printf("cpp_{} %ld\\n", v);'.format(n)))
        for n in order)
    + "}\n")

# Objective-C.
order = objc[:]
rnd.shuffle(order)
src.joinpath("ObjcWorker.h").write_text(
    "#import <Foundation/Foundation.h>\n\n@interface ObjcWorker : NSObject\n"
    + "".join(
        ("- (void){};\n".format(b) if not a else "- (void){}:{};\n".format(b, a))
        for _, b, a in order)
    + "@end\n")
src.joinpath("ObjcWorker.m").write_text(
    '#import "ObjcWorker.h"\n\n@implementation ObjcWorker\n\n'
    + "".join(
        "{} {}\n".format(
            "- (void){}".format(b) if not a else "- (void){}:{}".format(b, a),
            body(b, 'NSLog(@"objc_{} %ld", v);'.format(b)))
        for _, b, a in order)
    + "\n@end\n")

# Swift.
order = swift_names[:]
rnd.shuffle(order)


def swift_body(name):
    """Swift has no volatile, so the padding reads and writes a global. The
    optimiser cannot fold that away, and the function survives -O intact."""
    ops = "".join(
        "        v ^= {}; v &+= {}; v &*= 3; v &-= {}\n".format(
            i * 7 + 1, i * 13 + 3, i + len(name))
        for i in range(PAD_OPS))
    return ("        var v = SwiftWork.sink\n" + ops +
            "        SwiftWork.sink = v\n")


src.joinpath("SwiftWork.swift").write_text(
    "import Foundation\n\n"
    "// Exposed to Objective-C so the startup driver can call it, which is how\n"
    "// a mixed app reaches its Swift during launch.\n"
    "@objc(SwiftWork)\n"
    "public final class SwiftWork: NSObject {\n"
    "    public static var sink: Int = 0\n\n"
    + "\n".join(
        "    @objc @inline(never) public static func {}() {{\n{}    }}".format(n, swift_body(n))
        for n in order)
    + "\n}\n")

# Startup driver.
def call(kind, item):
    if kind == "c":
        return "    {}();\n".format(item)
    if kind == "swift":
        return "    [SwiftWork {}];\n".format(item)
    if kind == "cpp":
        return "    pipeline.{}();\n".format(item)
    _, base, args = item
    if not args:
        return "    [worker {}];\n".format(base)
    if "withFlag" in args:
        return "    [worker {}:1 withFlag:YES];\n".format(base)
    return "    [worker {}:1];\n".format(base)


startup = ([("c", n) for n in c_start] + [("cpp", n) for n in cpp_start]
           + [("objc", o) for o in objc_start] + [("swift", n) for n in swift_start])
# Reshuffle until no two consecutive calls come from the same language, so the
# startup trace really does cross language boundaries.
for _ in range(10000):
    rnd.shuffle(startup)
    if all(startup[i][0] != startup[i + 1][0] for i in range(len(startup) - 1)):
        break

# Split the startup path across two threads. One function per language is
# dispatched to a concurrent queue, and the rest stay on the main thread.
# Nothing in the generated code randomises anything. The interleaving of the two
# groups in the temporal trace is decided by the scheduler, so it differs from
# run to run the way a real app's startup does.
background, main_thread, taken = [], [], set()
for kind, item in startup:
    if kind not in taken and len(taken) < 4 * BACKGROUND_PER_LANG:
        taken.add(kind)
        background.append((kind, item))
    else:
        main_thread.append((kind, item))

late = ([("c", n) for n in c_late] + [("cpp", n) for n in cpp_late]
        + [("objc", o) for o in objc_late] + [("swift", n) for n in swift_late])
rnd.shuffle(late)

src.joinpath("Startup.h").write_text(
    '#pragma once\n#ifdef __cplusplus\nextern "C" {\n#endif\n'
    "void startup_sequence(void);\nvoid post_dump_sequence(void);\n"
    '#ifdef __cplusplus\n}\n#endif\n')
src.joinpath("Startup.mm").write_text(
    '#import "Startup.h"\n#import "CModule.h"\n#import "CppModule.hpp"\n'
    '#import "ObjcWorker.h"\n#import "' + args.swift_header + '"\n\n'
    "// The startup path runs on two threads. The main-thread calls below and the\n"
    "// blocks dispatched to a concurrent queue race with each other. Which of them\n"
    "// lands where in the temporal trace is up to the scheduler, so no two runs are\n"
    "// guaranteed to produce the same trace. The dispatch group is only there to\n"
    "// make membership deterministic: every function has run by the time this\n"
    "// returns, so the profile is written with all of them in it.\n"
    'extern "C" __attribute__((noinline)) void startup_sequence(void) {\n'
    "    ObjcWorker *worker = [ObjcWorker new];\n    engine::Pipeline pipeline;\n\n"
    "    dispatch_group_t group = dispatch_group_create();\n"
    "    dispatch_queue_t queue =\n"
    "        dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);\n\n"
    + "".join(
        "    dispatch_group_async(group, queue, ^{\n"
        "        ObjcWorker *bgWorker = [ObjcWorker new];\n"
        "        engine::Pipeline bgPipeline;\n"
        + call(k, i).replace("worker", "bgWorker").replace("pipeline", "bgPipeline")
        .replace("    ", "        ")
        + "    });\n"
        for k, i in background)
    + "\n"
    + "".join(call(k, i) for k, i in main_thread)
    + "\n    dispatch_group_wait(group, DISPATCH_TIME_FOREVER);\n"
    + "}\n\n"
    "// Runs only after the profile has been written. None of these may ever\n"
    "// appear in the order file.\n"
    'extern "C" __attribute__((noinline)) void post_dump_sequence(void) {\n'
    "    ObjcWorker *worker = [ObjcWorker new];\n    engine::Pipeline pipeline;\n"
    + "".join(call(k, i) for k, i in late)
    + "}\n")


print("{} functions per language across four languages, {} on the startup path ({}%), {} after the dump"
      .format(PER_LANG, STARTUP_PER_LANG,
              100 * STARTUP_PER_LANG // PER_LANG, PER_LANG - STARTUP_PER_LANG))
print("total {} functions, {} on the startup path: {} on the main thread, "
      "{} dispatched to a concurrent queue".format(
          4 * PER_LANG, 4 * STARTUP_PER_LANG, len(main_thread), len(background)))
