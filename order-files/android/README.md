# Order files on Android

Seventeen functions run during this app's startup. Before reordering they were
scattered across 7 pages of the library, after reordering they sit on 2. This
example is the whole path to that result on Android: an instrumented build,
profiles collected from real launches, a layout, and a check that the linker did
what it was told.

What an order file is and how the two platforms differ is in
[the order files README](../README.md). This one covers Android, where the
toolchain moved underneath this technique, so the right commands depend on which
NDK a project pins, and a project that works it out at build time answers that
better than a paragraph can.

## Run it

```bash
./scripts/capabilities.sh                      # what can this NDK do
./scripts/build.sh --baseline                  # the library with nothing applied
./scripts/build.sh --generate                  # instrumented build
./scripts/collect-profiles.sh <serial> 6       # six launches, profiles into config/
./scripts/merge-profiles.sh                    # one merged profile
./scripts/generate-order-file.sh > config/order.txt
./scripts/build.sh --consume                   # link with the layout
./scripts/verify.sh                            # assert and measure
```

Only the fourth step needs a device or emulator. Everything else is offline,
which is why profiles can be recorded once per release and reused by every build
after that.

The `generate-order-file.sh` step is needed only on the older route. Where lld
can read the profile directly it does the same work internally, and no order
file is produced at all.

## What verify.sh checks

It reads the artifacts the commands above leave behind and never builds or runs
anything itself.

```
route: orderfile, NDK 27.1.12297006, 16 KB pages

NOTE: lld named 2 entries it could not place:
  ld.lld: warning: symbol ordering file: no such symbol: _ZL8snprintf...
  ld.lld: warning: symbol ordering file: no such symbol: _ZNSt6__ndk16vector...

PASS: all 17 startup functions sit on the first 2 page(s) of text, within 18.3 KB of its start

startup functions BEFORE: 17 functions across 7 distinct 16 KB page(s), 129.5 KB first to last
startup functions AFTER:  17 functions across 2 distinct 16 KB page(s),  18.3 KB first to last

PASS: the other 115 symbols keep their baseline relative order
PASS: the 6 profiles hold 5 different startup orders, so the
      layout is a consensus rather than a copy of one lucky launch
```

Two of the nineteen entries are named as unplaced every time, and that is the
expected answer rather than a failure. Both are functions the profile recorded
in the instrumented library that the shipping one does not contain under that
name, so lld says so and carries on. The count is worth watching, because a
number that climbs means the layout has drifted away from the code.

The first check is the linker's own verdict, either the entries it could not
place or, on the newer route, its own count of what it ordered. The second is
measured in addresses rather than names, because the two routes produce
different orders and only one of them is a copy of the list it was handed. What
both promise is the same, and it is the thing paging cares about. The third
shows that everything outside the startup set kept its place, which is also what
demonstrates that functions running after the profile is written never move.

## The NDK caveat

Android needs one more decision than iOS does, and the reason is worth knowing
before you copy this setup into a real app.

Everything here rests on flags that moved between LLVM releases, and the NDK
carries its own snapshot of LLVM. Since `ndkVersion` is a line somebody writes
into a Gradle file by hand, projects sit on one release for years, so a real app
can be several of those moves behind. Comparing version numbers does not help,
because NDK numbers and LLVM numbers do not advance together. NDK r29 and r30
both report `clang 21.0.0` and behave differently.

So nothing here compares versions. `CMakeLists.txt` compiles and links a tiny
program with each flag and uses whatever the toolchain accepted. Two decisions
come out of that, and they are made in different builds.

**Instrumentation**, in the `--generate` build. `-ftemporal-profile` is the
supported compiler flag and arrived in LLVM 20. Before that the same machinery
is reachable as `-mllvm -pgo-temporal-instrumentation`, which hands the option
straight to the LLVM backend, where it works but carries no promise of staying
put.

**Layout**, in the `--consume` build. The older route runs `llvm-profdata order`
over the merged profile to get a list of symbol names and gives that list to lld
through `--symbol-ordering-file`. The newer route gives lld the merged profile
itself through `--irpgo-profile` and asks for `--bp-startup-sort=function`, and
lld does the clustering. Nothing is generated, and nothing has to be kept in
sync as the code changes.

Measured on four releases, the two decisions land like this:

| NDK | clang | instrumentation | layout |
| --- | --- | --- | --- |
| r27 | 18.0.2 | `-mllvm -pgo-temporal-instrumentation` | order file |
| r28 | 19.0.1 | `-mllvm -pgo-temporal-instrumentation` | order file |
| r29 | 21.0.0 | `-ftemporal-profile` | order file |
| r30 | 21.0.0 | `-ftemporal-profile` | profile straight to lld |

`./scripts/capabilities.sh` prints the same answers for whichever NDK is pinned,
by running the same probes outside a build.

Every build says which way it went, since the decision is the interesting part:

```
  orderfiles: no -ftemporal-profile on this NDK, falling back to -mllvm -pgo-temporal-instrumentation
  orderfiles: order file route, reading .../config/order.txt
  layout route: orderfile
```

## Choosing the route yourself

Where the pinned NDK supports both, you can pick.

```bash
./scripts/build.sh --consume                    # best route available, the default
./scripts/build.sh --consume --route orderfile  # always the order file
./scripts/build.sh --consume --route linker     # always the merged profile
```

`orderfile` can be forced anywhere, because `--symbol-ordering-file` exists in
every NDK tried here. It is worth forcing when you want to read the exact list
of symbols the linker was given, or to compare the two routes on one machine.

`linker` can only be forced where lld supports it. On an older toolchain the
build stops and says which of the two reasons applied, the missing merged
profile or the missing flag, rather than dropping quietly to the other route.

## Changing the NDK

The version lives in `gradle.properties`, and both Gradle and every script read
it from there, so the build and the tooling cannot disagree about which
toolchain is in use.

```properties
ndkVersion=27.1.12297006
```

To try another NDK without editing anything, set the override for the whole
round rather than for one command:

```bash
export EXAMPLES_NDK_VERSION=30.0.16248370
```

Every script reads it, and the round has to be a whole one, the baseline build
included. `verify.sh` compares two libraries using the NDK's own tools, so it
stops and says so when either of them was linked by a different NDK than the
one in use. Each NDK keeps its own configured build, which means that switching
back afterwards rebuilds nothing.

Install another one with `sdkmanager "ndk;30.0.16248370"`. Switching toolchains
means recording the profiles again, because `config/order.txt` names symbols
from the library the old toolchain produced. Linking an order file from NDK 27
against a library built by NDK 30 raised the count of unplaced entries from 2
to 8, since the names of the standard library's internal functions had moved.
That is one more argument for the newer route, where no such file exists to go
stale.

## Merging profiles into a consensus layout

Part of the startup path runs on worker threads, so every launch interleaves
differently, and the layout built from one launch is not the layout built from
several merged together. Here are both, from the same app, with the differing
positions marked. Symbol names are shortened for reading.

```
     all six runs                                 run-01 only
 1   runStartup                                   runStartup
 2   startup_sequence()                           startup_sequence()
 3   allocator_traits::construct<worker0>         allocator_traits::construct<worker0>
 4   unique_ptr::~unique_ptr                      unique_ptr::~unique_ptr
 5   allocator_traits::construct<worker1>         allocator_traits::construct<worker1>
 6   unique_ptr::~unique_ptr                      unique_ptr::~unique_ptr
 7   allocator_traits::construct<worker2>         allocator_traits::construct<worker2>
 8   thread_proxy<worker1>                        thread_proxy<worker1>
 9 * unique_ptr::~unique_ptr                      c_fn_29
10 * c_fn_19                                      thread_proxy<worker0>
11 * thread_proxy<worker0>                        c_fn_17
12 * c_fn_17                                      unique_ptr::~unique_ptr
13 * engine::Pipeline::cppStage18() const         c_fn_19
14 * engine::Pipeline::cppStage11() const         engine::Pipeline::cppStage18() const
15 * c_fn_29                                      engine::Pipeline::cppStage11() const
16   thread_proxy<worker2>                        thread_proxy<worker2>
17   engine::Pipeline::cppStage22() const         engine::Pipeline::cppStage22() const
18   std::vector<std::thread>::__destroy_vector   std::vector<std::thread>::__destroy_vector
19   snprintf                                     snprintf
```

The first eight entries and the last four are identical, because that part of
startup is single-threaded and happens in the same order every time. Everything
between them is the race.

Read the right-hand column first. In that one launch the two C functions running
on workers got going before the main thread did, so `c_fn_29` and `c_fn_17` sit
high and the main-thread calls they race against are pushed down. A layout built
from that trace encodes one scheduling outcome as though it were the app's
behaviour.

The left-hand column is the consensus over six launches. The same functions are
spread through the sequence, interleaved with the main-thread work that reliably
runs in between, because that is where they landed on average. Neither column is
the correct order. The left one is the order that costs fewest page faults
across every launch that was observed, and that average is the thing worth
optimising.

Collect several runs. `collect-profiles.sh` takes a count for that reason.

## Page sizes

Android is moving to 16 KB pages, and a library aligned to 4 KB will not load on
a 16 KB device at all. NDK r28 and later align to 16 KB by default and older
ones do not, so the build sets the alignment explicitly for every variant, which
also keeps the three of them comparable.

`orderfiles.pageSize` in `gradle.properties` is both the alignment the linker is
given and the page size `verify.sh` counts with. Set it to 4096 when measuring
on an older device, because counting 16 KB pages on a 4 KB device would flatter
the result.

## The app

`scripts/gen_sources.py` generates it, deterministically, from seed 1337:

- 30 C functions and 30 C++ methods, declared in an order unrelated to the order
  they are called in
- 10% of them run during startup, interleaved across the two languages
- three of those six run on their own thread, so the scheduler decides how the
  launches interleave and no two profiles come out the same
- the other 90% run after the profile is written and can never enter the layout
- bodies are padded with volatile arithmetic so the text section spans several
  pages, because a demo that fits in one page cannot show a page-level effect

Regenerate with `python3 scripts/gen_sources.py`. Changing the seed or the
counts changes every symbol name, so the recorded profiles have to be collected
again.

## Build configurations

| variant | what it does |
|---|---|
| `release` | baseline, nothing applied |
| `releaseGenerateOrderFile` | instrumented, `-fprofile-generate` plus whichever temporal flag this NDK has, `ORDER_FILE=1` |
| `releaseConsumeOrderFile` | laid out, by whichever route this NDK supports |

The instrumented build writes its profile from `dump_profile()` at the end of
startup, into the app's external files directory so `adb pull` works without a
debuggable build, and puts a banner on screen when it succeeds, so a launch that
recorded nothing is obvious.

Verified on NDK 27.1.12297006 (clang 18) and NDK 30.0.16248370 (clang 21), with
AGP 8.13 and Gradle 9.3.1, on an arm64 emulator with 16 KB pages.
