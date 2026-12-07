# Profile-guided optimisation

Compiling a function means making a long series of guesses: which side of a
branch is usually taken, which call is worth inlining, which values deserve the
registers. Profile-guided optimisation, or PGO, replaces those guesses with a
recording of how the app actually behaved. An instrumented build counts what
runs, the app writes the counts, and the next build is compiled with them.

PGO leaves the amount of work the app does alone and improves the machine code
that does it. It reaches only code that is compiled with the profile, so
anything that arrives as a prebuilt binary stays as it was.

## The example app

Both examples run the same small workload at launch, write the profile and
show on screen whether they did. The workload is twelve functions that each
test a condition true on about one call in a thousand, with the rare branch
written first and given a lot of code:

```c
if (x % 1000 == 7) {
    ... forty lines ...
    pgo_cold_marker(v);    /* the rare branch, written first */
    return v;
}
pgo_hot_marker(x);         /* the common path */
```

Reading the source, the compiler has no reason to think either side is more
likely, so the rare block stays where it was written, in the straight line the
common path runs through. With the profile it knows better and moves the rare
block out of the way. That is a change you can see in a disassembly, which is
what `verify.sh` looks for.

```
--baseline     the app with nothing applied, for comparison
--generate     instrumented, writes a profile after the workload
collect        several launches, one profile each
merge          one profile out of all the launches
--optimize     compiled with the merged profile
verify         where the rare branch ended up, before and after
```

## Two families of instrumentation

The compiler can insert its counters in two places, and the pair of flags picks
which. Clang and Swift spell them differently.

```
                 record                             use
Clang  ir        -fprofile-generate                 -fprofile-use=<file>
       frontend  -fprofile-instr-generate           -fprofile-instr-use=<file>
Swift  ir        -Xfrontend -ir-profile-generate    -Xfrontend -ir-profile-use=<file>
       frontend  -profile-generate                  -profile-use=<file>
```

Every script takes `--family ir` or `--family frontend`, and the value has to
be the same at every step. Use one family for the whole app. All the code in a
process writes its counters into one file, and the header of that file names a
single family for all of them, so code instrumented with the other family is
read the wrong way and its counters are thrown away.

## Committed profiles

Each example commits its merged IR profile, `config/merged-ir.profdata`, as a
reference. With it, the baseline, optimised and verify steps for `--family ir`
run straight after cloning, with no simulator or device. A profile for
`--family frontend` is yours to record.

## Merging and weighting profiles

`merge-profiles.sh` merges every run in `config/raw-<family>`, all recorded
with the same family, with equal weight. It refuses a profile from the other
family, because llvm-profdata would merge the two without complaint. Equal
weight is right when every run recorded the same thing. A real app is more than
its launch, though, and once you record several scenarios (a launch, a feed you
scroll, a checkout) they deserve different weights.

Counters simply add up when profiles are merged, so a scenario that runs for a
minute contributes far more of them than one that takes two seconds, and the
compiler ends up optimising for whatever ran longest. `--weighted-input`
multiplies a profile's counters before they are added, which is how you say
which scenario matters more.

Every profile in these commands has to come from the same family, here IR.
Unlike `merge-profiles.sh`, llvm-profdata will not check that for you. Use the
llvm-profdata of the platform's toolchain: `xcrun llvm-profdata` on iOS, and
`$NDKBIN/llvm-profdata` on Android (`shared/android/ndk-env.sh` sets `$NDKBIN`).

```bash
# Merge the runs of each scenario on its own first.
llvm-profdata merge -o config/launch.profdata config/raw-ir-launch/*.profraw
llvm-profdata merge -o config/feed.profdata   config/raw-ir-feed/*.profraw

# Then combine the scenarios, each scaled by its weight.
llvm-profdata merge -o config/merged-ir.profdata \
    --weighted-input=20,config/launch.profdata \
    --weighted-input=1,config/feed.profdata
```

Choosing the weights is a product decision more than a compiler one.

## What verify.sh checks

It reads what the commands above leave behind and never builds or runs anything
itself.

- The merged profile was recorded with the family the build asked for.
- In every generated function, the rare branch sits after the common path in
  the optimised build, where it sat before it in the baseline. Moving it into a
  separate `<name>.cold.N` function counts too.
- How the size of the machine code changed, because inlining and layout both
  move code around. A profiled build can come out larger than the baseline,
  smaller, or the same size with its code rearranged inside.

It does not measure time. Whether the app got faster is a measurement on a
device.

## The two platforms

| | iOS | Android |
|---|---|---|
| compilers | Clang and Swift, both instrumented | Clang |
| choosing the family | one Xcode setting, `PGO_FAMILY`, sets both compilers | one Gradle property, `pgo.family`, passed to CMake |
| writing the profile | the app calls `__llvm_profile_write_file()` | the app calls it too, because Android kills apps rather than letting them exit |
| details | [ios/README.md](ios/README.md) | [android/README.md](android/README.md) |
