#import "ProfileDump.h"

#if PGO_GENERATE
extern int __llvm_profile_write_file(void);
extern void __llvm_profile_set_filename(const char *);
#endif

// Left out of the profile on purpose. This function is different code in the
// instrumented build than in every other one, so its recorded counters could
// never match, and the optimised build would warn about it on every compile.
__attribute__((no_profile_instrument_function))
BOOL pgo_write_profile(void) {
#if PGO_GENERATE
    // collect-profiles.sh sets LLVM_PROFILE_FILE to a path on the host. Without
    // it, for a launch from Xcode or the home screen, write into tmp instead.
    if (getenv("LLVM_PROFILE_FILE") == NULL) {
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"pgo-%p.profraw"];
        __llvm_profile_set_filename(path.UTF8String);
        NSLog(@"pgo: LLVM_PROFILE_FILE unset, writing to %@", path);
    }

    // Force-quitting an iOS app is not a reliable way to flush the counters,
    // so the write is asked for while the process is still running.
    int rc = __llvm_profile_write_file();
    NSLog(@"pgo: __llvm_profile_write_file() = %d", rc);
    return rc == 0;
#else
    return NO;
#endif
}
