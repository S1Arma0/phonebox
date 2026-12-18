#import <UIKit/UIKit.h>
#import "PBTheme.h"
#import "PBModels.h"

@class PBAgentClient;

// Cross-widget / dashboard notifications
FOUNDATION_EXPORT NSString * const PBDiscordDidActNotification;
FOUNDATION_EXPORT NSString * const PBRefreshFeedNotification;        // userInfo: @{ @"feed": @"obs" | @"docker" | ... }
FOUNDATION_EXPORT NSString * const PBWidgetToastNotification;        // userInfo: @{ @"text": @"...", @"error": @NO }
FOUNDATION_EXPORT NSString * const PBNavigateToPageNotification;     // userInfo: @{ @"pageId": @"..." } or @{ @"index": @(i) }
FOUNDATION_EXPORT NSString * const PBSwitchPCNotification;           // userInfo: @{ @"id": @"<fingerprint>" }
FOUNDATION_EXPORT NSString * const PBRequestProcessKillNotification; // userInfo: @{ @"name": @"...", @"title": @"..." }

/// Reusable OLED pill slider: supports fat pill track (Volume) and sleek track + white thumb (Media seek / inline volume).
@interface PBPillSlider : UIControl
@property (nonatomic, assign) float value; // 0..1
@property (nonatomic, assign) BOOL thickPillStyle;
@property (nonatomic, strong) UIColor *trackColor;
@property (nonatomic, strong) UIColor *fillColor;
@property (nonatomic, strong) UIColor *thumbColor;
@property (nonatomic, assign, readonly) BOOL isTrackingTouch;
@property (nonatomic, copy) void (^onValueChanged)(float value);
@property (nonatomic, copy) void (^onCommitValue)(float value);
@end

/// Reusable OLED Hold-to-Confirm rectangular button (Power / Destructive actions).
@interface PBHoldButton : UIView
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, strong) UIColor *fillTintColor;
@property (nonatomic, assign) NSTimeInterval holdDuration; // default 0.85s
@property (nonatomic, copy) void (^onHoldStarted)(void);
@property (nonatomic, copy) void (^onHoldCancelled)(void);
@property (nonatomic, copy) void (^onHoldCompleted)(void);
- (void)applyTheme:(PBTheme *)theme;
@end

/// Shared snapshot passed down to widgets on each poll tick (no duplicate state copies).
@interface PBPanelSnapshot : NSObject
@property (nonatomic, strong) NSDictionary *config;
@property (nonatomic, strong) NSDictionary *state;
@property (nonatomic, strong) NSDictionary *media;
@property (nonatomic, strong) UIImage *albumArt;
@property (nonatomic, assign) NSInteger albumArtId;
@property (nonatomic, strong) NSDictionary *quotas;
@property (nonatomic, strong) NSDictionary *work;
@property (nonatomic, strong) NSDictionary *procs;
@property (nonatomic, strong) NSDictionary *pushData;
@property (nonatomic, strong) NSDictionary *discord;     // /api/discord
@property (nonatomic, strong) NSDictionary *discordChat; // /api/discord/chat
@property (nonatomic, strong) NSDictionary *weather;     // Open-Meteo JSON
@property (nonatomic, strong) NSMutableDictionary *feeds; // On-demand feeds keyed by name
@property (nonatomic, copy) NSArray *pages;              // Enabled page dicts for pagebuttons
@property (nonatomic, assign) NSInteger currentPageIndex;
@property (nonatomic, assign) BOOL online;
@property (nonatomic, assign) BOOL viaUSB;
@property (nonatomic, copy) NSString *hostName;
@property (nonatomic, strong) NSMutableDictionary *metricHistory; // metricKey -> NSMutableArray<NSNumber*> (max 60)
- (void)recordHistoryValue:(double)value forKey:(NSString *)key;
- (NSArray *)historyForKey:(NSString *)key;
- (id)feedForKey:(NSString *)key;
@end

/// Base OLED Bento card view for all native PhoneBox widgets.
@interface PBWidgetCardView : UIView

@property (nonatomic, copy, readonly) NSString *pageId;
@property (nonatomic, copy, readonly) NSString *widgetId;
@property (nonatomic, copy, readonly) NSString *widgetType;
@property (nonatomic, strong, readonly) NSDictionary *options;
@property (nonatomic, strong, readonly) PBTheme *theme;
@property (nonatomic, weak) PBAgentClient *client;

@property (nonatomic, strong, readonly) UILabel *headerLabel;
@property (nonatomic, strong, readonly) UILabel *subHeaderLabel;
@property (nonatomic, assign) BOOL hidesHeader;
@property (nonatomic, assign) BOOL framelessCard;

+ (PBWidgetCardView *)widgetViewForSpec:(NSDictionary *)spec
                                 pageId:(NSString *)pageId
                                  theme:(PBTheme *)theme
                                 client:(PBAgentClient *)client;

- (instancetype)initWithSpec:(NSDictionary *)spec
                      pageId:(NSString *)pageId
                       theme:(PBTheme *)theme
                      client:(PBAgentClient *)client;

- (void)applyTheme:(PBTheme *)theme;
- (void)setHeaderTitle:(NSString *)title color:(UIColor *)color;
- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot;
- (void)tickSecond;
- (CGRect)contentBounds;

+ (void)postToast:(NSString *)text isError:(BOOL)isError;
+ (UIImage *)downscaledImageFromData:(NSData *)data maxDimension:(CGFloat)maxDim;

@end
