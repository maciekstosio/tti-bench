#include "startup.h"
#include "cmodule.h"
#include "cppmodule.hpp"
#include <thread>
#include <vector>

// The startup path runs on several threads. Each worker below races the
// main-thread calls and the other workers, and the scheduler decides how
// they interleave, so launches record different traces. Joining only makes
// membership deterministic: everything has run by the time this returns,
// so the profile contains all of it.
void startup_sequence() {
    engine::Pipeline pipeline;
    std::vector<std::thread> workers;

    workers.emplace_back([] { engine::Pipeline bg; c_fn_17(); });
    workers.emplace_back([] { engine::Pipeline bg; c_fn_29(); });
    workers.emplace_back([] { engine::Pipeline bg; bg.cppStage22(); });

    c_fn_19();
    pipeline.cppStage18();
    pipeline.cppStage11();

    for (auto &w : workers) { w.join(); }
}

// Runs only after the profile has been written, so none of these may ever
// appear in the order file.
void post_dump_sequence() {
    engine::Pipeline pipeline;
    c_fn_07();
    c_fn_18();
    c_fn_00();
    pipeline.cppStage16();
    c_fn_14();
    pipeline.cppStage24();
    c_fn_01();
    pipeline.cppStage06();
    c_fn_28();
    pipeline.cppStage10();
    pipeline.cppStage21();
    pipeline.cppStage05();
    pipeline.cppStage19();
    pipeline.cppStage17();
    c_fn_26();
    c_fn_13();
    pipeline.cppStage04();
    c_fn_15();
    pipeline.cppStage28();
    c_fn_25();
    pipeline.cppStage14();
    pipeline.cppStage26();
    c_fn_21();
    pipeline.cppStage23();
    c_fn_27();
    c_fn_23();
    pipeline.cppStage03();
    c_fn_06();
    pipeline.cppStage09();
    pipeline.cppStage27();
    c_fn_11();
    pipeline.cppStage02();
    pipeline.cppStage15();
    pipeline.cppStage13();
    c_fn_20();
    pipeline.cppStage12();
    c_fn_02();
    c_fn_24();
    pipeline.cppStage00();
    c_fn_09();
    pipeline.cppStage08();
    pipeline.cppStage25();
    pipeline.cppStage29();
    pipeline.cppStage07();
    pipeline.cppStage01();
    c_fn_12();
    c_fn_05();
    c_fn_22();
    c_fn_10();
    c_fn_03();
    c_fn_08();
    pipeline.cppStage20();
    c_fn_04();
    c_fn_16();
}
