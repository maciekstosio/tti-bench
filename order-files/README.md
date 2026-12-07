# Order files

An order file tells the linker in which order to place functions in the
binary. Left alone, the linker places them roughly in the order the object
files and their functions arrive, which has nothing to do with when they run.
The functions a launch needs end up scattered across many pages, and every
page touched for the first time costs a page fault.

Put the startup functions next to each other and the same launch touches far
fewer pages. Both examples here show it with numbers: on iOS twenty-five
startup functions go from 10 pages to 3, on Android seventeen go from 7 pages
to 2.

## How the order is found

Guessing the order by hand does not survive the first refactor, so it is
recorded. An instrumented build with temporal profiling notes when each
function runs for the first time, and the app writes that record at the end of
startup. Launching it several times and merging the recordings gives a
consensus order, which matters because any startup with more than one thread
interleaves differently on every launch. The merged profile is then turned
into the order file, or handed to the linker directly where it can read one.

```
--baseline     the app with nothing applied, for comparison
--generate     instrumented, writes a temporal profile at the end of startup
collect        several launches, one profile each
merge          one consensus out of all the launches
order file     the profile as a list of symbols, committed to git
--consume      linked with that list
verify         how many pages the startup functions span, before and after
```

The order file is the one artifact kept in git. It is readable, it diffs
cleanly between releases, and it needs re-recording when the code changes.
Where the linker can read the merged profile itself, which is Android with a
recent NDK, the order file step disappears.

## The two platforms

| | iOS | Android |
|---|---|---|
| linker | ld64, `-order_file` | lld, `--symbol-ordering-file`, or the profile itself through `--bp-startup-sort` |
| what is laid out | the app executable | the app's native library |
| the catch | Swift renames functions it merges, so their names in the profile can be missing from the shipping binary | the flags moved between LLVM releases, so what works depends on the pinned NDK |
| details | [ios/README.md](ios/README.md) | [android/README.md](android/README.md) |
