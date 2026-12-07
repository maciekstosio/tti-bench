#import "AppDelegate.h"
#import "ProfileDump.h"
#import "Startup.h"

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application
    didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {

    // 10% of the app's functions, spread across C, C++ and Objective-C.
    startup_sequence();

    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.systemGreenColor;
    self.rootViewController = root;

    // End of the window we care about. Write the profile, then do the other
    // 90%.
    order_file_dump_profile();
    post_dump_sequence();

    NSLog(@"order-file: startup complete");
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
