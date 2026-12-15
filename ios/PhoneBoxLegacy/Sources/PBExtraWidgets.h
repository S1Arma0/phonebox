#import "PBWidgetViews.h"

/// Factory for extended interactive hardware, control-deck, streaming, smart-home, and gaming widgets.
@interface PBExtraWidgetFactory : NSObject
+ (PBWidgetCardView *)widgetViewForType:(NSString *)type
                                   spec:(NSDictionary *)spec
                                 pageId:(NSString *)pageId
                                  theme:(PBTheme *)theme
                                 client:(PBAgentClient *)client;
@end
