#import <UIKit/UIKit.h>
#import "PBModels.h"

@class PBPairingViewController;

@protocol PBPairingViewControllerDelegate <NSObject>
- (void)pairingViewController:(PBPairingViewController *)controller didPairComputer:(PBPairedComputer *)computer;
@optional
- (void)pairingViewControllerDidCancel:(PBPairingViewController *)controller;
@end

/// Native iOS 8.4 pairing screen: QR scanner (AVFoundation), link paste, and check-code confirmation.
@interface PBPairingViewController : UIViewController

@property (nonatomic, weak) id<PBPairingViewControllerDelegate> delegate;
@property (nonatomic, assign) BOOL allowsCancel;

/// Pre-fills a deep-linked pairing URL (e.g. phonebox://pair?...) and shows confirmation immediately.
- (void)presentConfirmationForPairLink:(PBPairLink *)link;

/// Presents confirmation to save a pure-USB computer directly without any Wi-Fi network call.
- (void)presentConfirmationForOfflineUSBComputer:(PBPairedComputer *)computer;

@end
