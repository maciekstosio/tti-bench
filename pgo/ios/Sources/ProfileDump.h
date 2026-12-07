#pragma once
#import <Foundation/Foundation.h>

// Writes the profile if this is an instrumented build. Returns YES when a
// profile was written, NO otherwise (including in every other build).
BOOL pgo_write_profile(void);
