#!/usr/bin/env python3
"""Generate 30 C and 30 C++ functions whose source order is independent of the
order they are called in, so the effect of an order file is unambiguous.

Deterministic (seed 1337). Only 10% of each language runs during startup, which
is the realistic case: a thin startup path scattered through a large library.
Two of those six run on a separate thread, so the interleaving is decided by the
scheduler and no two launches record the same trace. The other 90% run after the
profile has been written and can never enter the order file.

Bodies are padded with volatile arithmetic, which survives -O2 and cannot be
folded together by the linker, so 60 functions span many pages instead of one.

Writes into this example by default. --out sends the same sources somewhere
else, which is how the React Native example gets an identical copy.
"""
import argparse
import random
import pathlib

SEED = 1337
PER_LANG = 30
STARTUP_PER_LANG = 3      # 10%
BACKGROUND_COUNT = 3      # of the six, how many run on their own thread
PAD_OPS = 60              # ~3 KB of code per function

root = pathlib.Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
parser.add_argument("--out", type=pathlib.Path,
                    default=root / "app" / "src" / "main" / "cpp")
args = parser.parse_args()

rnd = random.Random(SEED)
cpp = args.out
cpp.mkdir(parents=True, exist_ok=True)


def body(tag, log):
    ops = "".join(
        " v ^= {}; v += {}; v *= 3; v -= {};".format(i * 7 + 1, i * 13 + 3, i + len(tag))
        for i in range(PAD_OPS))
    return "{{ volatile long v = {};{} {} }}".format(len(tag), ops, log)


c_names = ["c_fn_{:02d}".format(i) for i in range(PER_LANG)]
cpp_names = ["cppStage{:02d}".format(i) for i in range(PER_LANG)]


def pick(names):
    chosen = rnd.sample(names, STARTUP_PER_LANG)
    return chosen, [n for n in names if n not in chosen]


c_start, c_late = pick(c_names)
cpp_start, cpp_late = pick(cpp_names)

# C.
order = c_names[:]
rnd.shuffle(order)
cpp.joinpath("cmodule.h").write_text(
    '#pragma once\n#ifdef __cplusplus\nextern "C" {\n#endif\n'
    + "".join("void {}(void);\n".format(n) for n in order)
    + '#ifdef __cplusplus\n}\n#endif\n')
cpp.joinpath("cmodule.c").write_text(
    '#include "cmodule.h"\n#include <android/log.h>\n\n'
    '#define NOINLINE __attribute__((noinline))\n'
    '#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, "orderfiles", __VA_ARGS__)\n\n'
    + "".join(
        'NOINLINE void {}(void) {}\n'.format(n, body(n, 'LOGI("{} %ld", v);'.format(n)))
        for n in order))

# C++.
order = cpp_names[:]
rnd.shuffle(order)
cpp.joinpath("cppmodule.hpp").write_text(
    "#pragma once\nnamespace engine {\nclass Pipeline {\npublic:\n"
    + "".join("    void {}() const;\n".format(n) for n in order)
    + "};\n}\n")
cpp.joinpath("cppmodule.cpp").write_text(
    '#include "cppmodule.hpp"\n#include <android/log.h>\n\n'
    '#define NOINLINE __attribute__((noinline))\n'
    '#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, "orderfiles", __VA_ARGS__)\n\n'
    'namespace engine {\n'
    + "".join(
        'NOINLINE void Pipeline::{}() const {}\n'.format(
            n, body(n, 'LOGI("cpp_{} %ld", v);'.format(n)))
        for n in order)
    + "}\n")

# Startup driver.
startup = [("c", n) for n in c_start] + [("cpp", n) for n in cpp_start]
for _ in range(10000):
    rnd.shuffle(startup)
    if all(startup[i][0] != startup[i + 1][0] for i in range(len(startup) - 1)):
        break

# Split the startup path between the main thread and workers so that both
# groups contain both languages, which keeps the recorded trace crossing
# language boundaries no matter how the threads interleave.
for _ in range(10000):
    candidate = rnd.sample(startup, BACKGROUND_COUNT)
    rest = [x for x in startup if x not in candidate]
    if len({k for k, _ in candidate}) > 1 and len({k for k, _ in rest}) > 1:
        background, main_thread = candidate, rest
        break

late = [("c", n) for n in c_late] + [("cpp", n) for n in cpp_late]
rnd.shuffle(late)


def call(kind, item, obj="pipeline"):
    return "    {}();\n".format(item) if kind == "c" else "    {}.{}();\n".format(obj, item)


cpp.joinpath("startup.cpp").write_text(
    '#include "startup.h"\n#include "cmodule.h"\n#include "cppmodule.hpp"\n'
    '#include <thread>\n#include <vector>\n\n'
    "// The startup path runs on several threads. Each worker below races the\n"
    "// main-thread calls and the other workers, and the scheduler decides how\n"
    "// they interleave, so launches record different traces. Joining only makes\n"
    "// membership deterministic: everything has run by the time this returns,\n"
    "// so the profile contains all of it.\n"
    "void startup_sequence() {\n"
    "    engine::Pipeline pipeline;\n"
    "    std::vector<std::thread> workers;\n\n"
    + "".join(
        "    workers.emplace_back([] {{ engine::Pipeline bg; {} }});\n".format(
            call(k, i, "bg").strip())
        for k, i in background)
    + "\n"
    + "".join(call(k, i) for k, i in main_thread)
    + "\n    for (auto &w : workers) { w.join(); }\n}\n\n"
    "// Runs only after the profile has been written, so none of these may ever\n"
    "// appear in the order file.\n"
    "void post_dump_sequence() {\n"
    "    engine::Pipeline pipeline;\n"
    + "".join(call(k, i) for k, i in late)
    + "}\n")

cpp.joinpath("startup.h").write_text(
    "#pragma once\nvoid startup_sequence();\nvoid post_dump_sequence();\n")

print("{} functions per language, {} on the startup path ({}%)".format(
    PER_LANG, STARTUP_PER_LANG, 100 * STARTUP_PER_LANG // PER_LANG))
print("total {} functions, {} on startup: {} on the main thread, {} on their own threads".format(
    2 * PER_LANG, 2 * STARTUP_PER_LANG, len(main_thread), len(background)))
