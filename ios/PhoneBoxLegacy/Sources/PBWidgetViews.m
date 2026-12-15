#import "PBWidgetViews.h"
#import "PBExtraWidgets.h"
#import "PBLifeWidgets.h"
#import "PBAgentClient.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

NSString * const PBDiscordDidActNotification = @"PBDiscordDidActNotification";
NSString * const PBRefreshFeedNotification = @"PBRefreshFeedNotification";
NSString * const PBWidgetToastNotification = @"PBWidgetToastNotification";
NSString * const PBNavigateToPageNotification = @"PBNavigateToPageNotification";
NSString * const PBSwitchPCNotification = @"PBSwitchPCNotification";
NSString * const PBRequestProcessKillNotification = @"PBRequestProcessKillNotification";

static const NSUInteger PBMaxHistoryPoints = 60;

#pragma mark - PBPanelSnapshot

@implementation PBPanelSnapshot

- (instancetype)init {
    self = [super init];
    if (self) {
        _metricHistory = [NSMutableDictionary dictionary];
        _feeds = [NSMutableDictionary dictionary];
        _pages = @[];
        _albumArtId = -1;
    }
    return self;
}

- (id)feedForKey:(NSString *)key {
    if (!key) return nil;
    return self.feeds[key];
}

- (void)recordHistoryValue:(double)value forKey:(NSString *)key {
    if (!key || !isfinite(value)) return;
    NSMutableArray *arr = self.metricHistory[key];
    if (!arr) {
        arr = [NSMutableArray arrayWithCapacity:PBMaxHistoryPoints + 1];
        self.metricHistory[key] = arr;
    }
    [arr addObject:@(value)];
    if (arr.count > PBMaxHistoryPoints) {
        [arr removeObjectAtIndex:0];
    }
}

- (NSArray *)historyForKey:(NSString *)key {
    return self.metricHistory[key] ?: @[];
}

@end

#pragma mark - CoreGraphics Subviews (Ring Gauge & Rolling Line Chart)

@interface PBRingGaugeCanvas : UIView
@property (nonatomic, assign) CGFloat fraction; // 0..1
@property (nonatomic, strong) UIColor *trackColor;
@property (nonatomic, strong) UIColor *fillColor;
@end

@implementation PBRingGaugeCanvas

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
    }
    return self;
}

- (void)setFraction:(CGFloat)fraction {
    CGFloat clamped = MAX(0.0f, MIN(1.0f, fraction));
    if (fabs(_fraction - clamped) > 0.004f) {
        _fraction = clamped;
        [self setNeedsDisplay];
    }
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;
    CGFloat side = MIN(rect.size.width, rect.size.height);
    if (side < 16.0f) return;

    CGFloat lineWidth = MAX(5.0f, floorf(side * 0.11f));
    CGFloat radius = (side - lineWidth) * 0.5f - 1.0f;
    CGPoint center = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));

    CGFloat startAngle = (CGFloat)(-M_PI_2);
    CGFloat fullEnd = startAngle + (CGFloat)(2.0 * M_PI);
    CGFloat valEnd = startAngle + (CGFloat)(2.0 * M_PI * self.fraction);

    CGContextSetLineWidth(ctx, lineWidth);
    CGContextSetLineCap(ctx, kCGLineCapRound);

    // Track
    CGContextSetStrokeColorWithColor(ctx, (self.trackColor ?: [UIColor colorWithWhite:1.0f alpha:0.12f]).CGColor);
    CGContextAddArc(ctx, center.x, center.y, radius, startAngle, fullEnd, 0);
    CGContextStrokePath(ctx);

    // Value arc
    if (self.fraction > 0.005f) {
        CGContextSetStrokeColorWithColor(ctx, (self.fillColor ?: [UIColor cyanColor]).CGColor);
        CGContextAddArc(ctx, center.x, center.y, radius, startAngle, valEnd, 0);
        CGContextStrokePath(ctx);
    }
}

@end

@interface PBLineChartCanvas : UIView
@property (nonatomic, copy) NSArray *seriesArrays; // NSArray<NSArray<NSNumber*>*>
@property (nonatomic, copy) NSArray *seriesColors; // NSArray<UIColor*>
@property (nonatomic, assign) double maxY;         // <= 0 means auto-scale
@property (nonatomic, strong) UIColor *gridColor;
@end

@implementation PBLineChartCanvas

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
    }
    return self;
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx || rect.size.width < 20.0f || rect.size.height < 16.0f) return;

    CGFloat w = rect.size.width;
    CGFloat h = rect.size.height;
    CGFloat padTop = 4.0f;
    CGFloat padBottom = 3.0f;
    CGFloat plotH = MAX(4.0f, h - padTop - padBottom);

    // Subtle horizontal guide lines
    CGContextSetStrokeColorWithColor(ctx, (self.gridColor ?: [UIColor colorWithWhite:1.0f alpha:0.08f]).CGColor);
    CGContextSetLineWidth(ctx, 1.0f);
    for (int i = 0; i <= 2; i++) {
        CGFloat y = floorf(padTop + plotH * (i / 2.0f)) + 0.5f;
        CGContextMoveToPoint(ctx, 0, y);
        CGContextAddLineToPoint(ctx, w, y);
    }
    CGContextStrokePath(ctx);

    double ceiling = self.maxY;
    if (ceiling <= 0.0) {
        ceiling = 1.0;
        for (NSArray *vals in self.seriesArrays) {
            for (NSNumber *n in vals) {
                double v = [n doubleValue];
                if (v > ceiling) ceiling = v;
            }
        }
        ceiling *= 1.15;
    }

    for (NSUInteger s = 0; s < self.seriesArrays.count; s++) {
        NSArray *vals = self.seriesArrays[s];
        if (vals.count < 2) continue;
        UIColor *color = (s < self.seriesColors.count) ? self.seriesColors[s] : [UIColor cyanColor];
        CGFloat stepX = w / (CGFloat)(PBMaxHistoryPoints - 1);
        NSUInteger offset = (vals.count < PBMaxHistoryPoints) ? (PBMaxHistoryPoints - vals.count) : 0;

        CGMutablePathRef linePath = CGPathCreateMutable();
        CGMutablePathRef fillPath = CGPathCreateMutable();
        CGFloat firstX = 0, lastX = 0;

        for (NSUInteger i = 0; i < vals.count; i++) {
            double v = MAX(0.0, MIN(ceiling, [vals[i] doubleValue]));
            CGFloat x = (CGFloat)(offset + i) * stepX;
            CGFloat y = padTop + plotH * (CGFloat)(1.0 - (v / ceiling));
            if (i == 0) {
                firstX = x;
                CGPathMoveToPoint(linePath, NULL, x, y);
                CGPathMoveToPoint(fillPath, NULL, x, padTop + plotH);
                CGPathAddLineToPoint(fillPath, NULL, x, y);
            } else {
                CGPathAddLineToPoint(linePath, NULL, x, y);
                CGPathAddLineToPoint(fillPath, NULL, x, y);
            }
            lastX = x;
        }

        CGPathAddLineToPoint(fillPath, NULL, lastX, padTop + plotH);
        CGPathAddLineToPoint(fillPath, NULL, firstX, padTop + plotH);
        CGPathCloseSubpath(fillPath);

        CGContextSaveGState(ctx);
        CGContextAddPath(ctx, fillPath);
        CGContextSetFillColorWithColor(ctx, [color colorWithAlphaComponent:0.16f].CGColor);
        CGContextFillPath(ctx);

        CGContextAddPath(ctx, linePath);
        CGContextSetStrokeColorWithColor(ctx, color.CGColor);
        CGContextSetLineWidth(ctx, 2.0f);
        CGContextSetLineJoin(ctx, kCGLineJoinRound);
        CGContextStrokePath(ctx);
        CGContextRestoreGState(ctx);

        CGPathRelease(linePath);
        CGPathRelease(fillPath);
    }
}

@end

#pragma mark - Metric Extraction Helper

static void PBExtractMetric(NSString *metric, PBPanelSnapshot *snap, PBTheme *theme,
                            NSString **outTitle, NSString **outValue, NSString **outSub,
                            double *outPct, UIColor **outColor) {
    NSDictionary *pc = PBDict(snap.state[@"pc"]);
    NSDictionary *gpu = PBDict(pc[@"gpu"]);
    NSDictionary *ping = PBDict(snap.state[@"ping"]);
    NSDictionary *display = PBDict(snap.config[@"display"]);
    BOOL useBits = [PBString(display[@"networkSpeedUnit"], @"bytes") isEqualToString:@"bits"];
    NSString *m = [metric lowercaseString] ?: @"cpu";

    *outTitle = [m uppercaseString];
    *outValue = @"--";
    *outSub = @"";
    *outPct = -1.0;
    *outColor = theme.accentColor;

    if ([m isEqualToString:@"cpu"]) {
        *outTitle = @"CPU";
        *outColor = theme.cpuColor;
        NSNumber *cpu = PBNumber(pc[@"cpu"]);
        if (cpu) {
            *outPct = cpu.doubleValue;
            *outValue = [NSString stringWithFormat:@"%.0f%%", cpu.doubleValue];
        }
        NSNumber *temp = PBNumber(pc[@"cpuTemp"]);
        NSNumber *pwr = PBNumber(pc[@"cpuPower"]);
        if (temp && pwr) *outSub = [NSString stringWithFormat:@"%.0f°C · %.0fW", temp.doubleValue, pwr.doubleValue];
        else if (temp) *outSub = [NSString stringWithFormat:@"%.0f°C", temp.doubleValue];
        else *outSub = PBString(pc[@"cpuName"], @"");
    } else if ([m isEqualToString:@"gpu"]) {
        *outTitle = @"GPU";
        *outColor = theme.gpuColor;
        NSNumber *util = PBNumber(gpu[@"util"]);
        if (util) {
            *outPct = util.doubleValue;
            *outValue = [NSString stringWithFormat:@"%.0f%%", util.doubleValue];
        }
        NSNumber *temp = PBNumber(gpu[@"temp"]);
        NSNumber *vramU = PBNumber(gpu[@"vramUsed"]);
        NSNumber *vramT = PBNumber(gpu[@"vramTotal"]);
        if (temp && vramU && vramT && vramT.doubleValue > 0) {
            *outSub = [NSString stringWithFormat:@"%.0f°C · %.1f/%.0f GB", temp.doubleValue, vramU.doubleValue, vramT.doubleValue];
        } else if (temp) {
            *outSub = [NSString stringWithFormat:@"%.0f°C", temp.doubleValue];
        } else {
            *outSub = PBString(gpu[@"name"], @"");
        }
    } else if ([m isEqualToString:@"ram"] || [m isEqualToString:@"mem"]) {
        *outTitle = @"RAM";
        *outColor = theme.ramColor;
        double used = PBDouble(pc[@"ramUsedGb"], -1);
        double total = PBDouble(pc[@"ramTotalGb"], 0);
        if (used >= 0 && total > 0) {
            double pct = (used / total) * 100.0;
            *outPct = pct;
            *outValue = [NSString stringWithFormat:@"%.0f%%", pct];
            *outSub = [NSString stringWithFormat:@"%.1f / %.0f GB", used, total];
        }
    } else if ([m isEqualToString:@"swap"]) {
        *outTitle = @"SWAP";
        *outColor = theme.swapColor;
        double used = PBDouble(pc[@"swapUsedGb"], -1);
        double total = PBDouble(pc[@"swapTotalGb"], 0);
        if (used >= 0 && total > 0) {
            double pct = (used / total) * 100.0;
            *outPct = pct;
            *outValue = [NSString stringWithFormat:@"%.0f%%", pct];
            *outSub = [NSString stringWithFormat:@"%.1f / %.0f GB", used, total];
        }
    } else if ([m isEqualToString:@"net"] || [m isEqualToString:@"down"]) {
        *outTitle = [m isEqualToString:@"down"] ? @"DOWN" : @"NET";
        *outColor = theme.netColor;
        double down = PBDouble(pc[@"netDownBps"], -1);
        double up = PBDouble(pc[@"netUpBps"], 0);
        if (down >= 0) {
            *outValue = PBFormatBytesPerSec(down, useBits);
            *outSub = [NSString stringWithFormat:@"↑ %@", PBFormatBytesPerSec(up, useBits)];
        }
    } else if ([m isEqualToString:@"up"]) {
        *outTitle = @"UP";
        *outColor = theme.upColor;
        double up = PBDouble(pc[@"netUpBps"], -1);
        if (up >= 0) {
            *outValue = PBFormatBytesPerSec(up, useBits);
        }
    } else if ([m isEqualToString:@"ping"]) {
        *outTitle = @"PING";
        *outColor = theme.pingColor;
        NSNumber *ms = PBNumber(ping[@"ms"]);
        if (ms) {
            *outValue = [NSString stringWithFormat:@"%.0f ms", ms.doubleValue];
            *outSub = PBString(ping[@"host"], @"");
        }
    } else if ([m isEqualToString:@"cputemp"]) {
        *outTitle = @"CPU TEMP";
        *outColor = theme.cpuTempColor;
        NSNumber *temp = PBNumber(pc[@"cpuTemp"]);
        if (temp) {
            *outPct = MIN(100.0, temp.doubleValue);
            *outValue = [NSString stringWithFormat:@"%.0f°C", temp.doubleValue];
        }
    } else if ([m isEqualToString:@"gputemp"]) {
        *outTitle = @"GPU TEMP";
        *outColor = theme.gpuTempColor;
        NSNumber *temp = PBNumber(gpu[@"temp"]);
        if (temp) {
            *outPct = MIN(100.0, temp.doubleValue);
            *outValue = [NSString stringWithFormat:@"%.0f°C", temp.doubleValue];
            NSNumber *fan = PBNumber(gpu[@"fan"]);
            if (fan) *outSub = [NSString stringWithFormat:@"Fan %.0f%%", fan.doubleValue];
        }
    } else if ([m isEqualToString:@"gpupower"]) {
        *outTitle = @"GPU PWR";
        *outColor = theme.gpuPowerColor;
        NSNumber *pwr = PBNumber(gpu[@"power"]);
        NSNumber *lim = PBNumber(gpu[@"powerLimit"]);
        if (pwr) {
            *outValue = [NSString stringWithFormat:@"%.0f W", pwr.doubleValue];
            if (lim && lim.doubleValue > 0) {
                *outPct = (pwr.doubleValue / lim.doubleValue) * 100.0;
                *outSub = [NSString stringWithFormat:@"/ %.0f W", lim.doubleValue];
            }
        }
    } else if ([m isEqualToString:@"vram"]) {
        *outTitle = @"VRAM";
        *outColor = theme.gpuColor;
        double u = PBDouble(gpu[@"vramUsed"], -1);
        double t = PBDouble(gpu[@"vramTotal"], 0);
        if (u >= 0 && t > 0) {
            *outPct = (u / t) * 100.0;
            *outValue = [NSString stringWithFormat:@"%.1f GB", u];
            *outSub = [NSString stringWithFormat:@"%.0f%% of %.0f GB", *outPct, t];
        }
    } else if ([m isEqualToString:@"disk"]) {
        *outTitle = @"DISK";
        *outColor = theme.infoColor;
        NSArray *disks = PBArray(pc[@"disks"]);
        NSDictionary *d = PBDict(disks.firstObject);
        if (d) {
            double u = PBDouble(d[@"usedGb"], 0);
            double t = PBDouble(d[@"totalGb"], 0);
            if (t > 0) {
                *outPct = (u / t) * 100.0;
                *outValue = [NSString stringWithFormat:@"%.0f%%", *outPct];
                *outSub = [NSString stringWithFormat:@"%@ %.0f/%.0f GB", PBString(d[@"name"], @""), u, t];
            }
        }
    } else if ([m isEqualToString:@"uptime"]) {
        *outTitle = @"UPTIME";
        *outColor = theme.infoColor;
        long long up = PBLongLong(pc[@"uptimeSec"], -1);
        if (up >= 0) *outValue = PBFormatUptime(up);
    } else if ([m isEqualToString:@"battery"]) {
        *outTitle = @"IPAD";
        [UIDevice currentDevice].batteryMonitoringEnabled = YES;
        float lvl = [UIDevice currentDevice].batteryLevel;
        UIDeviceBatteryState st = [UIDevice currentDevice].batteryState;
        if (lvl >= 0) {
            *outPct = lvl * 100.0;
            *outValue = [NSString stringWithFormat:@"%.0f%%", *outPct];
            *outColor = (*outPct <= 20.0) ? theme.errColor : (st == UIDeviceBatteryStateCharging || st == UIDeviceBatteryStateFull ? theme.okColor : theme.cpuColor);
            *outSub = (st == UIDeviceBatteryStateCharging) ? @"Charging" : (st == UIDeviceBatteryStateFull ? @"Full" : @"Battery");
        }
    }
}

static NSString *PBWeatherDescription(NSInteger code) {
    if (code == 0) return @"Clear";
    if (code <= 3) return @"Partly cloudy";
    if (code == 45 || code == 48) return @"Fog";
    if (code >= 51 && code <= 57) return @"Drizzle";
    if (code >= 61 && code <= 67) return @"Rain";
    if (code >= 71 && code <= 77) return @"Snow";
    if (code >= 80 && code <= 82) return @"Showers";
    if (code >= 95) return @"Thunderstorm";
    return @"Weather";
}

#pragma mark - PBWidgetCardView (Base)

@interface PBWidgetCardView ()
@property (nonatomic, copy, readwrite) NSString *pageId;
@property (nonatomic, copy, readwrite) NSString *widgetId;
@property (nonatomic, copy, readwrite) NSString *widgetType;
@property (nonatomic, strong, readwrite) NSDictionary *options;
@property (nonatomic, strong, readwrite) PBTheme *theme;
@property (nonatomic, strong, readwrite) UILabel *headerLabel;
@property (nonatomic, strong, readwrite) UILabel *subHeaderLabel;
@end

#pragma mark - Concrete Widget Subclasses Declarations

@interface PBClockWidgetView : PBWidgetCardView
@end

@interface PBStatWidgetView : PBWidgetCardView
@property (nonatomic, assign) BOOL isGauge;
@end

@interface PBChartWidgetView : PBWidgetCardView
@end

@interface PBMetersWidgetView : PBWidgetCardView
@end

@interface PBMediaWidgetView : PBWidgetCardView
@end

@interface PBVolumeWidgetView : PBWidgetCardView
@end

@interface PBShortcutsWidgetView : PBWidgetCardView
@end

@interface PBQuotasWidgetView : PBWidgetCardView
@property (nonatomic, assign) BOOL ringMode;
@end

@interface PBSessionsWidgetView : PBWidgetCardView
@end

@interface PBGitHubWidgetView : PBWidgetCardView
@end

@interface PBProcessesWidgetView : PBWidgetCardView
@end

@interface PBPushNoteWidgetView : PBWidgetCardView
@end

@interface PBTimerWidgetView : PBWidgetCardView
@end

@interface PBDiscordWidgetView : PBWidgetCardView
@end

@interface PBFallbackWidgetView : PBWidgetCardView
@end

@implementation PBWidgetCardView

+ (PBWidgetCardView *)widgetViewForSpec:(NSDictionary *)spec
                                 pageId:(NSString *)pageId
                                  theme:(PBTheme *)theme
                                 client:(PBAgentClient *)client {
    NSString *type = [PBString(spec[@"type"], @"") lowercaseString];
    if ([type isEqualToString:@"clock"]) {
        return [[PBClockWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"stat"] || [type isEqualToString:@"gauge"] || [type isEqualToString:@"battery"] || [type isEqualToString:@"chargecare"] || [type isEqualToString:@"gpu"]) {
        PBStatWidgetView *v = [[PBStatWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
        v.isGauge = [type isEqualToString:@"gauge"] || [type isEqualToString:@"battery"] || [type isEqualToString:@"chargecare"];
        return v;
    }
    if ([type isEqualToString:@"chart"]) {
        return [[PBChartWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"meters"]) {
        return [[PBMetersWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"media"] || [type isEqualToString:@"media-remote"]) {
        return [[PBMediaWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"volume"]) {
        return [[PBVolumeWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"shortcuts"] || [type isEqualToString:@"app-dock"]) {
        return [[PBShortcutsWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"quotas"] || [type isEqualToString:@"quotaring"] || [type isEqualToString:@"codexbar"]) {
        PBQuotasWidgetView *v = [[PBQuotasWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
        v.ringMode = [type isEqualToString:@"quotaring"];
        return v;
    }
    if ([type isEqualToString:@"sessions"]) {
        return [[PBSessionsWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"github"]) {
        return [[PBGitHubWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"processes"] || [type isEqualToString:@"topprocs"]) {
        return [[PBProcessesWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"pomodoro"] || [type isEqualToString:@"timer"] || [type isEqualToString:@"stopwatch"]) {
        return [[PBTimerWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"discord"] || [type isEqualToString:@"discord-bar"] || [type isEqualToString:@"discord-controls"] || [type isEqualToString:@"discord-pings"] || [type isEqualToString:@"discord-chat"]) {
        return [[PBDiscordWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"note"] || [type isEqualToString:@"push"] || [type isEqualToString:@"inbox"] || [type isEqualToString:@"forecast"] || [type isEqualToString:@"onair"] || [type isEqualToString:@"command"]) {
        return [[PBPushNoteWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }

    PBWidgetCardView *extra = [PBExtraWidgetFactory widgetViewForType:type spec:spec pageId:pageId theme:theme client:client];
    if (extra) return extra;

    PBWidgetCardView *life = [PBLifeWidgetFactory widgetViewForType:type spec:spec pageId:pageId theme:theme client:client];
    if (life) return life;

    return [[PBFallbackWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
}

+ (void)postToast:(NSString *)text isError:(BOOL)isError {
    if (text.length == 0) return;
    [[NSNotificationCenter defaultCenter] postNotificationName:PBWidgetToastNotification
                                                        object:nil
                                                      userInfo:@{ @"text": text, @"error": @(isError) }];
}

+ (UIImage *)downscaledImageFromData:(NSData *)data maxDimension:(CGFloat)maxDim {
    if (data.length == 0) return nil;
    UIImage *raw = [UIImage imageWithData:data];
    if (!raw) return nil;
    CGFloat rw = raw.size.width;
    CGFloat rh = raw.size.height;
    if (rw <= 0.0f || rh <= 0.0f) return nil;
    if (maxDim <= 0.0f || (rw <= maxDim && rh <= maxDim)) return raw;
    CGFloat ratio = MIN(maxDim / rw, maxDim / rh);
    CGSize sz = CGSizeMake(MAX(1.0f, floorf(rw * ratio)), MAX(1.0f, floorf(rh * ratio)));
    UIGraphicsBeginImageContextWithOptions(sz, NO, 1.0f);
    [raw drawInRect:CGRectMake(0, 0, sz.width, sz.height)];
    UIImage *scaled = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return scaled ?: raw;
}

- (instancetype)initWithSpec:(NSDictionary *)spec
                      pageId:(NSString *)pageId
                       theme:(PBTheme *)theme
                      client:(PBAgentClient *)client {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _pageId = [pageId copy] ?: @"";
        _widgetId = [PBString(spec[@"id"], @"") copy];
        _widgetType = [PBString(spec[@"type"], @"unknown") copy];
        _options = PBDict(spec[@"options"]) ?: @{};
        _theme = theme;
        _client = client;

        self.clipsToBounds = YES;
        self.layer.cornerRadius = 12.0f;
        self.layer.borderWidth = 1.0f;

        _headerLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _headerLabel.font = [PBTheme boldFontOfSize:11.0f];
        _headerLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_headerLabel];

        _subHeaderLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _subHeaderLabel.font = [PBTheme regularFontOfSize:10.5f];
        _subHeaderLabel.textAlignment = NSTextAlignmentRight;
        _subHeaderLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_subHeaderLabel];

        [self applyTheme:theme];
    }
    return self;
}

- (void)applyTheme:(PBTheme *)theme {
    self.theme = theme;
    self.backgroundColor = theme.cardColor;
    self.layer.borderColor = theme.borderColor.CGColor;
    self.headerLabel.textColor = theme.mutedColor;
    self.subHeaderLabel.textColor = theme.dimColor;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    if (self.hidesHeader) {
        self.headerLabel.hidden = YES;
        self.subHeaderLabel.hidden = YES;
    } else {
        self.headerLabel.hidden = NO;
        self.subHeaderLabel.hidden = NO;
        CGFloat pad = 12.0f;
        CGFloat half = (w - pad * 2.0f) * 0.52f;
        self.headerLabel.frame = CGRectMake(pad, 9.0f, half, 15.0f);
        self.subHeaderLabel.frame = CGRectMake(pad + half, 9.0f, (w - pad * 2.0f) - half, 15.0f);
    }
}

- (CGRect)contentBounds {
    CGFloat pad = 12.0f;
    CGFloat top = self.hidesHeader ? pad : 28.0f;
    return CGRectMake(pad, top, MAX(0, self.bounds.size.width - pad * 2.0f), MAX(0, self.bounds.size.height - top - pad));
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {}
- (void)tickSecond {}

@end

#pragma mark - 1. PBClockWidgetView

@interface PBClockWidgetView ()
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UILabel *dateLabel;
@property (nonatomic, strong) UILabel *metaLabel;
@property (nonatomic, strong) UIView *statusDot;
@property (nonatomic, assign) BOOL showSeconds;
@property (nonatomic, assign) BOOL hour12;
@property (nonatomic, strong) NSDateFormatter *timeFmt;
@property (nonatomic, strong) NSDateFormatter *dateFmt;
@property (nonatomic, copy) NSString *weatherLine;
@property (nonatomic, copy) NSString *hostLine;
@property (nonatomic, assign) BOOL onlineState;
@end

@implementation PBClockWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.hidesHeader = YES;
        _showSeconds = YES;
        _hour12 = NO;

        _timeFmt = [[NSDateFormatter alloc] init];
        _timeFmt.dateFormat = @"HH:mm:ss";
        _dateFmt = [[NSDateFormatter alloc] init];
        _dateFmt.dateFormat = @"EEEE, d. MMMM";

        _timeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _timeLabel.textColor = theme.textColor;
        _timeLabel.adjustsFontSizeToFitWidth = YES;
        _timeLabel.minimumScaleFactor = 0.4f;
        [self addSubview:_timeLabel];

        _dateLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _dateLabel.textColor = theme.mutedColor;
        _dateLabel.adjustsFontSizeToFitWidth = YES;
        _dateLabel.minimumScaleFactor = 0.6f;
        [self addSubview:_dateLabel];

        _statusDot = [[UIView alloc] initWithFrame:CGRectZero];
        _statusDot.layer.cornerRadius = 4.0f;
        _statusDot.backgroundColor = theme.dimColor;
        [self addSubview:_statusDot];

        _metaLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _metaLabel.textColor = theme.mutedColor;
        _metaLabel.font = [PBTheme regularFontOfSize:14.0f];
        _metaLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_metaLabel];

        [self tickSecond];
    }
    return self;
}

- (void)applyTheme:(PBTheme *)theme {
    [super applyTheme:theme];
    self.timeLabel.textColor = theme.textColor;
    self.dateLabel.textColor = theme.mutedColor;
    self.metaLabel.textColor = theme.mutedColor;
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *display = PBDict(snapshot.config[@"display"]);
    BOOL showSec = PBBool(display[@"showSeconds"], YES);
    BOOL h12 = PBBool(display[@"hour12"], NO);
    if (showSec != self.showSeconds || h12 != self.hour12) {
        self.showSeconds = showSec;
        self.hour12 = h12;
        if (h12) self.timeFmt.dateFormat = showSec ? @"h:mm:ss a" : @"h:mm a";
        else self.timeFmt.dateFormat = showSec ? @"HH:mm:ss" : @"HH:mm";
    }

    self.onlineState = snapshot.online;
    self.statusDot.backgroundColor = snapshot.online ? self.theme.okColor : self.theme.errColor;

    BOOL showStatus = PBBool(self.options[@"status"], YES);
    BOOL showWeather = PBBool(self.options[@"weather"], YES);

    NSMutableArray *parts = [NSMutableArray array];
    if (showStatus && snapshot.hostName.length > 0) {
        [parts addObject:[NSString stringWithFormat:@"%@%@", snapshot.hostName, snapshot.viaUSB ? @" (USB)" : @""]];
    }
    if (showWeather && snapshot.weather) {
        NSDictionary *cur = PBDict(snapshot.weather[@"current"]);
        NSNumber *temp = PBNumber(cur[@"temperature_2m"]);
        NSInteger code = PBInt(cur[@"weather_code"], -1);
        NSDictionary *wCfg = PBDict(snapshot.config[@"weather"]);
        NSString *city = PBString(wCfg[@"city"], @"");
        NSString *unit = [PBString(wCfg[@"unit"], @"celsius") isEqualToString:@"fahrenheit"] ? @"°F" : @"°C";
        if (temp) {
            NSString *desc = (code >= 0) ? PBWeatherDescription(code) : @"";
            if (city.length > 0) {
                [parts addObject:[NSString stringWithFormat:@"%@ %.0f%@ · %@", city, temp.doubleValue, unit, desc]];
            } else {
                [parts addObject:[NSString stringWithFormat:@"%.0f%@ · %@", temp.doubleValue, unit, desc]];
            }
        }
    }
    self.metaLabel.text = [parts componentsJoinedByString:@"  ·  "];
    self.statusDot.hidden = !showStatus;
    [self tickSecond];
}

- (void)tickSecond {
    NSDate *now = [NSDate date];
    self.timeLabel.text = [self.timeFmt stringFromDate:now];
    self.dateLabel.text = [self.dateFmt stringFromDate:now];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    CGFloat timeSize = MAX(28.0f, MIN(b.size.height * 0.44f, b.size.width * 0.21f));
    self.timeLabel.font = [PBTheme monoBoldFontOfSize:timeSize];
    self.dateLabel.font = [PBTheme mediumFontOfSize:MAX(13.0f, MIN(22.0f, b.size.height * 0.12f))];
    self.metaLabel.font = [PBTheme regularFontOfSize:MAX(12.0f, MIN(16.0f, b.size.height * 0.095f))];

    CGFloat timeH = timeSize * 1.15f;
    CGFloat dateH = self.dateLabel.font.lineHeight + 4.0f;
    CGFloat metaH = 22.0f;
    CGFloat totalH = timeH + dateH + (self.metaLabel.text.length > 0 ? metaH + 8.0f : 0.0f);
    CGFloat y = b.origin.y + MAX(0.0f, (b.size.height - totalH) * 0.45f);

    self.timeLabel.frame = CGRectMake(b.origin.x, y, b.size.width, timeH);
    y += timeH;
    self.dateLabel.frame = CGRectMake(b.origin.x, y, b.size.width, dateH);
    y += dateH + 8.0f;

    CGFloat dotX = b.origin.x;
    if (!self.statusDot.hidden) {
        self.statusDot.frame = CGRectMake(dotX, y + 6.0f, 8.0f, 8.0f);
        dotX += 14.0f;
    }
    self.metaLabel.frame = CGRectMake(dotX, y, MAX(0, CGRectGetMaxX(b) - dotX), metaH);
}

@end

#pragma mark - 2. PBStatWidgetView (stat, gauge, battery, gpu)

@interface PBStatWidgetView ()
@property (nonatomic, strong) UILabel *valueLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) UIView *barTrack;
@property (nonatomic, strong) UIView *barFill;
@property (nonatomic, strong) PBRingGaugeCanvas *ringCanvas;
@property (nonatomic, assign) double lastPct;
@end

@implementation PBStatWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        _lastPct = -1.0;

        _ringCanvas = [[PBRingGaugeCanvas alloc] initWithFrame:CGRectZero];
        [self addSubview:_ringCanvas];

        _valueLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _valueLabel.textColor = theme.textColor;
        _valueLabel.adjustsFontSizeToFitWidth = YES;
        _valueLabel.minimumScaleFactor = 0.45f;
        _valueLabel.text = @"--";
        [self addSubview:_valueLabel];

        _subLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _subLabel.textColor = theme.mutedColor;
        _subLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_subLabel];

        _barTrack = [[UIView alloc] initWithFrame:CGRectZero];
        _barTrack.backgroundColor = [UIColor colorWithWhite:1.0f alpha:0.09f];
        _barTrack.layer.cornerRadius = 3.0f;
        [self addSubview:_barTrack];

        _barFill = [[UIView alloc] initWithFrame:CGRectZero];
        _barFill.layer.cornerRadius = 3.0f;
        [_barTrack addSubview:_barFill];
    }
    return self;
}

- (NSString *)metricKey {
    if ([self.widgetType isEqualToString:@"battery"] || [self.widgetType isEqualToString:@"chargecare"]) return @"battery";
    if ([self.widgetType isEqualToString:@"gpu"]) return @"gpu";
    return PBString(self.options[@"metric"], @"cpu");
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSString *title = nil, *val = nil, *sub = nil;
    double pct = -1.0;
    UIColor *color = nil;
    PBExtractMetric([self metricKey], snapshot, self.theme, &title, &val, &sub, &pct, &color);

    self.headerLabel.text = title;
    self.headerLabel.textColor = color;
    self.valueLabel.text = val;
    self.subLabel.text = sub;
    self.lastPct = pct;

    self.barFill.backgroundColor = color;
    self.ringCanvas.fillColor = color;
    self.ringCanvas.trackColor = [UIColor colorWithWhite:1.0f alpha:0.10f];
    self.ringCanvas.fraction = (pct >= 0) ? (CGFloat)(pct / 100.0) : 0.0f;

    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    if (self.isGauge) {
        self.barTrack.hidden = YES;
        self.ringCanvas.hidden = NO;
        CGFloat subH = (self.subLabel.text.length > 0) ? 16.0f : 0.0f;
        CGFloat availH = MAX(24.0f, b.size.height - subH - 2.0f);
        CGFloat side = MIN(b.size.width, availH);
        CGRect ringFrame = CGRectMake(b.origin.x + (b.size.width - side) * 0.5f,
                                      b.origin.y + (availH - side) * 0.5f, side, side);
        self.ringCanvas.frame = ringFrame;
        self.valueLabel.textAlignment = NSTextAlignmentCenter;
        self.valueLabel.font = [PBTheme monoBoldFontOfSize:MAX(14.0f, MIN(32.0f, side * 0.28f))];
        self.valueLabel.frame = CGRectInset(ringFrame, side * 0.16f, side * 0.25f);
        self.subLabel.textAlignment = NSTextAlignmentCenter;
        self.subLabel.font = [PBTheme regularFontOfSize:11.0f];
        self.subLabel.frame = CGRectMake(b.origin.x, CGRectGetMaxY(b) - subH, b.size.width, subH);
    } else {
        self.ringCanvas.hidden = YES;
        self.valueLabel.textAlignment = NSTextAlignmentLeft;
        self.subLabel.textAlignment = NSTextAlignmentLeft;

        BOOL hasBar = (self.lastPct >= 0.0);
        self.barTrack.hidden = !hasBar;

        CGFloat valSize = MAX(20.0f, MIN(42.0f, b.size.height * 0.48f));
        self.valueLabel.font = [PBTheme monoBoldFontOfSize:valSize];
        self.subLabel.font = [PBTheme regularFontOfSize:MAX(11.0f, MIN(14.0f, b.size.height * 0.17f))];

        CGFloat barH = hasBar ? 6.0f : 0.0f;
        CGFloat subH = 18.0f;
        CGFloat valH = MAX(24.0f, b.size.height - subH - (hasBar ? barH + 10.0f : 4.0f));

        self.valueLabel.frame = CGRectMake(b.origin.x, b.origin.y, b.size.width, valH);
        self.subLabel.frame = CGRectMake(b.origin.x, CGRectGetMaxY(b) - subH - (hasBar ? barH + 6.0f : 0.0f), b.size.width, subH);
        if (hasBar) {
            CGFloat y = CGRectGetMaxY(b) - barH;
            self.barTrack.frame = CGRectMake(b.origin.x, y, b.size.width, barH);
            CGFloat fillW = b.size.width * (CGFloat)(MAX(0.0, MIN(100.0, self.lastPct)) / 100.0);
            self.barFill.frame = CGRectMake(0, 0, fillW, barH);
        }
    }
}

@end

#pragma mark - 3. PBChartWidgetView

@interface PBChartWidgetView ()
@property (nonatomic, strong) PBLineChartCanvas *canvas;
@property (nonatomic, copy) NSArray *metrics;
@end

@implementation PBChartWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        NSArray *m = PBArray(self.options[@"metrics"]);
        if (m.count == 0) {
            NSString *single = PBString(self.options[@"metric"], @"cpu");
            m = @[ single ];
        }
        _metrics = m;

        _canvas = [[PBLineChartCanvas alloc] initWithFrame:CGRectZero];
        [self addSubview:_canvas];
    }
    return self;
}

- (UIColor *)colorForMetric:(NSString *)m {
    NSString *k = [m lowercaseString];
    if ([k isEqualToString:@"cpu"]) return self.theme.cpuColor;
    if ([k isEqualToString:@"gpu"]) return self.theme.gpuColor;
    if ([k isEqualToString:@"ram"]) return self.theme.ramColor;
    if ([k isEqualToString:@"down"] || [k isEqualToString:@"net"]) return self.theme.netColor;
    if ([k isEqualToString:@"up"]) return self.theme.upColor;
    if ([k isEqualToString:@"cputemp"]) return self.theme.cpuTempColor;
    if ([k isEqualToString:@"gputemp"]) return self.theme.gpuTempColor;
    if ([k isEqualToString:@"ping"]) return self.theme.pingColor;
    return self.theme.accentColor;
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSMutableArray *titles = [NSMutableArray array];
    NSMutableArray *latest = [NSMutableArray array];
    NSMutableArray *arrays = [NSMutableArray array];
    NSMutableArray *colors = [NSMutableArray array];
    BOOL allPercent = YES;

    for (id item in self.metrics) {
        NSString *m = [PBString(item, @"cpu") lowercaseString];
        NSString *title = nil, *val = nil, *sub = nil;
        double pct = -1.0;
        UIColor *col = nil;
        PBExtractMetric(m, snapshot, self.theme, &title, &val, &sub, &pct, &col);
        [titles addObject:title];
        [latest addObject:val];
        [arrays addObject:[snapshot historyForKey:m]];
        [colors addObject:[self colorForMetric:m]];
        if (!([m isEqualToString:@"cpu"] || [m isEqualToString:@"gpu"] || [m isEqualToString:@"ram"] || [m isEqualToString:@"swap"])) {
            allPercent = NO;
        }
    }

    self.headerLabel.text = [titles componentsJoinedByString:@" · "];
    self.headerLabel.textColor = colors.firstObject ?: self.theme.mutedColor;
    self.subHeaderLabel.text = [latest componentsJoinedByString:@" · "];
    self.subHeaderLabel.textColor = self.theme.textColor;

    self.canvas.seriesArrays = arrays;
    self.canvas.seriesColors = colors;
    self.canvas.maxY = allPercent ? 100.0 : 0.0;
    self.canvas.gridColor = self.theme.borderColor;
    [self.canvas setNeedsDisplay];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.canvas.frame = [self contentBounds];
}

@end

#pragma mark - 4. PBMetersWidgetView

@interface PBMetersWidgetView ()
@property (nonatomic, strong) NSMutableArray *rowViews;
@end

@implementation PBMetersWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"METERS";
        _rowViews = [NSMutableArray array];
    }
    return self;
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *pc = PBDict(snapshot.state[@"pc"]);
    NSDictionary *gpu = PBDict(pc[@"gpu"]);
    NSMutableArray *items = [NSMutableArray array];

    NSNumber *cpu = PBNumber(pc[@"cpu"]);
    if (cpu) {
        NSNumber *t = PBNumber(pc[@"cpuTemp"]);
        NSString *r = t ? [NSString stringWithFormat:@"%.0f%% · %.0f°C", cpu.doubleValue, t.doubleValue]
                        : [NSString stringWithFormat:@"%.0f%%", cpu.doubleValue];
        [items addObject:@{ @"l": @"CPU", @"r": r, @"p": @(cpu.doubleValue), @"c": self.theme.cpuColor }];
    }
    NSNumber *gu = PBNumber(gpu[@"util"]);
    if (gu) {
        NSNumber *t = PBNumber(gpu[@"temp"]);
        NSString *r = t ? [NSString stringWithFormat:@"%.0f%% · %.0f°C", gu.doubleValue, t.doubleValue]
                        : [NSString stringWithFormat:@"%.0f%%", gu.doubleValue];
        [items addObject:@{ @"l": @"GPU", @"r": r, @"p": @(gu.doubleValue), @"c": self.theme.gpuColor }];
    }
    double ramU = PBDouble(pc[@"ramUsedGb"], -1), ramT = PBDouble(pc[@"ramTotalGb"], 0);
    if (ramU >= 0 && ramT > 0) {
        double p = (ramU / ramT) * 100.0;
        [items addObject:@{ @"l": @"RAM", @"r": [NSString stringWithFormat:@"%.1f / %.0f GB", ramU, ramT], @"p": @(p), @"c": self.theme.ramColor }];
    }
    for (id dObj in PBArray(pc[@"disks"])) {
        if (items.count >= 6) break;
        NSDictionary *d = PBDict(dObj);
        double u = PBDouble(d[@"usedGb"], 0), t = PBDouble(d[@"totalGb"], 0);
        if (t > 0) {
            double p = (u / t) * 100.0;
            [items addObject:@{
                @"l": PBString(d[@"name"], @"Disk"),
                @"r": [NSString stringWithFormat:@"%.0f / %.0f GB", u, t],
                @"p": @(p),
                @"c": self.theme.infoColor
            }];
        }
    }

    while (self.rowViews.count < items.count) {
        UIView *row = [[UIView alloc] initWithFrame:CGRectZero];
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
        l.tag = 1;
        l.font = [PBTheme boldFontOfSize:12.0f];
        UILabel *r = [[UILabel alloc] initWithFrame:CGRectZero];
        r.tag = 2;
        r.font = [PBTheme monoFontOfSize:11.5f];
        r.textAlignment = NSTextAlignmentRight;
        UIView *track = [[UIView alloc] initWithFrame:CGRectZero];
        track.tag = 3;
        track.backgroundColor = [UIColor colorWithWhite:1.0f alpha:0.09f];
        track.layer.cornerRadius = 3.0f;
        UIView *fill = [[UIView alloc] initWithFrame:CGRectZero];
        fill.tag = 4;
        fill.layer.cornerRadius = 3.0f;
        [track addSubview:fill];
        [row addSubview:l];
        [row addSubview:r];
        [row addSubview:track];
        [self addSubview:row];
        [self.rowViews addObject:row];
    }

    for (NSUInteger i = 0; i < self.rowViews.count; i++) {
        UIView *row = self.rowViews[i];
        if (i >= items.count) {
            row.hidden = YES;
            continue;
        }
        row.hidden = NO;
        NSDictionary *it = items[i];
        UILabel *l = (UILabel *)[row viewWithTag:1];
        UILabel *r = (UILabel *)[row viewWithTag:2];
        UIView *track = [row viewWithTag:3];
        UIView *fill = [track viewWithTag:4];
        l.text = it[@"l"];
        l.textColor = self.theme.textColor;
        r.text = it[@"r"];
        r.textColor = self.theme.mutedColor;
        fill.backgroundColor = it[@"c"];
        row.accessibilityValue = [it[@"p"] stringValue];
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    NSUInteger vis = 0;
    for (UIView *v in self.rowViews) if (!v.hidden) vis++;
    if (vis == 0) return;

    CGFloat rowH = MIN(34.0f, b.size.height / (CGFloat)vis);
    CGFloat y = b.origin.y;
    for (UIView *row in self.rowViews) {
        if (row.hidden) continue;
        row.frame = CGRectMake(b.origin.x, y, b.size.width, rowH - 2.0f);
        UIView *l = [row viewWithTag:1];
        UIView *r = [row viewWithTag:2];
        UIView *track = [row viewWithTag:3];
        UIView *fill = [track viewWithTag:4];
        l.frame = CGRectMake(0, 0, b.size.width * 0.42f, 16.0f);
        r.frame = CGRectMake(b.size.width * 0.42f, 0, b.size.width * 0.58f, 16.0f);
        track.frame = CGRectMake(0, 19.0f, b.size.width, 6.0f);
        double p = [row.accessibilityValue doubleValue];
        fill.frame = CGRectMake(0, 0, b.size.width * (CGFloat)(MAX(0.0, MIN(100.0, p)) / 100.0), 6.0f);
        y += rowH;
    }
}

@end

#pragma mark - 5. PBMediaWidgetView

@interface PBMediaWidgetView ()
@property (nonatomic, strong) UIImageView *artView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UIView *progTrack;
@property (nonatomic, strong) UIView *progFill;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UIButton *prevBtn;
@property (nonatomic, strong) UIButton *playBtn;
@property (nonatomic, strong) UIButton *nextBtn;
@property (nonatomic, strong) UIButton *muteBtn;
@property (nonatomic, strong) UIButton *playerBtn;
@property (nonatomic, assign) double progFraction;
@end

@implementation PBMediaWidgetView

- (UIButton *)makeControlButton:(NSString *)title action:(SEL)sel {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:self.theme.textColor forState:UIControlStateNormal];
    btn.titleLabel.font = [PBTheme boldFontOfSize:17.0f];
    btn.backgroundColor = self.theme.cardHighlightColor;
    btn.layer.cornerRadius = 8.0f;
    [btn addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"NOW PLAYING";

        _artView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _artView.contentMode = UIViewContentModeScaleAspectFill;
        _artView.clipsToBounds = YES;
        _artView.layer.cornerRadius = 8.0f;
        _artView.backgroundColor = [UIColor colorWithWhite:1.0f alpha:0.06f];
        [self addSubview:_artView];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.font = [PBTheme boldFontOfSize:18.0f];
        _titleLabel.textColor = theme.textColor;
        _titleLabel.text = @"Nothing playing";
        [self addSubview:_titleLabel];

        _artistLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _artistLabel.font = [PBTheme regularFontOfSize:13.5f];
        _artistLabel.textColor = theme.mutedColor;
        [self addSubview:_artistLabel];

        _progTrack = [[UIView alloc] initWithFrame:CGRectZero];
        _progTrack.backgroundColor = [UIColor colorWithWhite:1.0f alpha:0.12f];
        _progTrack.layer.cornerRadius = 2.0f;
        [self addSubview:_progTrack];

        _progFill = [[UIView alloc] initWithFrame:CGRectZero];
        _progFill.backgroundColor = theme.accentColor;
        _progFill.layer.cornerRadius = 2.0f;
        [_progTrack addSubview:_progFill];

        _timeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _timeLabel.font = [PBTheme monoFontOfSize:10.5f];
        _timeLabel.textColor = theme.dimColor;
        [self addSubview:_timeLabel];

        _prevBtn = [self makeControlButton:@"<<" action:@selector(onPrev)];
        _playBtn = [self makeControlButton:@"Play" action:@selector(onPlayPause)];
        _nextBtn = [self makeControlButton:@">>" action:@selector(onNext)];
        _muteBtn = [self makeControlButton:@"Vol" action:@selector(onMute)];
        _playerBtn = [self makeControlButton:@"⇄" action:@selector(onSwitchPlayer)];
        _playerBtn.titleLabel.font = [PBTheme boldFontOfSize:13.0f];
        _playerBtn.hidden = YES;
        [self addSubview:_prevBtn];
        [self addSubview:_playBtn];
        [self addSubview:_nextBtn];
        [self addSubview:_muteBtn];
        [self addSubview:_playerBtn];
    }
    return self;
}

- (void)onPrev { [self.client postJSON:@"/api/media/prev" body:nil completion:nil]; }
- (void)onPlayPause { [self.client postJSON:@"/api/media/playpause" body:nil completion:nil]; }
- (void)onNext { [self.client postJSON:@"/api/media/next" body:nil completion:nil]; }
- (void)onMute { [self.client postJSON:@"/api/volume?op=mute" body:nil completion:nil]; }
- (void)onSwitchPlayer {
    [self.client postJSON:@"/api/media/select?step=1" body:nil completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (status == 200) {
                [[NSNotificationCenter defaultCenter] postNotificationName:PBRefreshFeedNotification object:nil userInfo:@{ @"feed": @"media" }];
            }
        });
    }];
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *m = PBDict(snapshot.media) ?: PBDict(snapshot.state[@"media"]);
    NSDictionary *audio = PBDict(snapshot.state[@"audio"]);

    NSString *title = PBString(m[@"title"], @"");
    NSString *artist = PBString(m[@"artist"], @"");
    NSString *app = PBString(m[@"app"], @"");
    BOOL playing = PBBool(m[@"playing"], NO);
    NSArray *players = PBArray(m[@"players"]);
    self.playerBtn.hidden = (players.count <= 1);

    self.subHeaderLabel.text = app;
    self.titleLabel.text = title.length > 0 ? title : @"Nothing playing";
    self.artistLabel.text = artist;
    self.artView.image = snapshot.albumArt;
    [self.playBtn setTitle:(playing ? @"Pause" : @"Play") forState:UIControlStateNormal];

    BOOL muted = PBBool(audio[@"muted"], NO);
    NSInteger vol = PBInt(audio[@"volume"], -1);
    NSString *volText = muted ? @"Mute" : (vol >= 0 ? [NSString stringWithFormat:@"%ld%%", (long)vol] : @"Vol");
    [self.muteBtn setTitle:volText forState:UIControlStateNormal];
    [self.muteBtn setTitleColor:(muted ? self.theme.errColor : self.theme.textColor) forState:UIControlStateNormal];

    long long pos = PBLongLong(m[@"posMs"], 0) + (playing ? PBLongLong(m[@"ageMs"], 0) : 0);
    long long dur = PBLongLong(m[@"durMs"], 0);
    if (dur > 0) {
        self.progFraction = MAX(0.0, MIN(1.0, (double)pos / (double)dur));
        self.timeLabel.text = [NSString stringWithFormat:@"%@ / %@", PBFormatDurationMs(pos), PBFormatDurationMs(dur)];
    } else {
        self.progFraction = 0.0;
        self.timeLabel.text = @"";
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    CGFloat btnH = MIN(38.0f, MAX(28.0f, b.size.height * 0.22f));
    CGFloat topH = MAX(40.0f, b.size.height - btnH - 26.0f);
    CGFloat artSide = (b.size.width > 240.0f) ? MIN(topH, 108.0f) : 0.0f;

    if (artSide > 0) {
        self.artView.hidden = NO;
        self.artView.frame = CGRectMake(b.origin.x, b.origin.y, artSide, artSide);
    } else {
        self.artView.hidden = YES;
    }

    CGFloat tx = b.origin.x + (artSide > 0 ? artSide + 12.0f : 0.0f);
    CGFloat tw = MAX(20.0f, CGRectGetMaxX(b) - tx);
    self.titleLabel.frame = CGRectMake(tx, b.origin.y + 4.0f, tw, 24.0f);
    self.artistLabel.frame = CGRectMake(tx, b.origin.y + 30.0f, tw, 20.0f);
    self.timeLabel.frame = CGRectMake(tx, b.origin.y + 52.0f, tw, 15.0f);

    CGFloat progY = CGRectGetMaxY(b) - btnH - 14.0f;
    self.progTrack.frame = CGRectMake(b.origin.x, progY, b.size.width, 4.0f);
    self.progFill.frame = CGRectMake(0, 0, b.size.width * (CGFloat)self.progFraction, 4.0f);

    CGFloat btnY = CGRectGetMaxY(b) - btnH;
    CGFloat gap = 8.0f;
    BOOL showSwitch = !self.playerBtn.hidden;
    CGFloat switchW = showSwitch ? 34.0f : 0.0f;
    CGFloat mainW = b.size.width - (showSwitch ? (switchW + gap) : 0.0f);
    CGFloat bw = (mainW - gap * 3.0f) / 4.0f;
    self.prevBtn.frame = CGRectMake(b.origin.x, btnY, bw, btnH);
    self.playBtn.frame = CGRectMake(b.origin.x + (bw + gap) * 1.0f, btnY, bw, btnH);
    self.nextBtn.frame = CGRectMake(b.origin.x + (bw + gap) * 2.0f, btnY, bw, btnH);
    self.muteBtn.frame = CGRectMake(b.origin.x + (bw + gap) * 3.0f, btnY, bw, btnH);
    if (showSwitch) {
        self.playerBtn.frame = CGRectMake(CGRectGetMaxX(b) - switchW, btnY, switchW, btnH);
    }
}

@end

#pragma mark - 6. PBVolumeWidgetView

@interface PBVolumeWidgetView ()
@property (nonatomic, strong) UILabel *pctLabel;
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, strong) UIButton *muteBtn;
@property (nonatomic, assign) BOOL dragging;
@end

@implementation PBVolumeWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"VOLUME";
        _pctLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _pctLabel.font = [PBTheme monoBoldFontOfSize:26.0f];
        _pctLabel.textColor = theme.textColor;
        _pctLabel.textAlignment = NSTextAlignmentCenter;
        _pctLabel.text = @"--";
        [self addSubview:_pctLabel];

        _slider = [[UISlider alloc] initWithFrame:CGRectZero];
        _slider.minimumValue = 0.0f;
        _slider.maximumValue = 100.0f;
        _slider.minimumTrackTintColor = theme.accentColor;
        [_slider addTarget:self action:@selector(onSlideStart) forControlEvents:UIControlEventTouchDown];
        [_slider addTarget:self action:@selector(onSlideEnd) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [_slider addTarget:self action:@selector(onSlideChanged) forControlEvents:UIControlEventValueChanged];
        [self addSubview:_slider];

        _muteBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [_muteBtn setTitle:@"Mute" forState:UIControlStateNormal];
        [_muteBtn setTitleColor:theme.textColor forState:UIControlStateNormal];
        _muteBtn.backgroundColor = theme.cardHighlightColor;
        _muteBtn.layer.cornerRadius = 8.0f;
        [_muteBtn addTarget:self action:@selector(onMute) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_muteBtn];
    }
    return self;
}

- (void)onSlideStart { self.dragging = YES; }
- (void)onSlideChanged {
    self.pctLabel.text = [NSString stringWithFormat:@"%.0f%%", self.slider.value];
}
- (void)onSlideEnd {
    self.dragging = NO;
    NSInteger level = (NSInteger)roundf(self.slider.value);
    NSString *path = [NSString stringWithFormat:@"/api/volume?level=%ld", (long)level];
    [self.client postJSON:path body:nil completion:nil];
}
- (void)onMute {
    [self.client postJSON:@"/api/volume?op=mute" body:nil completion:nil];
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *audio = PBDict(snapshot.state[@"audio"]);
    if (!audio) return;
    NSInteger vol = PBInt(audio[@"volume"], 0);
    BOOL muted = PBBool(audio[@"muted"], NO);
    if (!self.dragging) {
        self.slider.value = (float)vol;
        self.pctLabel.text = [NSString stringWithFormat:@"%ld%%", (long)vol];
    }
    [self.muteBtn setTitle:(muted ? @"Unmute" : @"Mute") forState:UIControlStateNormal];
    [self.muteBtn setTitleColor:(muted ? self.theme.errColor : self.theme.textColor) forState:UIControlStateNormal];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    self.pctLabel.frame = CGRectMake(b.origin.x, b.origin.y, b.size.width, 32.0f);
    self.slider.frame = CGRectMake(b.origin.x, b.origin.y + 38.0f, b.size.width, 32.0f);
    self.muteBtn.frame = CGRectMake(b.origin.x, CGRectGetMaxY(b) - 34.0f, b.size.width, 34.0f);
}

@end

#pragma mark - 7. PBShortcutsWidgetView

@interface PBShortcutsWidgetView ()
@property (nonatomic, strong) NSMutableArray *buttons;
@property (nonatomic, copy) NSArray *shortcuts;
@property (nonatomic, copy) NSString *lastSig;
@end

@implementation PBShortcutsWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"SHORTCUTS";
        _buttons = [NSMutableArray array];
    }
    return self;
}

- (void)rebuildButtons:(NSArray *)list {
    for (UIButton *b in self.buttons) [b removeFromSuperview];
    [self.buttons removeAllObjects];
    self.shortcuts = list;

    for (NSUInteger i = 0; i < list.count; i++) {
        NSDictionary *sc = PBDict(list[i]);
        if (!sc) continue;
        NSString *icon = PBString(sc[@"icon"], @"");
        NSString *label = PBString(sc[@"label"], PBString(sc[@"id"], @"Key"));
        UIColor *tint = [PBTheme colorFromHex:PBString(sc[@"color"], @"") fallback:self.theme.accentColor];

        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.tag = (NSInteger)i;
        btn.backgroundColor = [tint colorWithAlphaComponent:0.18f];
        btn.layer.borderColor = [tint colorWithAlphaComponent:0.55f].CGColor;
        btn.layer.borderWidth = 1.0f;
        btn.layer.cornerRadius = 10.0f;
        btn.titleLabel.numberOfLines = 2;
        btn.titleLabel.textAlignment = NSTextAlignmentCenter;
        btn.titleLabel.font = [PBTheme mediumFontOfSize:13.0f];
        NSString *title = icon.length > 0 ? [NSString stringWithFormat:@"%@\n%@", icon, label] : label;
        [btn setTitle:title forState:UIControlStateNormal];
        [btn setTitleColor:self.theme.textColor forState:UIControlStateNormal];
        [btn addTarget:self action:@selector(onTapShortcut:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:btn];
        [self.buttons addObject:btn];
    }
    [self setNeedsLayout];
}

- (void)onTapShortcut:(UIButton *)sender {
    NSUInteger idx = (NSUInteger)sender.tag;
    if (idx >= self.shortcuts.count) return;
    NSDictionary *sc = PBDict(self.shortcuts[idx]);
    NSString *scId = PBString(sc[@"id"], @"");
    if (scId.length == 0) return;

    // Quick visual feedback
    sender.alpha = 0.45f;
    [UIView animateWithDuration:0.25 animations:^{ sender.alpha = 1.0f; }];

    NSString *path = [NSString stringWithFormat:@"/api/run/%@", PBPercentEncodeQueryValue(scId)];
    [self.client postJSON:path body:nil completion:nil];
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSArray *all = PBArray(snapshot.config[@"shortcuts"]) ?: @[];
    NSArray *onlyIds = PBArray(self.options[@"ids"]);
    NSMutableArray *filtered = [NSMutableArray array];
    if (onlyIds.count > 0) {
        for (id wanted in onlyIds) {
            NSString *wid = PBString(wanted, @"");
            for (id item in all) {
                if ([PBString(PBDict(item)[@"id"], @"") isEqualToString:wid]) {
                    [filtered addObject:item];
                    break;
                }
            }
        }
    } else {
        [filtered addObjectsFromArray:all];
    }

    NSString *sig = [NSString stringWithFormat:@"%lu", (unsigned long)filtered.count];
    for (id item in filtered) {
        NSDictionary *d = PBDict(item);
        if (!d) continue;
        sig = [sig stringByAppendingFormat:@"|%@:%@", PBString(d[@"id"], @""), PBString(d[@"label"], @"")];
    }
    if (![sig isEqualToString:self.lastSig]) {
        self.lastSig = sig;
        [self rebuildButtons:filtered];
    }

    // Highlight active toggles from state.toggles
    NSDictionary *toggles = PBDict(snapshot.state[@"toggles"]);
    for (UIButton *btn in self.buttons) {
        NSUInteger idx = (NSUInteger)btn.tag;
        if (idx >= self.shortcuts.count) continue;
        NSDictionary *sc = PBDict(self.shortcuts[idx]);
        NSString *scId = PBString(sc[@"id"], @"");
        BOOL active = PBBool(toggles[scId], NO);
        UIColor *tint = [PBTheme colorFromHex:PBString(sc[@"color"], @"") fallback:self.theme.accentColor];
        btn.backgroundColor = [tint colorWithAlphaComponent:(active ? 0.42f : 0.16f)];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    if (self.buttons.count == 0) return;

    NSInteger cols = MAX(1, PBInt(self.options[@"columns"], 4));
    if (b.size.width < 320.0f && cols > 3) cols = 3;
    NSInteger rows = (NSInteger)((self.buttons.count + (NSUInteger)cols - 1) / (NSUInteger)cols);
    CGFloat gap = 8.0f;
    CGFloat cellW = (b.size.width - gap * (cols - 1)) / (CGFloat)cols;
    CGFloat cellH = (b.size.height - gap * (rows - 1)) / (CGFloat)MAX(1, rows);

    for (NSUInteger i = 0; i < self.buttons.count; i++) {
        NSInteger col = (NSInteger)(i % (NSUInteger)cols);
        NSInteger row = (NSInteger)(i / (NSUInteger)cols);
        UIButton *btn = self.buttons[i];
        btn.frame = CGRectMake(b.origin.x + col * (cellW + gap),
                               b.origin.y + row * (cellH + gap),
                               cellW, cellH);
    }
}

@end

#pragma mark - 8. PBQuotasWidgetView

@interface PBQuotasWidgetView ()
@property (nonatomic, strong) NSMutableArray *rows;
@property (nonatomic, strong) PBRingGaugeCanvas *ringCanvas;
@property (nonatomic, strong) UILabel *ringPctLabel;
@property (nonatomic, strong) UILabel *ringSubLabel;
@property (nonatomic, strong) UILabel *emptyLabel;
@end

@implementation PBQuotasWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"AI QUOTAS";
        _rows = [NSMutableArray array];
        _ringCanvas = [[PBRingGaugeCanvas alloc] initWithFrame:CGRectZero];
        _ringPctLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _ringPctLabel.textAlignment = NSTextAlignmentCenter;
        _ringPctLabel.textColor = theme.textColor;
        _ringSubLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _ringSubLabel.textAlignment = NSTextAlignmentCenter;
        _ringSubLabel.textColor = theme.mutedColor;
        _ringSubLabel.font = [PBTheme regularFontOfSize:11.0f];

        _emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _emptyLabel.textAlignment = NSTextAlignmentCenter;
        _emptyLabel.textColor = theme.dimColor;
        _emptyLabel.font = [PBTheme regularFontOfSize:13.0f];
        _emptyLabel.text = @"No AI quotas configured";

        [self addSubview:_ringCanvas];
        [self addSubview:_ringPctLabel];
        [self addSubview:_ringSubLabel];
        [self addSubview:_emptyLabel];
    }
    return self;
}

- (UIColor *)colorForSeverity:(NSString *)sev pct:(double)pct {
    NSString *s = [sev lowercaseString] ?: @"";
    if ([s isEqualToString:@"crit"] || [s isEqualToString:@"err"] || pct >= 90.0) return self.theme.errColor;
    if ([s isEqualToString:@"warn"] || pct >= 70.0) return self.theme.warnColor;
    return self.theme.cpuColor;
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSArray *providers = PBArray(snapshot.quotas[@"providers"]) ?: @[];
    if (self.ringMode) {
        for (UIView *r in self.rows) r.hidden = YES;
        NSString *wantProv = [PBString(self.options[@"provider"], @"claude") lowercaseString];
        NSInteger wantLim = PBInt(self.options[@"limit"], 0);
        NSDictionary *foundProv = nil;
        for (id p in providers) {
            NSDictionary *pd = PBDict(p);
            if ([[PBString(pd[@"id"], @"") lowercaseString] isEqualToString:wantProv]) {
                foundProv = pd;
                break;
            }
        }
        if (!foundProv && providers.count > 0) foundProv = PBDict(providers[0]);
        NSArray *lims = PBArray(foundProv[@"limits"]);
        NSDictionary *lim = (wantLim >= 0 && (NSUInteger)wantLim < lims.count) ? PBDict(lims[(NSUInteger)wantLim]) : PBDict(lims.firstObject);
        if (foundProv && lim) {
            self.emptyLabel.hidden = YES;
            self.ringCanvas.hidden = NO;
            self.ringPctLabel.hidden = NO;
            self.ringSubLabel.hidden = NO;
            double pct = PBDouble(lim[@"percent"], 0.0);
            UIColor *col = [self colorForSeverity:PBString(lim[@"severity"], @"") pct:pct];
            self.headerLabel.text = [PBString(foundProv[@"name"], @"QUOTA") uppercaseString];
            self.headerLabel.textColor = col;
            self.ringCanvas.fillColor = col;
            self.ringCanvas.fraction = (CGFloat)(pct / 100.0);
            self.ringPctLabel.text = [NSString stringWithFormat:@"%.0f%%", pct];
            NSString *rst = PBString(lim[@"resetDescription"], @"");
            if (rst.length == 0) rst = PBFormatTimeRemaining(PBLongLong(lim[@"resetsAt"], 0));
            self.ringSubLabel.text = [NSString stringWithFormat:@"%@%@", PBString(lim[@"label"], @""), rst.length > 0 ? [@" · " stringByAppendingString:rst] : @""];
        } else {
            self.emptyLabel.hidden = NO;
            self.ringCanvas.hidden = YES;
            self.ringPctLabel.hidden = YES;
            self.ringSubLabel.hidden = YES;
        }
        [self setNeedsLayout];
        return;
    }

    self.ringCanvas.hidden = YES;
    self.ringPctLabel.hidden = YES;
    self.ringSubLabel.hidden = YES;

    NSMutableArray *flat = [NSMutableArray array];
    for (id pObj in providers) {
        NSDictionary *p = PBDict(pObj);
        NSString *pName = PBString(p[@"name"], @"AI");
        NSArray *lims = PBArray(p[@"limits"]);
        for (id lObj in lims) {
            if (flat.count >= 8) break;
            NSDictionary *l = PBDict(lObj);
            double pct = PBDouble(l[@"percent"], 0.0);
            NSString *rst = PBString(l[@"resetDescription"], @"");
            if (rst.length == 0) rst = PBFormatTimeRemaining(PBLongLong(l[@"resetsAt"], 0));
            [flat addObject:@{
                @"title": [NSString stringWithFormat:@"%@ · %@", pName, PBString(l[@"label"], @"Usage")],
                @"right": [NSString stringWithFormat:@"%.0f%%%@", pct, rst.length > 0 ? [NSString stringWithFormat:@" (%@)", rst] : @""],
                @"pct": @(pct),
                @"color": [self colorForSeverity:PBString(l[@"severity"], @"") pct:pct]
            }];
        }
    }

    self.emptyLabel.hidden = (flat.count > 0);
    while (self.rows.count < flat.count) {
        UIView *row = [[UIView alloc] initWithFrame:CGRectZero];
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero]; l.tag = 1; l.font = [PBTheme mediumFontOfSize:13.0f];
        UILabel *r = [[UILabel alloc] initWithFrame:CGRectZero]; r.tag = 2; r.font = [PBTheme monoFontOfSize:12.0f]; r.textAlignment = NSTextAlignmentRight;
        UIView *tr = [[UIView alloc] initWithFrame:CGRectZero]; tr.tag = 3; tr.backgroundColor = [UIColor colorWithWhite:1.0f alpha:0.09f]; tr.layer.cornerRadius = 3.0f;
        UIView *fl = [[UIView alloc] initWithFrame:CGRectZero]; fl.tag = 4; fl.layer.cornerRadius = 3.0f;
        [tr addSubview:fl]; [row addSubview:l]; [row addSubview:r]; [row addSubview:tr];
        [self addSubview:row];
        [self.rows addObject:row];
    }

    for (NSUInteger i = 0; i < self.rows.count; i++) {
        UIView *row = self.rows[i];
        if (i >= flat.count) { row.hidden = YES; continue; }
        row.hidden = NO;
        NSDictionary *it = flat[i];
        UILabel *l = (UILabel *)[row viewWithTag:1];
        UILabel *r = (UILabel *)[row viewWithTag:2];
        UIView *tr = [row viewWithTag:3];
        UIView *fl = [tr viewWithTag:4];
        l.text = it[@"title"]; l.textColor = self.theme.textColor;
        r.text = it[@"right"]; r.textColor = self.theme.mutedColor;
        fl.backgroundColor = it[@"color"];
        row.accessibilityValue = [it[@"pct"] stringValue];
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    self.emptyLabel.frame = b;
    if (self.ringMode) {
        CGFloat subH = 18.0f;
        CGFloat availH = MAX(24.0f, b.size.height - subH - 4.0f);
        CGFloat side = MIN(b.size.width, availH);
        CGRect rf = CGRectMake(b.origin.x + (b.size.width - side) * 0.5f, b.origin.y + (availH - side) * 0.5f, side, side);
        self.ringCanvas.frame = rf;
        self.ringPctLabel.font = [PBTheme monoBoldFontOfSize:MAX(15.0f, MIN(30.0f, side * 0.28f))];
        self.ringPctLabel.frame = CGRectInset(rf, side * 0.16f, side * 0.25f);
        self.ringSubLabel.frame = CGRectMake(b.origin.x, CGRectGetMaxY(b) - subH, b.size.width, subH);
        return;
    }

    NSUInteger vis = 0;
    for (UIView *v in self.rows) if (!v.hidden) vis++;
    if (vis == 0) return;
    CGFloat rowH = MIN(42.0f, b.size.height / (CGFloat)vis);
    CGFloat y = b.origin.y;
    for (UIView *row in self.rows) {
        if (row.hidden) continue;
        row.frame = CGRectMake(b.origin.x, y, b.size.width, rowH - 4.0f);
        [row viewWithTag:1].frame = CGRectMake(0, 0, b.size.width * 0.62f, 18.0f);
        [row viewWithTag:2].frame = CGRectMake(b.size.width * 0.62f, 0, b.size.width * 0.38f, 18.0f);
        UIView *tr = [row viewWithTag:3];
        tr.frame = CGRectMake(0, 21.0f, b.size.width, 7.0f);
        double pct = [row.accessibilityValue doubleValue];
        [tr viewWithTag:4].frame = CGRectMake(0, 0, b.size.width * (CGFloat)(MAX(0.0, MIN(100.0, pct)) / 100.0), 7.0f);
        y += rowH;
    }
}

@end

#pragma mark - 9. PBSessionsWidgetView

@interface PBSessionsWidgetView () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, copy) NSArray *sessions;
@property (nonatomic, strong) UILabel *emptyLabel;
@end

@implementation PBSessionsWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"AI SESSIONS";
        _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _tableView.backgroundColor = [UIColor clearColor];
        _tableView.separatorColor = theme.borderColor;
        _tableView.dataSource = self;
        _tableView.delegate = self;
        _tableView.rowHeight = 46.0f;
        _tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
        [self addSubview:_tableView];

        _emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _emptyLabel.textAlignment = NSTextAlignmentCenter;
        _emptyLabel.textColor = theme.dimColor;
        _emptyLabel.font = [PBTheme regularFontOfSize:13.0f];
        _emptyLabel.text = @"No active AI coding sessions";
        [self addSubview:_emptyLabel];
    }
    return self;
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSArray *rows = PBArray(snapshot.work[@"sessions"]) ?: @[];
    self.sessions = rows;
    self.subHeaderLabel.text = rows.count > 0 ? [NSString stringWithFormat:@"%lu active", (unsigned long)rows.count] : @"";
    self.emptyLabel.hidden = (rows.count > 0);
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.sessions.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"PBSessCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.font = [PBTheme mediumFontOfSize:13.5f];
        cell.detailTextLabel.font = [PBTheme monoFontOfSize:11.0f];
    }
    NSDictionary *s = PBDict(self.sessions[(NSUInteger)indexPath.row]);
    NSString *status = [PBString(s[@"status"], @"idle") lowercaseString];
    NSString *dot = [status isEqualToString:@"busy"] ? @"● " : ([status isEqualToString:@"waiting"] ? @"◆ " : @"○ ");
    NSString *title = PBString(s[@"title"], @"");
    if (title.length == 0) title = PBString(s[@"project"], PBString(s[@"name"], @"Session"));
    NSString *tool = PBString(s[@"tool"], @"agent");
    NSString *model = PBString(s[@"model"], @"");
    long long toks = PBLongLong(s[@"totalTokens"], 0);
    NSString *activity = PBString(s[@"activity"], @"");

    cell.textLabel.text = [NSString stringWithFormat:@"%@%@", dot, title];
    cell.textLabel.textColor = [status isEqualToString:@"busy"] ? self.theme.cpuColor
                             : ([status isEqualToString:@"waiting"] ? self.theme.warnColor : self.theme.textColor);

    NSMutableArray *meta = [NSMutableArray arrayWithObject:tool];
    if (activity.length > 0) [meta addObject:activity];
    else [meta addObject:status];
    if (model.length > 0) [meta addObject:model];
    if (toks > 0) [meta addObject:[NSString stringWithFormat:@"%@ tok", PBFormatShortTokens(toks)]];
    cell.detailTextLabel.text = [meta componentsJoinedByString:@" · "];
    cell.detailTextLabel.textColor = self.theme.mutedColor;
    return cell;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    self.tableView.frame = b;
    self.emptyLabel.frame = b;
}

@end

#pragma mark - 10. PBGitHubWidgetView

@interface PBGitHubWidgetView () <UITableViewDataSource>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, copy) NSArray *items;
@property (nonatomic, strong) UILabel *emptyLabel;
@end

@implementation PBGitHubWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"GITHUB";
        _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _tableView.backgroundColor = [UIColor clearColor];
        _tableView.separatorColor = theme.borderColor;
        _tableView.dataSource = self;
        _tableView.rowHeight = 42.0f;
        _tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
        [self addSubview:_tableView];

        _emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _emptyLabel.textAlignment = NSTextAlignmentCenter;
        _emptyLabel.textColor = theme.dimColor;
        _emptyLabel.font = [PBTheme regularFontOfSize:13.0f];
        _emptyLabel.text = @"No open PRs or reviews";
        [self addSubview:_emptyLabel];
    }
    return self;
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *gh = PBDict(snapshot.work[@"github"]);
    NSMutableArray *all = [NSMutableArray array];
    for (id pr in PBArray(gh[@"reviewRequests"])) {
        NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:PBDict(pr) ?: @{}];
        d[@"_kind"] = @"Review";
        [all addObject:d];
    }
    for (id pr in PBArray(gh[@"myPrs"])) {
        NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:PBDict(pr) ?: @{}];
        d[@"_kind"] = @"PR";
        [all addObject:d];
    }
    self.items = all;
    NSInteger notes = PBInt(gh[@"notifications"], 0);
    self.subHeaderLabel.text = notes > 0 ? [NSString stringWithFormat:@"%ld unread", (long)notes] : PBString(gh[@"user"], @"");
    self.emptyLabel.hidden = (all.count > 0);
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.items.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"PBGhCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.font = [PBTheme mediumFontOfSize:13.0f];
        cell.detailTextLabel.font = [PBTheme monoFontOfSize:10.5f];
    }
    NSDictionary *pr = self.items[(NSUInteger)indexPath.row];
    NSString *ci = [PBString(pr[@"ci"], @"") uppercaseString];
    NSString *badge = [ci isEqualToString:@"SUCCESS"] ? @"✓ " : ([ci isEqualToString:@"FAILURE"] ? @"✕ " : @"• ");
    cell.textLabel.text = [NSString stringWithFormat:@"%@%@", badge, PBString(pr[@"title"], @"PR")];
    cell.textLabel.textColor = [ci isEqualToString:@"FAILURE"] ? self.theme.errColor
                             : ([ci isEqualToString:@"SUCCESS"] ? self.theme.okColor : self.theme.textColor);
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@#%ld",
                                 PBString(pr[@"_kind"], @"PR"),
                                 PBString(pr[@"repo"], @""),
                                 (long)PBInt(pr[@"number"], 0)];
    cell.detailTextLabel.textColor = self.theme.mutedColor;
    return cell;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    self.tableView.frame = b;
    self.emptyLabel.frame = b;
}

@end

#pragma mark - 11. PBProcessesWidgetView

@interface PBProcessesWidgetView () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, copy) NSArray *groups;
@end

@implementation PBProcessesWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"PROCESSES";
        _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _tableView.backgroundColor = [UIColor clearColor];
        _tableView.separatorColor = theme.borderColor;
        _tableView.dataSource = self;
        _tableView.delegate = self;
        _tableView.rowHeight = 34.0f;
        _tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
        [self addSubview:_tableView];
    }
    return self;
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSArray *g = PBArray(snapshot.procs[@"groups"]) ?: @[];
    self.groups = g;
    NSInteger total = PBInt(snapshot.procs[@"total"], 0);
    self.subHeaderLabel.text = total > 0 ? [NSString stringWithFormat:@"%ld procs · Tap to kill", (long)total] : @"";
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)MIN((NSUInteger)25, self.groups.count);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"PBProcCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.font = [PBTheme regularFontOfSize:13.0f];
        cell.detailTextLabel.font = [PBTheme monoFontOfSize:11.5f];
    }
    NSDictionary *p = PBDict(self.groups[(NSUInteger)indexPath.row]);
    BOOL locked = PBBool(p[@"locked"], NO);
    cell.selectionStyle = locked ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
    NSString *name = PBString(p[@"title"], @"");
    if (name.length == 0) name = PBString(p[@"name"], @"Process");
    NSInteger cnt = PBInt(p[@"count"], 1);
    double cpu = PBDouble(p[@"cpu"], 0.0);
    double mem = PBDouble(p[@"memMb"], 0.0);
    cell.textLabel.text = cnt > 1 ? [NSString stringWithFormat:@"%@ (%ld)", name, (long)cnt] : name;
    cell.textLabel.textColor = locked ? self.theme.dimColor : self.theme.textColor;
    NSString *memStr = (mem >= 1024.0) ? [NSString stringWithFormat:@"%.1f GB", mem / 1024.0] : [NSString stringWithFormat:@"%.0f MB", mem];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%.1f%% · %@", cpu, memStr];
    cell.detailTextLabel.textColor = (cpu >= 25.0) ? self.theme.warnColor : self.theme.mutedColor;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSUInteger row = (NSUInteger)indexPath.row;
    if (row >= self.groups.count) return;
    NSDictionary *p = PBDict(self.groups[row]);
    if (PBBool(p[@"locked"], NO)) return;
    NSString *procName = PBString(p[@"name"], @"");
    NSString *title = PBString(p[@"title"], procName);
    if (procName.length == 0) return;
    [[NSNotificationCenter defaultCenter] postNotificationName:PBRequestProcessKillNotification
                                                        object:nil
                                                      userInfo:@{ @"name": procName, @"title": title }];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.tableView.frame = [self contentBounds];
}

@end

#pragma mark - 12. PBPushNoteWidgetView (note, push, inbox, forecast, onair, command)

@interface PBPushNoteWidgetView ()
@property (nonatomic, strong) UILabel *bodyLabel;
@property (nonatomic, assign) NSTimeInterval lastCommandFetch;
@property (nonatomic, copy) NSString *commandOutput;
@end

@implementation PBPushNoteWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = [PBString(self.options[@"title"], [self.widgetType uppercaseString]) uppercaseString];
        _bodyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _bodyLabel.numberOfLines = 0;
        _bodyLabel.textColor = theme.textColor;
        _bodyLabel.font = [PBTheme regularFontOfSize:14.0f];
        [self addSubview:_bodyLabel];
    }
    return self;
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    if ([self.widgetType isEqualToString:@"note"]) {
        self.bodyLabel.text = PBString(self.options[@"text"], @"");
    } else if ([self.widgetType isEqualToString:@"push"]) {
        NSString *key = PBString(self.options[@"key"], @"");
        NSString *unit = PBString(self.options[@"unit"], @"");
        NSDictionary *items = PBDict(snapshot.pushData[@"items"]);
        NSDictionary *entry = PBDict(items[key]);
        NSString *val = PBString(entry[@"value"], @"--");
        self.bodyLabel.font = [PBTheme monoBoldFontOfSize:26.0f];
        self.bodyLabel.text = unit.length > 0 && ![val isEqualToString:@"--"] ? [NSString stringWithFormat:@"%@%@", val, unit] : val;
    } else if ([self.widgetType isEqualToString:@"inbox"]) {
        NSArray *events = PBArray(snapshot.state[@"events"]);
        NSMutableArray *lines = [NSMutableArray array];
        for (id ev in events) {
            NSDictionary *d = PBDict(ev);
            NSString *title = PBString(d[@"title"], PBString(d[@"text"], @""));
            if (title.length > 0) [lines addObject:[@"• " stringByAppendingString:title]];
            if (lines.count >= 6) break;
        }
        self.bodyLabel.text = lines.count > 0 ? [lines componentsJoinedByString:@"\n"] : @"Inbox empty";
        self.bodyLabel.textColor = lines.count > 0 ? self.theme.textColor : self.theme.dimColor;
    } else if ([self.widgetType isEqualToString:@"onair"]) {
        NSDictionary *obs = PBDict(snapshot.state[@"obs"]);
        NSDictionary *priv = PBDict(snapshot.state[@"privacy"]);
        BOOL streaming = PBBool(obs[@"streaming"], NO);
        BOOL recording = PBBool(obs[@"recording"], NO);
        BOOL cam = PBBool(priv[@"camera"], NO);
        BOOL mic = PBBool(priv[@"mic"], NO);
        BOOL live = streaming || recording || cam || mic;
        self.bodyLabel.textAlignment = NSTextAlignmentCenter;
        self.bodyLabel.font = [PBTheme boldFontOfSize:24.0f];
        self.bodyLabel.text = streaming ? @"ON AIR" : (recording ? @"RECORDING" : (cam ? @"CAMERA ON" : (mic ? @"MIC ON" : @"OFF AIR")));
        self.bodyLabel.textColor = live ? self.theme.errColor : self.theme.dimColor;
        self.layer.borderColor = (live ? self.theme.errColor : self.theme.borderColor).CGColor;
    } else if ([self.widgetType isEqualToString:@"forecast"]) {
        NSDictionary *cur = PBDict(snapshot.weather[@"current"]);
        NSDictionary *daily = PBDict(snapshot.weather[@"daily"]);
        NSDictionary *wCfg = PBDict(snapshot.config[@"weather"]);
        NSString *unit = [PBString(wCfg[@"unit"], @"celsius") isEqualToString:@"fahrenheit"] ? @"°F" : @"°C";
        NSMutableArray *lines = [NSMutableArray array];
        NSNumber *tNow = PBNumber(cur[@"temperature_2m"]);
        if (tNow) {
            [lines addObject:[NSString stringWithFormat:@"Now: %.0f%@ · %@", tNow.doubleValue, unit, PBWeatherDescription(PBInt(cur[@"weather_code"], 0))]];
        }
        NSArray *dates = PBArray(daily[@"time"]);
        NSArray *tmax = PBArray(daily[@"temperature_2m_max"]);
        NSArray *tmin = PBArray(daily[@"temperature_2m_min"]);
        NSArray *codes = PBArray(daily[@"weather_code"]);
        NSUInteger n = MIN((NSUInteger)5, MIN(dates.count, MIN(tmax.count, tmin.count)));
        for (NSUInteger i = 0; i < n; i++) {
            NSString *d = PBString(dates[i], @"");
            if (d.length >= 10) d = [d substringFromIndex:5];
            [lines addObject:[NSString stringWithFormat:@"%@  %.0f° / %.0f°  %@",
                              d, PBDouble(tmin[i], 0), PBDouble(tmax[i], 0),
                              i < codes.count ? PBWeatherDescription(PBInt(codes[i], 0)) : @""]];
        }
        self.bodyLabel.font = [PBTheme monoFontOfSize:12.5f];
        self.bodyLabel.text = lines.count > 0 ? [lines componentsJoinedByString:@"\n"] : @"Waiting for weather…";
    } else if ([self.widgetType isEqualToString:@"command"]) {
        self.bodyLabel.font = [PBTheme monoFontOfSize:13.0f];
        self.bodyLabel.text = self.commandOutput ?: @"…";
        NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
        double interval = MAX(10.0, PBDouble(self.options[@"interval"], 30.0));
        if (snapshot.online && self.pageId.length > 0 && self.widgetId.length > 0 && (now - self.lastCommandFetch) >= interval) {
            self.lastCommandFetch = now;
            NSString *path = [NSString stringWithFormat:@"/api/widget/%@/%@",
                              PBPercentEncodeQueryValue(self.pageId),
                              PBPercentEncodeQueryValue(self.widgetId)];
            __weak typeof(self) weakSelf = self;
            [self.client getJSON:path completion:^(NSInteger status, id json, NSError *err) {
                NSDictionary *d = PBDict(json);
                NSString *out = PBString(d[@"output"], PBString(d[@"text"], @""));
                if (status == 200 && out.length > 0) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        weakSelf.commandOutput = [out stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                        weakSelf.bodyLabel.text = weakSelf.commandOutput;
                    });
                }
            }];
        }
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.bodyLabel.frame = [self contentBounds];
}

@end

#pragma mark - 13. PBTimerWidgetView (pomodoro, timer, stopwatch)

@interface PBTimerWidgetView ()
@property (nonatomic, strong) UILabel *clockLabel;
@property (nonatomic, strong) UIButton *startBtn;
@property (nonatomic, strong) UIButton *resetBtn;
@property (nonatomic, assign) NSInteger seconds;
@property (nonatomic, assign) NSInteger initialSeconds;
@property (nonatomic, assign) BOOL countUp;
@property (nonatomic, assign) BOOL active;
@end

@implementation PBTimerWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = [self.widgetType uppercaseString];
        _countUp = [self.widgetType isEqualToString:@"stopwatch"];
        _initialSeconds = _countUp ? 0 : ([self.widgetType isEqualToString:@"pomodoro"] ? 25 * 60 : 5 * 60);
        _seconds = _initialSeconds;

        _clockLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _clockLabel.font = [PBTheme monoBoldFontOfSize:34.0f];
        _clockLabel.textColor = theme.textColor;
        _clockLabel.textAlignment = NSTextAlignmentCenter;
        [self addSubview:_clockLabel];

        _startBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [_startBtn setTitle:@"Start" forState:UIControlStateNormal];
        [_startBtn setTitleColor:theme.textColor forState:UIControlStateNormal];
        _startBtn.backgroundColor = [theme.accentColor colorWithAlphaComponent:0.28f];
        _startBtn.layer.cornerRadius = 8.0f;
        [_startBtn addTarget:self action:@selector(onToggle) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_startBtn];

        _resetBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [_resetBtn setTitle:@"Reset" forState:UIControlStateNormal];
        [_resetBtn setTitleColor:theme.mutedColor forState:UIControlStateNormal];
        _resetBtn.backgroundColor = theme.cardHighlightColor;
        _resetBtn.layer.cornerRadius = 8.0f;
        [_resetBtn addTarget:self action:@selector(onReset) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_resetBtn];

        [self refreshText];
    }
    return self;
}

- (void)onToggle {
    self.active = !self.active;
    [self.startBtn setTitle:(self.active ? @"Pause" : @"Start") forState:UIControlStateNormal];
}

- (void)onReset {
    self.active = NO;
    self.seconds = self.initialSeconds;
    [self.startBtn setTitle:@"Start" forState:UIControlStateNormal];
    [self refreshText];
}

- (void)tickSecond {
    if (!self.active) return;
    if (self.countUp) {
        self.seconds += 1;
    } else if (self.seconds > 0) {
        self.seconds -= 1;
        if (self.seconds == 0) {
            self.active = NO;
            [self.startBtn setTitle:@"Done" forState:UIControlStateNormal];
        }
    }
    [self refreshText];
}

- (void)refreshText {
    self.clockLabel.text = [NSString stringWithFormat:@"%02ld:%02ld", (long)(self.seconds / 60), (long)(self.seconds % 60)];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    CGFloat btnH = 34.0f;
    self.clockLabel.frame = CGRectMake(b.origin.x, b.origin.y, b.size.width, MAX(32.0f, b.size.height - btnH - 10.0f));
    CGFloat bw = (b.size.width - 8.0f) * 0.5f;
    CGFloat by = CGRectGetMaxY(b) - btnH;
    self.startBtn.frame = CGRectMake(b.origin.x, by, bw, btnH);
    self.resetBtn.frame = CGRectMake(b.origin.x + bw + 8.0f, by, bw, btnH);
}

@end

#pragma mark - 14. PBDiscordWidgetView (discord, discord-bar, discord-controls, discord-pings, discord-chat)

@interface PBDiscordWidgetView () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UIColor *blurpleColor;
@property (nonatomic, strong) UILabel *channelBanner;
@property (nonatomic, strong) UISegmentedControl *tabControl;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIButton *muteBtn;
@property (nonatomic, strong) UIButton *deafenBtn;
@property (nonatomic, strong) UIButton *modeBtn;
@property (nonatomic, strong) UIButton *leaveBtn;

@property (nonatomic, copy) NSArray *members;
@property (nonatomic, copy) NSArray *channels;
@property (nonatomic, copy) NSArray *notifications;
@property (nonatomic, copy) NSArray *chatMessages;
@property (nonatomic, assign) BOOL inCall;
@property (nonatomic, assign) BOOL canControl;
@property (nonatomic, assign) BOOL canJoin;
@property (nonatomic, assign) BOOL userPickedTab;
@property (nonatomic, copy) NSString *actionHint;
@end

@implementation PBDiscordWidgetView

- (UIButton *)makeDiscordButton:(NSString *)title action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:self.theme.textColor forState:UIControlStateNormal];
    b.titleLabel.font = [PBTheme boldFontOfSize:13.0f];
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = 0.7f;
    b.backgroundColor = self.theme.cardHighlightColor;
    b.layer.cornerRadius = 8.0f;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        _blurpleColor = [UIColor colorWithRed:88/255.0f green:101/255.0f blue:242/255.0f alpha:1.0f];
        self.headerLabel.textColor = _blurpleColor;
        if ([self.widgetType isEqualToString:@"discord-pings"]) self.headerLabel.text = @"DISCORD PINGS";
        else if ([self.widgetType isEqualToString:@"discord-chat"]) self.headerLabel.text = @"DISCORD CHAT";
        else self.headerLabel.text = @"DISCORD";

        _channelBanner = [[UILabel alloc] initWithFrame:CGRectZero];
        _channelBanner.font = [PBTheme boldFontOfSize:14.0f];
        _channelBanner.textColor = theme.textColor;
        _channelBanner.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_channelBanner];

        _tabControl = [[UISegmentedControl alloc] initWithItems:@[ @"Voice", @"Channels", @"Pings" ]];
        _tabControl.selectedSegmentIndex = 0;
        _tabControl.tintColor = _blurpleColor;
        [_tabControl setTitleTextAttributes:@{ NSFontAttributeName: [PBTheme mediumFontOfSize:11.0f], NSForegroundColorAttributeName: theme.textColor }
                                   forState:UIControlStateNormal];
        [_tabControl addTarget:self action:@selector(onTabChanged) forControlEvents:UIControlEventValueChanged];
        [self addSubview:_tabControl];

        _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _tableView.backgroundColor = [UIColor clearColor];
        _tableView.separatorColor = theme.borderColor;
        _tableView.dataSource = self;
        _tableView.delegate = self;
        _tableView.rowHeight = 36.0f;
        _tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
        [self addSubview:_tableView];

        _emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _emptyLabel.textAlignment = NSTextAlignmentCenter;
        _emptyLabel.numberOfLines = 3;
        _emptyLabel.font = [PBTheme regularFontOfSize:12.5f];
        _emptyLabel.textColor = theme.dimColor;
        _emptyLabel.text = @"Connecting to Discord…";
        [self addSubview:_emptyLabel];

        _muteBtn = [self makeDiscordButton:@"Mic" action:@selector(onMute)];
        _deafenBtn = [self makeDiscordButton:@"Deafen" action:@selector(onDeafen)];
        _modeBtn = [self makeDiscordButton:@"VAD" action:@selector(onInputMode)];
        _leaveBtn = [self makeDiscordButton:@"Leave" action:@selector(onLeave)];
        [self addSubview:_muteBtn];
        [self addSubview:_deafenBtn];
        [self addSubview:_modeBtn];
        [self addSubview:_leaveBtn];
    }
    return self;
}

- (BOOL)isBarOnly {
    return [self.widgetType isEqualToString:@"discord-bar"] || [self.widgetType isEqualToString:@"discord-controls"];
}

- (BOOL)isPingsOnly {
    return [self.widgetType isEqualToString:@"discord-pings"];
}

- (BOOL)isChatOnly {
    return [self.widgetType isEqualToString:@"discord-chat"];
}

- (void)onTabChanged {
    self.userPickedTab = YES;
    [self refreshEmptyState];
    [self.tableView reloadData];
}

- (void)sendDiscordAction:(NSString *)action query:(NSString *)query {
    NSMutableString *path = [NSMutableString stringWithFormat:@"/api/discord/%@", PBPercentEncodeQueryValue(action)];
    if (query.length > 0) [path appendFormat:@"?%@", query];
    __weak typeof(self) weakSelf = self;
    [self.client postJSON:path body:nil completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDiscordWidgetView *s = weakSelf;
            if (!s) return;
            if (status == 200) {
                s.actionHint = nil;
                [[NSNotificationCenter defaultCenter] postNotificationName:PBDiscordDidActNotification object:nil];
            } else {
                NSString *msg = PBString(PBDict(json)[@"error"], @"Discord action failed");
                s.actionHint = msg;
                s.subHeaderLabel.text = msg;
                s.subHeaderLabel.textColor = s.theme.warnColor;
            }
        });
    }];
}

- (void)onMute { [self sendDiscordAction:@"mute" query:nil]; }
- (void)onDeafen { [self sendDiscordAction:@"deafen" query:nil]; }
- (void)onInputMode { [self sendDiscordAction:@"inputmode" query:nil]; }
- (void)onLeave { [self sendDiscordAction:@"leave" query:nil]; }

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *dc = PBDict(snapshot.discord);
    if (!dc) {
        self.emptyLabel.text = snapshot.online ? @"Loading Discord…" : @"PC offline";
        self.emptyLabel.hidden = NO;
        [self setNeedsLayout];
        return;
    }

    BOOL enabled = PBBool(dc[@"enabled"], NO);
    NSDictionary *snap = PBDict(dc[@"snapshot"]);
    BOOL connected = PBBool(snap[@"connected"], NO);
    NSString *dcErr = PBString(snap[@"error"], @"");
    NSString *user = PBString(snap[@"user"], @"");
    NSString *chId = PBString(snap[@"channelId"], @"");
    NSString *chName = PBString(snap[@"channelName"], @"");
    BOOL muted = PBBool(snap[@"muted"], NO);
    BOOL deafened = PBBool(snap[@"deafened"], NO);
    NSString *inputMode = PBString(snap[@"inputMode"], @"");

    self.inCall = (chId.length > 0 || chName.length > 0);
    self.canControl = PBBool(dc[@"control"], NO);
    self.canJoin = PBBool(dc[@"joinControl"], self.canControl);
    self.members = PBArray(snap[@"members"]) ?: @[];
    self.channels = PBArray(snap[@"channels"]) ?: @[];
    self.notifications = PBArray(snap[@"notifications"]) ?: @[];

    NSDictionary *chat = PBDict(snapshot.discordChat);
    self.chatMessages = PBArray(chat[@"messages"]) ?: @[];

    if (!self.actionHint) {
        self.subHeaderLabel.textColor = connected ? self.theme.mutedColor : self.theme.warnColor;
        if (!enabled) self.subHeaderLabel.text = @"Disabled";
        else if (!connected) self.subHeaderLabel.text = dcErr.length > 0 ? dcErr : @"Disconnected";
        else self.subHeaderLabel.text = user;
    }

    if (!enabled) {
        self.channelBanner.text = @"Discord disabled in PC Settings";
        self.channelBanner.textColor = self.theme.dimColor;
    } else if (!connected) {
        self.channelBanner.text = dcErr.length > 0 ? dcErr : @"Open Discord on PC";
        self.channelBanner.textColor = self.theme.warnColor;
    } else if (self.inCall) {
        self.channelBanner.text = [NSString stringWithFormat:@"● %@ (%lu)", chName.length > 0 ? chName : @"Voice", (unsigned long)self.members.count];
        self.channelBanner.textColor = self.theme.okColor;
    } else {
        self.channelBanner.text = @"Not in a voice channel";
        self.channelBanner.textColor = self.theme.mutedColor;
    }

    // Auto-select Voice when in call, Channels when idle (until user manually switches tab)
    if (!self.userPickedTab && ![self isBarOnly] && ![self isPingsOnly] && ![self isChatOnly]) {
        self.tabControl.selectedSegmentIndex = self.inCall ? 0 : 1;
    }

    // Update control buttons
    BOOL effectiveMute = muted || deafened;
    [self.muteBtn setTitle:(effectiveMute ? @"Mic Off" : @"Mic On") forState:UIControlStateNormal];
    self.muteBtn.backgroundColor = effectiveMute ? [self.theme.errColor colorWithAlphaComponent:0.82f] : self.theme.cardHighlightColor;
    [self.muteBtn setTitleColor:(effectiveMute ? [UIColor whiteColor] : self.theme.textColor) forState:UIControlStateNormal];

    [self.deafenBtn setTitle:(deafened ? @"Deafened" : @"Deafen") forState:UIControlStateNormal];
    self.deafenBtn.backgroundColor = deafened ? [self.theme.errColor colorWithAlphaComponent:0.82f] : self.theme.cardHighlightColor;
    [self.deafenBtn setTitleColor:(deafened ? [UIColor whiteColor] : self.theme.textColor) forState:UIControlStateNormal];

    BOOL isPTT = [inputMode isEqualToString:@"PUSH_TO_TALK"];
    [self.modeBtn setTitle:(isPTT ? @"PTT" : @"VAD") forState:UIControlStateNormal];
    self.modeBtn.hidden = (inputMode.length == 0);
    self.modeBtn.backgroundColor = isPTT ? [self.blurpleColor colorWithAlphaComponent:0.45f] : self.theme.cardHighlightColor;

    self.leaveBtn.enabled = self.inCall && connected;
    self.leaveBtn.alpha = self.leaveBtn.enabled ? 1.0f : 0.35f;
    self.leaveBtn.backgroundColor = self.leaveBtn.enabled ? [self.theme.errColor colorWithAlphaComponent:0.75f] : self.theme.cardHighlightColor;

    self.muteBtn.enabled = connected;
    self.deafenBtn.enabled = connected;
    self.modeBtn.enabled = connected;

    [self refreshEmptyState];
    [self.tableView reloadData];
    [self setNeedsLayout];
}

- (void)refreshEmptyState {
    if ([self isBarOnly]) {
        self.emptyLabel.hidden = YES;
        return;
    }
    NSInteger count = [self tableView:self.tableView numberOfRowsInSection:0];
    self.emptyLabel.hidden = (count > 0);
    if (count == 0) {
        if ([self isChatOnly]) self.emptyLabel.text = @"No chat messages\n(enable Discord Chat in PC Settings)";
        else if ([self isPingsOnly] || self.tabControl.selectedSegmentIndex == 2) self.emptyLabel.text = @"No Discord notifications";
        else if (self.tabControl.selectedSegmentIndex == 1) self.emptyLabel.text = @"No voice channels available";
        else self.emptyLabel.text = self.inCall ? @"Only you in voice" : @"Not in a voice channel";
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if ([self isBarOnly]) return 0;
    if ([self isChatOnly]) return (NSInteger)self.chatMessages.count;
    if ([self isPingsOnly]) return (NSInteger)self.notifications.count;
    if (self.tabControl.selectedSegmentIndex == 0) return (NSInteger)self.members.count;
    if (self.tabControl.selectedSegmentIndex == 1) return (NSInteger)self.channels.count;
    return (NSInteger)self.notifications.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"PBDiscordCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.font = [PBTheme mediumFontOfSize:13.0f];
        cell.detailTextLabel.font = [PBTheme regularFontOfSize:11.0f];
    }

    NSUInteger row = (NSUInteger)indexPath.row;
    if ([self isChatOnly]) {
        NSDictionary *m = PBDict(self.chatMessages[row]);
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.text = PBString(m[@"author"], @"User");
        cell.textLabel.textColor = self.blurpleColor;
        cell.detailTextLabel.text = PBString(m[@"text"], @"");
        cell.detailTextLabel.textColor = self.theme.textColor;
        return cell;
    }

    if ([self isPingsOnly] || self.tabControl.selectedSegmentIndex == 2) {
        NSDictionary *n = PBDict(self.notifications[row]);
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.text = PBString(n[@"title"], @"Discord");
        cell.textLabel.textColor = self.theme.textColor;
        cell.detailTextLabel.text = PBString(n[@"body"], @"");
        cell.detailTextLabel.textColor = self.theme.mutedColor;
        return cell;
    }

    if (self.tabControl.selectedSegmentIndex == 0) {
        NSDictionary *m = PBDict(self.members[row]);
        BOOL speaking = PBBool(m[@"speaking"], NO);
        BOOL muted = PBBool(m[@"muted"], NO);
        BOOL deaf = PBBool(m[@"deafened"], NO);
        NSString *dot = speaking ? @"● " : @"○ ";
        NSMutableArray *flags = [NSMutableArray array];
        if (speaking) [flags addObject:@"Speaking"];
        if (deaf) [flags addObject:@"Deafened"];
        else if (muted) [flags addObject:@"Muted"];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.text = [NSString stringWithFormat:@"%@%@", dot, PBString(m[@"name"], @"Member")];
        cell.textLabel.textColor = speaking ? self.theme.okColor : self.theme.textColor;
        cell.detailTextLabel.text = [flags componentsJoinedByString:@" · "];
        cell.detailTextLabel.textColor = (deaf || muted) ? self.theme.errColor : self.theme.mutedColor;
        return cell;
    }

    // Channels tab (tap to join!)
    NSDictionary *ch = PBDict(self.channels[row]);
    NSString *guild = PBString(ch[@"guild"], @"Server");
    NSString *name = PBString(ch[@"name"], @"Voice");
    NSInteger cnt = PBInt(ch[@"count"], (NSInteger)PBArray(ch[@"people"]).count);
    cell.selectionStyle = self.canJoin ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    cell.textLabel.text = cnt > 0 ? [NSString stringWithFormat:@"%@  (%ld)", name, (long)cnt] : name;
    cell.textLabel.textColor = self.theme.textColor;
    cell.detailTextLabel.text = self.canJoin ? [NSString stringWithFormat:@"%@ · Tap to join", guild] : guild;
    cell.detailTextLabel.textColor = self.theme.mutedColor;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if ([self isBarOnly] || [self isPingsOnly] || [self isChatOnly]) return;
    if (self.tabControl.selectedSegmentIndex != 1) return;
    NSUInteger row = (NSUInteger)indexPath.row;
    if (row >= self.channels.count) return;
    NSString *chId = PBString(PBDict(self.channels[row])[@"id"], @"");
    if (chId.length > 0) {
        NSString *q = [NSString stringWithFormat:@"channel=%@", PBPercentEncodeQueryValue(chId)];
        [self sendDiscordAction:@"join" query:q];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    BOOL barOnly = [self isBarOnly];
    BOOL listOnly = [self isPingsOnly] || [self isChatOnly];

    self.channelBanner.hidden = listOnly;
    self.tabControl.hidden = barOnly || listOnly || (b.size.height < 145.0f);
    self.tableView.hidden = barOnly;
    self.muteBtn.hidden = listOnly;
    self.deafenBtn.hidden = listOnly;
    self.leaveBtn.hidden = listOnly;
    if (listOnly) self.modeBtn.hidden = YES;

    if (listOnly) {
        self.tableView.frame = b;
        self.emptyLabel.frame = b;
        return;
    }

    CGFloat btnH = MIN(38.0f, MAX(28.0f, b.size.height * 0.22f));
    CGFloat btnY = CGRectGetMaxY(b) - btnH;
    CGFloat gap = 6.0f;

    NSArray *btns = self.modeBtn.hidden
        ? @[ self.muteBtn, self.deafenBtn, self.leaveBtn ]
        : @[ self.muteBtn, self.deafenBtn, self.modeBtn, self.leaveBtn ];
    CGFloat bw = (b.size.width - gap * (CGFloat)(btns.count - 1)) / (CGFloat)btns.count;
    for (NSUInteger i = 0; i < btns.count; i++) {
        UIButton *btn = btns[i];
        btn.frame = CGRectMake(b.origin.x + (CGFloat)i * (bw + gap), btnY, bw, btnH);
    }

    CGFloat y = b.origin.y;
    self.channelBanner.frame = CGRectMake(b.origin.x, y, b.size.width, 20.0f);
    y += 24.0f;

    if (barOnly) return;

    if (!self.tabControl.hidden) {
        self.tabControl.frame = CGRectMake(b.origin.x, y, b.size.width, 26.0f);
        y += 32.0f;
    }

    CGFloat listH = MAX(0.0f, btnY - y - 6.0f);
    CGRect listRect = CGRectMake(b.origin.x, y, b.size.width, listH);
    self.tableView.frame = listRect;
    self.emptyLabel.frame = listRect;
}

@end

#pragma mark - 15. PBFallbackWidgetView

@interface PBFallbackWidgetView ()
@property (nonatomic, strong) UILabel *infoLabel;
@end

@implementation PBFallbackWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = [self.widgetType uppercaseString];
        _infoLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _infoLabel.textAlignment = NSTextAlignmentCenter;
        _infoLabel.numberOfLines = 2;
        _infoLabel.font = [PBTheme regularFontOfSize:12.0f];
        _infoLabel.textColor = theme.dimColor;
        _infoLabel.text = [NSString stringWithFormat:@"Widget '%@'\n(not in Legacy Lite)", self.widgetType];
        [self addSubview:_infoLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.infoLabel.frame = [self contentBounds];
}

@end
