#import "PBAppDelegate.h"
#import "PBPairingStore.h"
#import "PBPairingViewController.h"
#import "PBDashboardViewController.h"

@interface PBAppDelegate () <PBPairingViewControllerDelegate, PBDashboardViewControllerDelegate>
@property (nonatomic, strong) PBDashboardViewController *dashboardVC;
@end

@implementation PBAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    // Keep the iPad display awake while PhoneBox is running in the foreground
    application.idleTimerDisabled = YES;

    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.backgroundColor = [UIColor blackColor];

    PBPairedComputer *active = [PBPairingStore sharedStore].activeComputer;
    if (active) {
        [self showDashboardWithComputer:active];
    } else {
        [self showInitialPairingWithDeepLink:nil];
    }

    [self.window makeKeyAndVisible];
    return YES;
}

- (void)showDashboardWithComputer:(PBPairedComputer *)computer {
    PBDashboardViewController *vc = [[PBDashboardViewController alloc] initWithComputer:computer];
    vc.delegate = self;
    self.dashboardVC = vc;
    self.window.rootViewController = vc;
}

- (void)showInitialPairingWithDeepLink:(PBPairLink *)link {
    self.dashboardVC = nil;
    PBPairingViewController *vc = [[PBPairingViewController alloc] init];
    vc.delegate = self;
    vc.allowsCancel = NO;
    self.window.rootViewController = vc;
    if (link) {
        [vc presentConfirmationForPairLink:link];
    }
}

// iOS 8.4 deep-link handler for phonebox://pair?..., phonebox://usb?... and phonebox-usb://pair?...
- (BOOL)application:(UIApplication *)application
            openURL:(NSURL *)url
  sourceApplication:(NSString *)sourceApplication
         annotation:(id)annotation {
    PBPairedComputer *usbPC = [PBPairedComputer usbComputerFromImportString:url.absoluteString errorMessage:nil];
    if (usbPC) {
        if ([self.window.rootViewController isKindOfClass:[PBPairingViewController class]]) {
            [(PBPairingViewController *)self.window.rootViewController presentConfirmationForOfflineUSBComputer:usbPC];
        } else {
            PBPairingViewController *vc = [[PBPairingViewController alloc] init];
            vc.delegate = self;
            vc.allowsCancel = YES;
            [self.window.rootViewController presentViewController:vc animated:YES completion:^{
                [vc presentConfirmationForOfflineUSBComputer:usbPC];
            }];
        }
        return YES;
    }

    PBPairLink *link = [PBPairLink pairLinkWithURL:url];
    if (!link) return NO;

    if ([self.window.rootViewController isKindOfClass:[PBPairingViewController class]]) {
        [(PBPairingViewController *)self.window.rootViewController presentConfirmationForPairLink:link];
    } else {
        PBPairingViewController *vc = [[PBPairingViewController alloc] init];
        vc.delegate = self;
        vc.allowsCancel = YES;
        [self.window.rootViewController presentViewController:vc animated:YES completion:^{
            [vc presentConfirmationForPairLink:link];
        }];
    }
    return YES;
}

- (void)applicationDidBecomeActive:(UIApplication *)application {
    application.idleTimerDisabled = YES;
    [self.dashboardVC applicationDidBecomeActive];
}

- (void)applicationWillResignActive:(UIApplication *)application {
    [self.dashboardVC applicationWillResignActive];
}

#pragma mark - PBPairingViewControllerDelegate

- (void)pairingViewController:(PBPairingViewController *)controller didPairComputer:(PBPairedComputer *)computer {
    [[PBPairingStore sharedStore] saveComputer:computer makeActive:YES];
    if (self.dashboardVC && controller.presentingViewController) {
        [controller dismissViewControllerAnimated:YES completion:^{
            [self.dashboardVC switchToComputer:computer];
        }];
    } else {
        [self showDashboardWithComputer:computer];
    }
}

- (void)pairingViewControllerDidCancel:(PBPairingViewController *)controller {
    if (controller.presentingViewController) {
        [controller dismissViewControllerAnimated:YES completion:nil];
    }
}

#pragma mark - PBDashboardViewControllerDelegate

- (void)dashboardDidRequestPairing:(PBDashboardViewController *)dashboard allowsCancel:(BOOL)allowsCancel {
    PBPairingViewController *vc = [[PBPairingViewController alloc] init];
    vc.delegate = self;
    vc.allowsCancel = allowsCancel;
    [dashboard presentViewController:vc animated:YES completion:nil];
}

- (void)dashboardDidSwitchToComputer:(PBPairedComputer *)computer {
    // Already switched inside dashboard
}

- (void)dashboardDidForgetLastComputer:(PBDashboardViewController *)dashboard {
    [self showInitialPairingWithDeepLink:nil];
}

@end
