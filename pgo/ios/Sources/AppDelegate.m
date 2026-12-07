#import "AppDelegate.h"
#import "ProfileDump.h"
#import "Workload.h"
#import "PgoIOS-Swift.h"

static const int kIterations = 200000;

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application
    didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {

    // Both halves of the workload, so both compilers' counters end up in the
    // same profile.
    CFAbsoluteTime started = CFAbsoluteTimeGetCurrent();
    long total = pgo_run_workload(kIterations);
    total += [SwiftWorkload runWithIterations:kIterations];
    long millis = (long) ((CFAbsoluteTimeGetCurrent() - started) * 1000);

    BOOL written = pgo_write_profile();
    NSLog(@"pgo: workload took %ld ms (total %ld), profile written: %d", millis, total, written);

    UILabel *label = [UILabel new];
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    label.font = [UIFont monospacedSystemFontOfSize:17 weight:UIFontWeightSemibold];
    label.textColor = UIColor.whiteColor;
    label.text = [NSString stringWithFormat:@"%@\nworkload: %ld ms",
                  written ? @"PROFILE WRITTEN" : @"no profile (not an instrumented build)",
                  millis];
    label.backgroundColor = written
        ? [UIColor colorWithRed:0.10 green:0.55 blue:0.25 alpha:1]
        : [UIColor colorWithRed:0.27 green:0.27 blue:0.35 alpha:1];

    UIViewController *root = [UIViewController new];
    root.view = label;
    self.rootViewController = root;
    return YES;
}

@end

// iOS 27 stops apps built with its SDK that still have no scene lifecycle, so
// the window is created here. The app delegate prepares the root view
// controller during launch, which keeps the startup work where it was.
@interface SceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation SceneDelegate

- (void)scene:(UIScene *)scene
    willConnectToSession:(UISceneSession *)session
                 options:(UISceneConnectionOptions *)connectionOptions {
    AppDelegate *app = (AppDelegate *)UIApplication.sharedApplication.delegate;
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = app.rootViewController;
    [self.window makeKeyAndVisible];
    app.window = self.window;
}

@end
