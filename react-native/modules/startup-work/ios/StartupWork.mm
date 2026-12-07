#import "StartupWork.h"
#import "ProfileDump.h"
#import "Startup.h"
#import "Workload.h"
#import "StartupWork-Swift.h"

// The Turbo Module itself is only a doorway. Everything it calls is the code
// under ios/generated, which is the same C, C++, Objective-C and Swift the
// native iOS examples are built from.
@implementation StartupWork

- (NSNumber *)runStartup {
    startup_sequence();
    return @YES;
}

- (NSNumber *)runWorkload:(double)iterations {
    // Both halves of the workload, so the counters of both compilers end up in
    // the same profile.
    long total = pgo_run_workload((int)iterations);
    total += [SwiftWorkload runWithIterations:(int32_t)iterations];
    return @(total);
}

- (NSNumber *)writeProfile {
    // The folder is only a fallback, for a launch from Xcode or the home
    // screen. collect-profiles.sh names the file itself.
    return @(startup_write_profile(NSTemporaryDirectory().UTF8String));
}

- (NSNumber *)runRest {
    post_dump_sequence();
    return @YES;
}

- (std::shared_ptr<facebook::react::TurboModule>)getTurboModule:
    (const facebook::react::ObjCTurboModule::InitParams &)params {
    return std::make_shared<facebook::react::NativeStartupWorkSpecJSI>(params);
}

+ (NSString *)moduleName {
    return @"StartupWork";
}

@end
