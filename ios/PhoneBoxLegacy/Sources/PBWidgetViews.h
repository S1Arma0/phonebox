#import <UIKit/UIKit.h>
#import "PBTheme.h"
#import "PBModels.h"

@class PBAgentClient;

// Cross-widget / dashboard notifications
FOUNDATION_EXPORT NSString * const PBDiscordDidActNotification;
FOUNDATION_EXPORT NSString * const PBRefreshFeedNotification;    // userInfo: @{ @"feed": @"obs" | @"docker" | ... }
FOUNDATION_EXPORT NSString * const PBWidgetToastNotification;    // userInfo: @{ @"text": @"...", @"error": @NO }
FOUNDATION_EXPORT NSString * const PBNavigateToPageNotification; // userInfo: @{ @"pageId": @"..." } or @{ @"index": @(i) }
FOUNDATION_EXPORT NSString * const PBSwitchPCNotification;       // userInfo: @{ @"id": @"<fingerprint>" }
FOUNDATION_EXPORT NSString * const PBRequestProcessKillNotification; // userInfo: @{ @"name": @"...", @"title": @"..." }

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
@property (nonatomic, strong) NSMutableDictionary *feeds; // On-demand feeds keyed by name (obs, controls, docker, ha, etc.)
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

/// Base card view for all native PhoneBox widgets.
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

+ (PBWidgetCardView *)widgetViewForSpec:(NSDictionary *)spec
                                 pageId:(NSString *)pageId
                                  theme:(PBTheme *)theme
                                 client:(PBAgentClient *)client;

- (instancetype)initWithSpec:(NSDictionary *)spec
                      pageId:(NSString *)pageId
                       theme:(PBTheme *)theme
                      client:(PBAgentClient *)client;

- (void)applyTheme:(PBTheme *)theme;
- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot;
- (void)tickSecond;
- (CGRect)contentBounds;

// Helper to show a brief toast on the dashboard
+ (void)postToast:(NSString *)text isError:(BOOL)isError;
// Helper to downscale an image safely on 512 MB RAM devices
+ (UIImage *)downscaledImageFromData:(NSData *)data maxDimension:(CGFloat)maxDim;

@end
