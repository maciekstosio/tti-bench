# Order files on iOS

Twenty-five functions run during this app's startup. Before reordering they
were scattered across 10 pages of the binary, after reordering they sit on 3.
This example is the whole path to that result on iOS: an instrumented build,
profiles collected from real launches, an order file, and a check that the
linker did what it was told.

What an order file is and how the two platforms differ is in
[the order files README](../README.md). This one covers iOS.

## Run it

```bash
./scripts/build.sh --generate                  # instrumented build
./scripts/collect-profiles.sh <udid> 6         # six launches, profiles into config/
./scripts/build.sh --baseline                  # needed before the next step
./scripts/generate-order-file.sh --binary build/Release/OrderFilesIOS.app/OrderFilesIOS \
    config/profiles/*.profraw > config/order.txt
./scripts/build.sh --consume                   # link with the order file
./scripts/verify.sh                            # assert and measure
```

Only the second step needs a simulator. Everything else is offline, which is why
profiles can be recorded once per release and reused by every build after that.

## What verify.sh checks

It reads the artifacts the commands above leave behind and never builds or runs
anything itself.

```
PASS: ld64 placed all 25 order file entries (-order_file_statistics silent)
PASS: all 25 startup functions sit on the first 3 page(s), within 32.5 KB of the start of __text
PASS: the other 122 symbols keep their baseline relative order
PASS: the 6 profiles hold 5 different startup orders, so the
      layout is a consensus rather than a copy of one lucky launch

startup functions BEFORE: 25 functions across 10 distinct 16 KB page(s), 280.2 KB first to last
startup functions AFTER:  25 functions across 3 distinct 16 KB page(s), 28.7 KB first to last
```

The first check is the linker's own verdict. The second proves the startup
functions really were moved together, to the start of the text section,
rather than merely matched by name. The third
shows that everything outside the order file kept its place, which is also what
demonstrates that functions running after the profile is written never move.

## The Swift caveat

Swift needs one more step than the other three languages, and the reason is
worth knowing before you copy this setup into a real app.

An order file matches functions by name, and the names come from a build that
is not the one being linked. For C, C++ and Objective-C that is fine, because
identical functions are deduplicated by `ld64`, which folds them to a single
address and keeps every name as an alias. Nothing is lost.

Swift deduplicates earlier, in an LLVM IR pass inside the compiler, and the
surviving function is renamed. Instrumentation then makes the two builds
disagree, because every function gets its own profile counter, identical bodies
stop being identical, and the merge that happens in the shipping build does not
happen in the instrumented one. The profile ends up naming functions the
shipping binary does not contain. `ld64` ignores those entries in silence, so
the order file looks fine and quietly does less than it claims.

`generate-order-file.sh` resolves it with the demangler. A Swift specialisation
demangles to `<variant> of <function>`, so the function it stands for can be
read out of the description and looked up in the binary:

```
$s…swiftStep18yyFZTf4d_n    function signature specialization <Arg[0] = Dead> of static SwiftWork.swiftStep18() -> ()
$s…swiftStep25yyFZTf4d_nTm  merged function signature specialization <Arg[0] = Dead> of static SwiftWork.swiftStep25() -> ()
$s…swiftStep18yyFZ          static SwiftWork.swiftStep18() -> ()
```

The script prefers an exact name match and only falls back to this when the
recorded name is absent, and then only when the demangled function maps to one
address in the binary. Ambiguous and absent entries are skipped and counted:

```
resolved: 22 by name, 3 by demangled function, skipped: 0 ambiguous, 0 absent from the binary
```

This is why the generator needs `--binary`. It has to see what the shipping
build actually contains.

Two smaller Swift details show up in the same place. Each `@objc` function
contributes two symbols, the thunk and the body, and both belong in the order
file, since a call from Objective-C goes through one into the other. And the
module name is part of every Swift symbol, so the instrumented and shipping
builds have to agree on `PRODUCT_MODULE_NAME` or nothing matches at all.

## Local functions

The profile and the linker also disagree on how to spell a `static` function,
or one in an anonymous namespace. The profile writes it as
`<source file>;<function>`, so that two files can each have a helper of the
same name, and `ld64` wants `<object file>:<symbol>` for the same purpose.
`demangle.py` turns `CModule.c;helper` into `CModule.o:_helper` and counts
those entries separately in its statistics. The demo app has no local functions,
so none appear in `config/order.txt`, but a real app has plenty, and without
this step every one of them would be reported as absent and left out.

## Merging profiles into a consensus layout

Part of the startup path runs on a concurrent queue, so every launch interleaves
differently, and the order file built from one launch is not the order file
built from several merged together. Here are both, from the same app, with the
differing positions marked. Symbol names are shortened for reading.

```
    all six runs                          run-01 only
 1   main                                  main
 2   -[AppDelegate didFinishLaunching…]    -[AppDelegate didFinishLaunching…]
 3   startup_sequence                      startup_sequence
 4 * c_fn_29                               block_invoke
 5 * -[ObjcWorker objcStep10:]             block_invoke_2
 6 * block_invoke                          block_invoke_3
 7 * block_invoke_2                        block_invoke_4
 8 * Pipeline::cppStage18                  SwiftWork.swiftStep18 (thunk)
 9 * block_invoke_3                        SwiftWork.swiftStep18
10 * block_invoke_4                        -[ObjcWorker objcStep26:withFlag:]
11 * SwiftWork.swiftStep18 (thunk)         Pipeline::cppStage18
12 * SwiftWork.swiftStep18                 c_fn_17
13 * -[ObjcWorker objcStep26:withFlag:]    c_fn_29
14 * c_fn_17                               -[ObjcWorker objcStep10:]
15   SwiftWork.swiftStep05 (thunk)         SwiftWork.swiftStep05 (thunk)
16   SwiftWork.swiftStep05                 SwiftWork.swiftStep05
17   Pipeline::cppStage11                  Pipeline::cppStage11
18   c_fn_19                               c_fn_19
19   Pipeline::cppStage22                  Pipeline::cppStage22
20   -[ObjcWorker objcStep24]              -[ObjcWorker objcStep24]
21   SwiftWork.swiftStep23 (thunk)         SwiftWork.swiftStep23 (thunk)
22   SwiftWork.swiftStep23                 SwiftWork.swiftStep23
23   -[AppDelegate setWindow:]             -[AppDelegate setWindow:]
24   -[AppDelegate window]                 -[AppDelegate window]
25   order_file_dump_profile               order_file_dump_profile
```

The first three entries and the last eleven are identical, because that part of
startup is single-threaded and happens in the same order every time. Everything
between them is the race.

Read the right-hand column first. In that one launch all four dispatched blocks
happened before the main thread got going, so they sit together at positions 4
to 7 and everything they race against is pushed down. An order file built from
that trace encodes one scheduling outcome as though it were the app's behaviour.

The left-hand column is the consensus over six launches. The same four thunks
are spread through the sequence, interleaved with the main-thread functions that
reliably run in between, because that is where they landed on average. Neither
column is the correct order. The left one is the order that costs fewest page
faults across every launch that was observed, and that average is the thing
worth optimising.

Collect several runs. `collect-profiles.sh` takes a count for that reason.

## The app

`scripts/gen_sources.py` generates it, deterministically, from seed 1337:

- 30 C functions, 30 C++ methods and 30 Objective-C methods, declared in an
  order unrelated to the order they are called in
- 10% of them run during startup, interleaved across the three languages
- three of those nine run on a concurrent queue, so the scheduler decides how
  the launches interleave and no two profiles come out the same
- the other 90% run after the profile is written and can never enter the order
  file
- bodies are padded with volatile arithmetic so the text segment spans about 17
  pages, because a demo that fits in one page cannot show a page-level effect

Regenerate with `python3 scripts/gen_sources.py` and
`ruby scripts/gen_project.rb`. Changing the seed or the counts changes every
symbol name, so the recorded profiles have to be collected again.

## Build configurations

| configuration | flags |
|---|---|
| `Release` | baseline |
| `ReleaseGenerateOrderFile` | `OTHER_CFLAGS = -fprofile-generate -ftemporal-profile`, `OTHER_LDFLAGS = -fprofile-generate`, `ORDER_FILE=1` |
| `ReleaseConsumeOrderFile` | `OTHER_LDFLAGS = -Wl,-order_file,$(SRCROOT)/config/order.txt -Wl,-order_file_statistics` |

The instrumented build writes its profile from `order_file_dump_profile()` at
the end of startup and puts a banner on screen when it succeeds, so a launch
that recorded nothing is obvious.

Verified on Xcode 26.6 with Apple clang 21, iPhone 17 Pro simulator, iOS 26.5,
arm64.
