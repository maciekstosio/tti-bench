# Order files and PGO in a React Native app

The four native examples show each technique on an app written for one platform.
This one shows both of them in a React Native app made from the stock 0.88
template, on iOS and on Android. The code being optimised is the same C, C++,
Objective-C and Swift, written by the same generators. Here it sits inside a
local Turbo Module that JavaScript calls while the app launches.

What an order file is and what PGO does is in
[the order files README](../order-files/README.md) and
[the PGO README](../pgo/README.md). This one covers what changes when the app is
a React Native one.

## What the two techniques can reach

Both work on code that your own build compiles and links. In a React Native app
that is less than it looks, because React Native's core and Hermes arrive as
binaries.

| | what this example changes | prebuilt, left as it was |
| --- | --- | --- |
| iOS | the app's main executable, `StartupRN.app/StartupRN` | `React.framework`, `ReactNativeDependencies.framework`, `hermesvm.framework` |
| Android | one library, `libstartupwork.so` | `libreactnative.so`, `libhermesvm.so`, `libjsi.so` and the rest of what React Native's AARs carry |

**On iOS the unit is the whole app.** Pods compiled from source are static
libraries, so the module is linked into the main executable together with the
app target and every other such pod. One order file lays all of it out. The
compiler flags still have to be given pod by pod.

**On Android the unit is one library.** A module with native code of its own
builds its own `.so`, and an order file or a profile applies to that file
alone. Every such library in an app needs its own flags, its own profile and
its own order file. The module itself is split three ways, and only one part
is within reach:

| part of the module | where it ends up | changed here |
| --- | --- | --- |
| the Kotlin class | DEX bytecode | no, that is what Baseline Profiles are for |
| the generated glue between JavaScript and the class | `libappmodules.so` | no |
| the JNI functions and the C and C++ behind them | `libstartupwork.so` | yes |

`libappmodules.so` is compiled from source as well, by a CMake project React
Native supplies. This example leaves it alone.

### The caveat: React Native's core and Hermes

The largest native code in the app stays as it was shipped. In this example's
arm64 APK `libreactnative.so` is 6.7 MB and `libhermesvm.so` is 2.6 MB, next
to 239 KB of `libstartupwork.so`. No flag in your project changes how those two
were compiled or laid out.

To profile or reorder them, your build has to compile them, and their build has
to be changed to take the flags. This example does neither. What follows comes
from reading React Native 0.88's build files, and none of it was run here.

**Android.** The package carries a Gradle build for this. Including it from
`android/settings.gradle`, as
[the guide to building from source](https://reactnative.dev/contributing/how-to-build-from-source)
describes, compiles `libreactnative.so` and `libhermesvm.so` on your machine.
Their CMake arguments are fixed in `ReactAndroid/build.gradle.kts` and
`ReactAndroid/hermes-engine/build.gradle.kts` inside the package, so adding
the flags means patching React Native. Each library also needs its own call
that writes its profile, for the reason given under
[Writing the profile](#writing-the-profile).

**iOS.** Running `pod install` with `RCT_USE_PREBUILT_RNCORE=0` and
`RCT_USE_RN_DEP=0` compiles the core and its dependencies as pods. They then
become part of the main executable, where the order file already applies, and
`PROFILED_PODS` can list them. Hermes is different.
`RCT_BUILD_HERMES_FROM_SOURCE=true` builds it with CMake scripts of its own, in
`sdks/hermes-engine/utils`, and the result is still a separate framework that
no Podfile setting reaches.

## Run it

Install the dependencies once.

```bash
npm install
bundle install && (cd ios && bundle exec pod install)    # iOS only
```

Each technique then has its own round, the same two rounds the native examples
have. They are shown for iOS. For Android, write `android` instead of `ios` and
give the emulator's serial instead of the simulator's UDID.

```bash
./scripts/build.sh ios --baseline                      # the app with nothing applied
```

Order file:

```bash
./scripts/build.sh ios --order-file-generate           # instrumented build
./scripts/collect-profiles.sh ios order-file <udid> 6  # six launches
./scripts/generate-order-file.sh ios                   # the recordings as a list of symbols
./scripts/build.sh ios --order-file-consume            # link with the order file
```

PGO:

```bash
./scripts/build.sh ios --pgo-generate                  # instrumented build
./scripts/collect-profiles.sh ios pgo <udid> 5         # five launches
./scripts/merge-profiles.sh ios                        # one merged profile
./scripts/build.sh ios --pgo-optimize                  # built against the profile
```

And the check, which looks at whichever of the two is there:

```bash
./scripts/verify.sh ios
```

Only the collect steps need a simulator or an emulator. The order file and the
merged profile of both platforms are committed under `config/`, so the
baseline, `--order-file-consume`, `--pgo-optimize` and `verify.sh` work on
their own.

The two rounds are kept apart on purpose, so that each can be followed without
the other. They could share a recording. What `--order-file-generate` records
is an ordinary PGO profile with timestamps added, and the same file would feed
both.

## What verify.sh checks

It reads the artifacts the builds leave behind and never builds or runs
anything. The checks are the ones the native examples run, taken from
`order-files/shared` and `pgo/shared`.

On iOS, trimmed:

```
== order file
PASS: the linker placed every order file entry it was given
PASS: all 55 startup functions sit on the first 4 page(s), within 52.6 KB of the start of __text
NOTE: 1 symbol(s) the order file does not name sit inside the ordered block and moved with it:
   _$s11StartupWork05SwiftB0C11swiftStep00yyFZ
PASS: the other 788 symbols keep their baseline relative order

startup functions BEFORE: 55 functions across 10 distinct 16 KB page(s), 291.2 KB first to last
startup functions AFTER:  55 functions across 4 distinct 16 KB page(s), 45.8 KB first to last

PASS: the 6 recorded launches hold 5 different startup orders, so
      the layout is a consensus rather than a copy of one lucky launch

== PGO
---- C
12 of 12 functions had the rare branch sunk below the common one
PASS: the profile moved the rare branch out of the common path
---- Swift
12 of 12 functions had the rare branch sunk below the common one
PASS: the profile moved the rare branch out of the common path

__text: 376788 bytes baseline, 102668 bytes profiled, -274120
```

On Android, trimmed:

```
== order file
NOTE: lld named 2 entries it could not place:
PASS: all 34 startup functions sit on the first 3 page(s) of text, within 29.4 KB of its start

startup functions BEFORE: 34 functions across 8 distinct 16 KB page(s), 196.3 KB first to last
startup functions AFTER:  34 functions across 3 distinct 16 KB page(s), 29.4 KB first to last

PASS: the other 117 symbols keep their baseline relative order

== PGO
12 of 12 functions had the rare branch sunk below the common one
PASS: the profile moved the rare branch out of the common path

.text: 217236 bytes baseline, 216692 bytes profiled, -544
```

The startup set is larger than in the native examples, because the module runs
both workloads at launch and its own entry points count too. The iOS order file
starts with `+[StartupWork moduleName]` and `-[StartupWork getTurboModule:]`,
which is React Native setting the module up when JavaScript first asks for it.

The two entries lld cannot place on Android are the same two as in the native
example, and they are expected for the same reason. The iOS note is explained
under [Swift](#swift) below.

## Writing the profile

Both recording builds need the app to write its profile, and the code that does
it is the same for both. What differs between an order file recording and a PGO
one is decided by the compiler flags. The app only says "write what you have".

So the module has one method for it, `writeProfile()`, and one implementation,
`modules/startup-work/shared/ProfileDump.c`, compiled into the iOS pod and into
the Android library alike:

```c
if (getenv("LLVM_PROFILE_FILE") == NULL) {
    snprintf(path, sizeof(path), "%s/startup.profraw", directory);
    __llvm_profile_set_filename(path);
}
return __llvm_profile_write_file() == 0;
```

The call has to be made, because the profile runtime writes its counters when
the process exits, and a mobile app is killed rather than exited.

It also has to live in the binary whose code is being recorded. On Android
every library carries its own copy of the runtime and its own counters, so a
call made from another library would write that library's profile instead.

Where the app makes the call is what defines startup. `index.js` runs the
module's launch work before the first screen exists, which is where a real
module's launch cost sits too. `App.tsx` calls `writeProfile()` from an effect
after the first render, and only then lets the module run the rest of its code,
so none of that can count as startup. The banner at the top of the app says
whether a profile was written.

Every method of the module returns a value, and that is deliberate. A Turbo
Module method that returns `void` is dispatched to another thread and returns
at once, so the profile could be written while the startup work was still
running.

## iOS: where the flags go

Everything this example adds to the iOS build is in `ios/Podfile`, in one
function called from `post_install`.

**One setting instead of build configurations.** The native iOS examples add a
build configuration per mode. In a React Native app every extra configuration
also has to be declared in the Podfile, so that CocoaPods knows whether to
build the pods as debug or as release under it. A build setting needs none of
that. `STARTUP_MODE` is passed on the `xcodebuild` command line, which reaches
every target at once, and each target picks its own flags for that mode:

```
OTHER_CFLAGS = $(inherited) $(STARTUP_CFLAGS_$(STARTUP_MODE))
STARTUP_CFLAGS_orderfile_generate = -fprofile-generate -ftemporal-profile
STARTUP_CFLAGS_pgo_generate = -fprofile-generate
STARTUP_CFLAGS_pgo_optimize = -fprofile-use=$(PODS_ROOT)/../../config/ios/merged.profdata
```

A mode a target has no flags for expands to nothing, so the stock Release build
is untouched.

**Compiler flags on the pods, linker flags on the app.** The code is compiled
in the pod's target, so that is where the instrumentation and the profile go.
Pods are static libraries, though, which means the only link is the app's, and
the profile runtime and the order file belong there. `PROFILED_PODS` at the top
of the Podfile lists the pods that get the compiler flags. List your own native
modules there.

**C++ needs telling separately.** React Native gives every pod its own
`OTHER_CPLUSPLUSFLAGS`, so C++ files stop following `OTHER_CFLAGS`. Leave that
out and the C++ half of a module is silently built without the profile.

**The profile is not an input Xcode knows about.** After merging again, an
incremental build would keep the old optimisation decisions, so `build.sh`
deletes the module's own object files before every build. The order file needs
no such help. Xcode links again whenever it changes.

`pod install` in React Native 0.88 prints a notice that the project is moving
away from CocoaPods. When that happens these settings will need a new home. The
flags will stay what they are.

### Swift

A Turbo Module's class has to be Objective-C++, so Swift cannot be the module
itself. It can be everything behind it. `StartupWork.mm` calls Swift through
`StartupWork-Swift.h`, the header Swift generates, which is named after the pod
because inside a pod that is the Swift module's name.

A pod that contains Swift gets an umbrella header, and Swift reads that header
as plain Objective-C. A C++ header in it, or the module's own header with the
generated spec in it, will not compile there. The podspec therefore makes one
header public, the C one Swift really needs, and keeps the rest inside the pod.

The note in the iOS output comes from Swift as well. The thirty generated Swift
functions have identical bodies, so the compiler keeps one body and turns the
other twenty-nine names into jumps to it. Three of those names are in the order
file, and the linker moved the body they jump to along with them. It is one
function that was never listed and still ended up at the front, which is what
you would want.

## Android: where the flags go

The module is an ordinary Gradle library with its own `CMakeLists.txt`, in
`modules/startup-work/android`, and it builds its own `libstartupwork.so`. The
CMake logic is the one from the native examples.

**A Gradle property instead of a build type.** A build type added to the app
does not exist in the libraries the app depends on. With `matchingFallbacks`
they are built as release, and they never learn which build was asked for. A
Gradle property reaches every project in the build, so the mode travels as one:

```bash
./gradlew app:assembleRelease -Pstartup.mode=pgo_generate
```

`build.gradle` in the module reads it and hands it to CMake, together with the
paths of the profile and the order file.

**The profile and the order file are declared as inputs.** Ninja only rebuilds
for files CMake told it about, and a path inside a compiler or linker flag is
not one of them. `CMakeLists.txt` declares both, so merging the profiles again
or regenerating the order file rebuilds the library.

**Only the order file route.** The native Android example also shows lld
building the layout straight from the profile, which needs NDK r30. The
template pins r27.1, so this example takes the route that works on every NDK.
[The native README](../order-files/android/README.md) covers the other one.

## What PGO did to the code nobody ran

On iOS the text of the whole app shrank by 274 KB under PGO, which is not what
the branch check is about and deserves its own explanation.

The profile was recorded up to the first screen. Most of the module had not run
by then, so the profile holds zero for it, and the compiler treats code with a
zero count as cold and optimises it for size instead of speed. On arm64 that
includes outlining, where repeated instruction sequences are replaced by calls
to one shared copy. `c_fn_00` went from 3148 bytes to 36, and the number of
outlined helpers in the binary went from 2 to 17.

Two things keep that number from meaning much elsewhere. The demo's functions
are padded with near-identical arithmetic, which is the best case outlining can
get, so a real module will save far less. And the judgement behind it is only
as good as the profile. Here everything outside startup really is unused. In an
app, a profile recorded only at launch tells the compiler the same thing about
every screen the user opens later, and it will slow those down to save space.
[The PGO README](../pgo/README.md) shows how to record more than one scenario
and weight them.

On Android the same build changed the size by half a kilobyte. The NDK's clang
outlined nothing in it, and `c_fn_00` is as large as it was.

## The PGO profile and the folder it was recorded in

An order file is a list of symbol names and works wherever the code is built.
A PGO profile is less portable than it looks.

Clang records a function that is local to its file under the full path of that
file. Every static function is local, and so is every Objective-C method:

```
/Users/you/app/modules/startup-work/ios/generated/ObjcWorker.m;-[ObjcWorker objcStep09]
```

Build the same code from a checkout in another folder and that name matches
nothing. The function is compiled as if it had never been profiled, and the
compiler does not mention it. The branch check would still pass, because the
functions it reads have global names. It also writes the folder of whoever
recorded the profile into a file you may commit.

So both builds pass `-mllvm -static-func-full-module-prefix=false` to Clang
and `-Xllvm -static-func-full-module-prefix=false` to Swift, which record the
file's name alone:

```
ObjcWorker.m;-[ObjcWorker objcStep09]
```

It has to be given both when the profile is recorded and when it is read, or
the names disagree again. It is an option of the LLVM backend with no promise
of staying put, so check the committed profile for paths after a toolchain
update (`strings config/ios/merged.profdata | grep /`). Two files with the same
name in different folders would now collide, which this example does not have.

## What this example adds to the template

| path | what it is |
| --- | --- |
| `modules/startup-work/` | the Turbo Module: the spec, the podspec, the Gradle library and the native code |
| `modules/startup-work/shared/` | the call that writes the profile, one file for both platforms |
| `modules/startup-work/ios/generated/`, `.../cpp/generated/` | the code of the native examples, written by `scripts/gen-sources.sh` |
| `ios/Podfile` | the per-mode build settings, in `apply_startup_modes` |
| `index.js`, `App.tsx` | the calls into the module, and the banner |
| `scripts/` | the two rounds, one script per step |
| `config/` | the order file and the merged profile, per platform |

Everything else is the stock template with the app renamed. Its one unit test
is gone, because Jest cannot load a native module.

## What you need

- Node 22.11 or newer, which React Native 0.88 requires. `build.sh` checks.
- For iOS: Xcode, a simulator, and Ruby with Bundler for CocoaPods.
- For Android: the Android SDK with NDK 27.1.12297006 and CMake 3.22.1, and an
  arm64 emulator or device.
- Python 3 for the checks.

Verified with React Native 0.88.1 on Xcode 26.6 with an iOS 26.5 simulator, and
on an arm64 Android emulator with 16 KB pages.
