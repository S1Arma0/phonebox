#import "PBWidgetViews.h"

/// Factory for clocks, calendar, productivity, Smart Stack, navigation, homelab, 3D-printer, and media-frame widgets.
@interface PBLifeWidgetFactory : NSObject
+ (PBWidgetCardView *)widgetViewForType:(NSString *)type
                                   spec:(NSDictionary *)spec
                                 pageId:(NSString *)pageId
                                  theme:(PBTheme *)theme
                                 client:(PBAgentClient *)client;
@end
