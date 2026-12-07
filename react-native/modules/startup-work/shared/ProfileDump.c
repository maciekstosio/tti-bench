#include "ProfileDump.h"

#include <stdio.h>
#include <stdlib.h>

// The one piece of code both techniques need inside the app, and the same on
// both platforms. The profile runtime keeps its counters in memory and writes
// them when the process exits. A mobile app is killed rather than exited, so
// the write has to be asked for, and the moment it is asked for is what
// defines startup.
//
// It has to live in the binary whose code is being recorded. On Android every
// library carries its own copy of the runtime and its own counters, so a call
// made from another library would write that library's profile instead.

#if STARTUP_GENERATE
int __llvm_profile_write_file(void);
void __llvm_profile_set_filename(const char *);
#endif

// Left out of the profile on purpose. This function is different code in a
// recording build than in every other one, so its recorded counters could
// never match, and the optimised build would warn about it on every compile.
__attribute__((no_profile_instrument_function))
bool startup_write_profile(const char *directory) {
#if STARTUP_GENERATE
    if (getenv("LLVM_PROFILE_FILE") == NULL) {
        char path[1024];
        snprintf(path, sizeof(path), "%s/startup.profraw", directory);
        __llvm_profile_set_filename(path);
    }
    return __llvm_profile_write_file() == 0;
#else
    (void) directory;
    return false;
#endif
}
