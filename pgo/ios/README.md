# PGO on iOS

The PGO example for an app written in Swift and C. What PGO does, the two
instrumentation families, and how to merge and weight profiles are in
[the PGO README](../README.md). This one covers what is specific to iOS.

## Run it

```bash
./scripts/build.sh --baseline
./scripts/build.sh --generate --family ir      # instrumented build
./scripts/collect-profiles.sh <udid> 5 --family ir
./scripts/merge-profiles.sh --family ir
./scripts/build.sh --optimize --family ir      # built against the profile
./scripts/verify.sh --family ir
```

Swap `ir` for `frontend` everywhere to use the other family. Only the collect
step needs a simulator (or a device, with `--device`). With the committed
`config/merged-ir.profdata`, the first, fifth and sixth step work on their own.

## Two compilers, one setting

An iOS app is compiled by Clang and by Swift, and both have to be instrumented
with the same family, because their code runs in one process and writes its
counters into one file. So the project has a single build setting,
`PGO_FAMILY`, and derives the flags for both compilers from it (see
`scripts/gen_project.rb`):

```
OTHER_CFLAGS      = $(inherited) $(PGO_CFLAGS_$(PGO_FAMILY))
OTHER_SWIFT_FLAGS = $(inherited) $(PGO_SWIFT_FLAGS_$(PGO_FAMILY))
OTHER_LDFLAGS     = $(inherited) $(PGO_CFLAGS_$(PGO_FAMILY))     instrumented build only
```

Xcode expands the inner reference first, so with `PGO_FAMILY=frontend` the
first line becomes `$(PGO_CFLAGS_frontend)`, which is
`-fprofile-instr-generate`. `build.sh --family frontend` passes
`PGO_FAMILY=frontend` to `xcodebuild`, and both halves of the app follow.

Instrument the two languages differently and Clang reads its own counters the
way the file's header says, finds they do not match its code and discards
them, with nothing but a compiler warning to show for it.

## Writing the profile

Force-quitting an iOS app is not a reliable way to flush the counters, so the
app calls `__llvm_profile_write_file()` itself once the workload has run (see
`Sources/ProfileDump.m`). `collect-profiles.sh` launches it with
`LLVM_PROFILE_FILE` pointing at a file on the host, which a simulator app can
write to directly. On a device the profile is copied out of the app container
after each launch.

## What verify.sh prints

The layout check runs twice, once for the C half of the workload and once for
the Swift half, because both compilers have to have picked the profile up.

```
PASS: the profile was produced by the family this build asked for

---- C
12 of 12 functions had the rare branch sunk below the common one
  12 of them had it moved out into a separate <name>.cold.N function
PASS: the profile moved the rare branch out of the common path

---- Swift
12 of 12 functions had the rare branch sunk below the common one
PASS: the profile moved the rare branch out of the common path

__text: 18756 bytes baseline, 18888 bytes profiled, +132
```

In a Mach-O executable the machine code lives in the `__TEXT,__text` section,
which is what the last line compares.

## Regenerating

`scripts/gen_sources.py` writes the C and Swift workload, and
`scripts/gen_project.rb` (needs the `xcodeproj` gem) writes the Xcode project
on top of `shared/ios/xcodeproj.rb`.
