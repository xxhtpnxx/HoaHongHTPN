#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@interface CTDataStore : NSObject
+ (instancetype)shared;
@end

@interface CTCommissionViewController : UIViewController
@end

@interface CTLauncherManager : NSObject
+ (instancetype)shared;
- (void)setupOnWindow:(UIWindow *)window;
- (void)presentTracker;
- (void)updateFloatingVisibility:(BOOL)visible;
@end
