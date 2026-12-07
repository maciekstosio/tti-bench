#pragma once
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// Writes the profile and says whether it did. Only the two recording builds
// have anything to write, and in every other build this returns false.
//
// directory is where the file goes when nothing else has named one. On the iOS
// simulator collect-profiles.sh names it through LLVM_PROFILE_FILE, pointing
// at a folder on the Mac, and then directory is not used.
bool startup_write_profile(const char *directory);

#ifdef __cplusplus
}
#endif
