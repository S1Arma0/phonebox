#import <UIKit/UIKit.h>
#import "PBModels.h"

@class PBDashboardViewController;

@protocol PBDashboardViewControllerDelegate <NSObject>
- (void)dashboardDidRequestPairing:(PBDashboardViewController *)dashboard allowsCancel:(BOOL)allowsCancel;
- (void)dashboardDidSwitchToComputer:(PBPairedComputer *)computer;
- (void)dashboardDidForgetLastComputer:(PBDashboardViewController *)dashboard;
@end

/// Full-screen native iPad/iPhone desk panel powered by UIKit + CoreGraphics (zero WebView).
@interface PBDashboardViewController : UIViewController

@property (nonatomic, weak) id<PBDashboardViewControllerDelegate> delegate;

- (instancetype)initWithComputer:(PBPairedComputer *)computer;
- (void)switchToComputer:(PBPairedComputer *)computer;
- (void)applicationDidBecomeActive;
- (void)applicationWillResignActive;

@end
