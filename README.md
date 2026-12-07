# Startup time examples

Working examples of two build-time techniques for making a native app start
faster, each on iOS and on Android, and both of them again in a React Native
app. Every example is a small app plus the scripts that take it all the way: an
instrumented build, profiles recorded from real launches, a build that uses
them, and a check that the toolchain did what it was asked.

They exist because explaining this setup in prose takes longer than handing
someone a project that already does it.

## What is where

```
tti-bench/
  order-files/          lay out the functions startup runs next to each other
    ios/                ld64 and -order_file, with the Swift caveat
    android/            lld, and a toolchain that changed between NDK releases
    shared/             the layout checks, one for Mach-O and one for ELF
  pgo/                  profile-guided optimisation of the code itself
    ios/                one setting for two compilers, Swift and C
    android/            the NDK, and both instrumentation families
    shared/             the profile merge and the branch layout check
  react-native/         both techniques in an app made from the React Native
                        template, on the same code, inside a native module
  shared/               scripts both techniques use
    ios/                the launch loop and the Xcode project generator
    android/            the NDK lookup and the launch loop
```

The layout is technique first, platform second, all the way down. The React
Native example is the one exception. It holds both techniques in one app, each
with its own builds, so it sits beside them rather than under either.

Start with the README of a technique, which explains what it does and how the
two platforms differ, then go into the platform you care about. Each platform
README has its own commands, its own verify output, and the details that only
apply there.

## The shape every example shares

```bash
./scripts/build.sh --baseline        # the app with nothing applied
./scripts/build.sh --generate        # instrumented, writes a profile at launch
./scripts/collect-profiles.sh ...    # launch it a few times, keep the profiles
./scripts/merge-profiles.sh          # one profile out of all the launches
./scripts/generate-order-file.sh     # order files: the profile as a symbol list
./scripts/build.sh --consume         # order files: link with the layout
./scripts/build.sh --optimize        # PGO: compile with the profile
./scripts/verify.sh                  # check the result against the baseline
```

Only the collect step needs a simulator, an emulator or a device. Everything
else runs offline, which is why profiles can be recorded once per release and
reused by every build after that. The exact arguments differ per example and
are in its README.

Each example keeps the one artifact worth reviewing in git: the order file in
`order-files/*/config/order.txt`, and the merged IR profile in
`pgo/*/config/merged-ir.profdata`. The React Native example keeps both, per
platform, under `react-native/config/`. Raw recordings and build output are
ignored.

## What you need

- **iOS**: Xcode, an iOS simulator, and the `xcodeproj` Ruby gem if you want to
  regenerate a project (`gem install xcodeproj`).
- **Android**: the Android SDK with the NDK version each example pins in its
  `gradle.properties`, and an arm64 emulator or device.
- **React Native**: both of the above, plus Node 22.11 or newer and Ruby with
  Bundler. Its README has the two install commands.
- Python 3 for the generators and the checks.

## Shared scripts

Scripts that would otherwise be copied between examples are sourced from one
place. What both platforms of a technique need sits in that technique's
`shared/`, such as `pgo/shared/`, and what both techniques need on one platform
sits in the top-level `shared/`, split by platform. They are plumbing rather than technique, so each
example's own scripts are still the place to read what it does.

| script | used by | what it does |
|---|---|---|
| `shared/android/ndk-env.sh` | both Android examples | finds the pinned NDK and its LLVM tools |
| `shared/android/collect.sh` | both Android examples | installs the APK, launches it, pulls the profiles |
| `shared/ios/collect.sh` | both iOS examples | installs the app, launches it, copies the profiles out |
| `shared/ios/xcodeproj.rb` | both iOS examples | the common part of the generated Xcode project |
| `pgo/shared/merge.sh` | both PGO examples | merges the runs of one family into one profile |
| `pgo/shared/branch_layout.py` | both PGO examples | reads branch layout out of a disassembly |
| `order-files/shared/macho_layout.py` | the iOS order files example | judges where an order file put things in a Mach-O binary |
| `order-files/shared/elf_layout.py` | the Android order files example | the same judgement for an ELF library |

The React Native example has no checks of its own. It builds the same code
inside a native module and runs the scripts in this table on the result.
