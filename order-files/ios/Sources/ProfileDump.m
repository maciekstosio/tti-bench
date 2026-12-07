#import "ProfileDump.h"
#import <UIKit/UIKit.h>

#if ORDER_FILE
extern int __llvm_profile_write_file(void);
extern void __llvm_profile_set_filename(const char *);

// Visible confirmation, so a run that wrote no profile is obvious on screen
// rather than only in the log.
static void show_banner(NSString *text, UIColor *colour) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *window = UIApplication.sharedApplication.windows.firstObject;
        if (window == nil) { return; }

        UILabel *label = [UILabel new];
        label.text = text;
        label.textAlignment = NSTextAlignmentCenter;
        label.numberOfLines = 0;
        label.font = [UIFont monospacedSystemFontOfSize:15 weight:UIFontWeightSemibold];
        label.textColor = UIColor.whiteColor;
        label.backgroundColor = colour;
        label.translatesAutoresizingMaskIntoConstraints = NO;
        [window addSubview:label];

        [NSLayoutConstraint activateConstraints:@[
            [label.leadingAnchor constraintEqualToAnchor:window.leadingAnchor],
            [label.trailingAnchor constraintEqualToAnchor:window.trailingAnchor],
            [label.centerYAnchor constraintEqualToAnchor:window.centerYAnchor],
            [label.heightAnchor constraintGreaterThanOrEqualToConstant:88],
        ]];
    });
}
#endif

void order_file_dump_profile(void) {
#if ORDER_FILE
    const char *env = getenv("LLVM_PROFILE_FILE");
    if (env == NULL) {
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"orderfile-%p.profraw"];
        __llvm_profile_set_filename(path.UTF8String);
        NSLog(@"order-file: LLVM_PROFILE_FILE unset, writing to %@", path);
    }

    int rc = __llvm_profile_write_file();
    NSLog(@"order-file: __llvm_profile_write_file() = %d", rc);

    if (rc == 0) {
        show_banner(@"\n  PROFILE WRITTEN  \n", [UIColor colorWithRed:0.10 green:0.55 blue:0.25 alpha:1]);
    } else {
        show_banner([NSString stringWithFormat:@"\n  PROFILE NOT WRITTEN (rc=%d)  \n", rc],
                    [UIColor colorWithRed:0.70 green:0.15 blue:0.15 alpha:1]);
    }
#endif
}
