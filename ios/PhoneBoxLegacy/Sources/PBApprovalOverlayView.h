#import <UIKit/UIKit.h>
#import "PBTheme.h"

@class PBApprovalOverlayView;

@protocol PBApprovalOverlayDelegate <NSObject>
- (void)approvalOverlay:(PBApprovalOverlayView *)overlay
         decidedItemID:(NSString *)itemID
              decision:(NSString *)decision
                 value:(NSString *)value;
@end

/// Full-screen dark modal card for AI coding agent permission prompts (/api/approvals).
@interface PBApprovalOverlayView : UIView

@property (nonatomic, weak) id<PBApprovalOverlayDelegate> delegate;
@property (nonatomic, copy, readonly) NSString *currentApprovalID;

- (void)applyTheme:(PBTheme *)theme;
- (void)updateWithItems:(NSArray *)items agentNowMs:(long long)agentNowMs;
- (void)tickSecond;

@end
