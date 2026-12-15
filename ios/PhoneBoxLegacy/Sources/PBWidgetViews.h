#import <UIKit/UIKit.h>
#import "PBTheme.h"
#import "PBModels.h"

@class PBAgentClient;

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
@property (nonatomic, strong) NSDictionary *weather; // Open-Meteo JSON via /api/proxy
@property (nonatomic, assign) BOOL online;
@property (nonatomic, assign) BOOL viaUSB;
@property (nonatomic, copy) NSString *hostName;
@property (nonatomic, strong) NSMutableDictionary *metricHistory; // metricKey -> NSMutableArray<NSNumber*> (max 60)
- (void)recordHistoryValue:(double)value forKey:(NSString *)key;
- (NSArray *)historyForKey:(NSString *)key;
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

@end
