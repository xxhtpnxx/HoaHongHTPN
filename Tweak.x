#import "CTCore.h"

%hook SpringBoard

- (void)applicationDidFinishLaunching:(UIApplication *)application {
    %orig;
    [CTDataStore shared];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        for (UIWindowScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                UIWindow *targetWin = scene.windows.firstObject;
                for (UIWindow *w in scene.windows) {
                    if (w.isKeyWindow) { targetWin = w; break; }
                }
                [[CTLauncherManager shared] setupOnWindow:targetWin];
            }
        }
    });
}

- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    if ([[url.scheme lowercaseString] isEqualToString:@"commissiontracker"]) {
        [[CTLauncherManager shared] presentTracker];
        return YES;
    }
    return %orig;
}

%end
