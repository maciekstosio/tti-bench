# PGO on Android

The PGO example for the native code of an Android app. What PGO does, the two
instrumentation families, and how to merge and weight profiles are in
[the PGO README](../README.md). This one covers what is specific to Android.

## Run it

```bash
./scripts/build.sh --baseline
./scripts/build.sh --generate --family ir      # instrumented build
./scripts/collect-profiles.sh <serial> 5 --family ir
./scripts/merge-profiles.sh --family ir
./scripts/build.sh --optimize --family ir      # built against the profile
./scripts/verify.sh --family ir
```

Swap `ir` for `frontend` everywhere to use the other family. Only the collect
step needs a device or emulator. With the committed
`config/merged-ir.profdata`, the first, fifth and sixth step work on their own.

## Choosing the family

```
          record                       use
ir        -fprofile-generate           -fprofile-use=<file>
frontend  -fprofile-instr-generate     -fprofile-instr-use=<file>
```

The family is a Gradle property, `pgo.family`, passed to CMake as
`PGO_FAMILY`, so one value decides the flags for the whole library (see
`app/src/main/cpp/CMakeLists.txt`). `build.sh --family frontend` overrides it
for one build, and `pgo.family` in `gradle.properties` sets the default.

These flags have been stable for years, so unlike the order files example
nothing here depends on which NDK is pinned. `scripts/families.sh` builds the
workload with every combination of use flag and profile, and shows what happens
when the two families are crossed.

## Writing the profile

An Android app is killed rather than exited, so nothing registered with
`atexit` runs and the counters are never written on their own. `jni.cpp` calls
`__llvm_profile_write_file()` once the workload has run, into the app's
external files directory, where `adb pull` can reach it without a debuggable
build.

## What verify.sh prints

```
PASS: the profile was produced by the family this build asked for
12 of 12 functions had the rare branch sunk below the common one
PASS: the profile moved the rare branch out of the common path

.text: 9124 bytes baseline, 9124 bytes profiled, +0
```

Here the profile rearranged the code inside the functions without changing
their total size.

## Regenerating

`scripts/gen_sources.py` writes the workload in `app/src/main/cpp`.
