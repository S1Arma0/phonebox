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

#pragma mark - PBPillSlider (Reusable OLED Fat Pill & Sleek Thumb Slider)

@interface PBPillSlider ()
@property (nonatomic, assign, readwrite) BOOL isTrackingTouch;
@end

@implementation PBPillSlider

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.exclusiveTouch = YES;
        _trackColor = [UIColor colorWithRed:39/255.0f green:39/255.0f blue:42/255.0f alpha:1.0f];
        _fillColor = [UIColor colorWithRed:244/255.0f green:244/255.0f blue:246/255.0f alpha:1.0f];
        _thumbColor = [UIColor colorWithRed:244/255.0f green:244/255.0f blue:246/255.0f alpha:1.0f];
    }
    return self;
}

- (void)setValue:(float)value {
    float c = MAX(0.0f, MIN(1.0f, value));
    if (fabsf(_value - c) > 0.002f) {
        _value = c;
        [self setNeedsDisplay];
    }
}

- (void)updateValueForTouch:(UITouch *)touch {
    CGPoint pt = [touch locationInView:self];
    CGFloat pad = self.thickPillStyle ? 0.0f : 6.0f;
    CGFloat usable = MAX(1.0f, self.bounds.size.width - pad * 2.0f);
    float frac = (float)MAX(0.0f, MIN(1.0f, (pt.x - pad) / usable));
    _value = frac;
    [self setNeedsDisplay];
    if (self.onValueChanged) self.onValueChanged(frac);
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    self.isTrackingTouch = YES;
    [self updateValueForTouch:touch];
    return YES;
}

- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    [self updateValueForTouch:touch];
    return YES;
}

- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    if (touch) [self updateValueForTouch:touch];
    self.isTrackingTouch = NO;
    if (self.onCommitValue) self.onCommitValue(self.value);
}

- (void)cancelTrackingWithEvent:(UIEvent *)event {
    self.isTrackingTouch = NO;
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx || rect.size.width < 8.0f || rect.size.height < 4.0f) return;

    if (self.thickPillStyle) {
        CGFloat h = MIN(28.0f, rect.size.height);
        CGFloat y = (rect.size.height - h) * 0.5f;
        CGFloat r = h * 0.5f;
        CGRect trackRect = CGRectMake(0, y, rect.size.width, h);

        UIBezierPath *tp = [UIBezierPath bezierPathWithRoundedRect:trackRect cornerRadius:r];
        [self.trackColor setFill];
        [tp fill];

        CGFloat fw = MAX(0.0f, rect.size.width * self.value);
        if (fw > 1.0f) {
            CGContextSaveGState(ctx);
            [tp addClip];
            CGFloat pillW = MAX(h, fw);
            UIBezierPath *fp = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(fw - pillW, y, pillW, h) cornerRadius:r];
            [self.fillColor setFill];
            [fp fill];
            CGContextRestoreGState(ctx);
        }
        return;
    }

    // Sleek thin track + circular white thumb (Media seek / inline volume)
    CGFloat pad = 6.0f;
    CGFloat trackH = 3.5f;
    CGFloat cy = rect.size.height * 0.5f;
    CGFloat trackW = MAX(4.0f, rect.size.width - pad * 2.0f);
    CGRect tr = CGRectMake(pad, cy - trackH * 0.5f, trackW, trackH);

    UIBezierPath *tp = [UIBezierPath bezierPathWithRoundedRect:tr cornerRadius:trackH * 0.5f];
    [self.trackColor setFill];
    [tp fill];

    CGFloat fillW = trackW * self.value;
    if (fillW > 0.5f) {
        UIBezierPath *fp = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(pad, cy - trackH * 0.5f, fillW, trackH) cornerRadius:trackH * 0.5f];
        [self.fillColor setFill];
        [fp fill];
    }

    CGFloat knob = self.isTrackingTouch ? 13.0f : 10.5f;
    CGFloat kx = pad + fillW;
    CGContextSetFillColorWithColor(ctx, (self.thumbColor ?: [UIColor whiteColor]).CGColor);
    CGContextFillEllipseInRect(ctx, CGRectMake(kx - knob * 0.5f, cy - knob * 0.5f, knob, knob));
}

@end

#pragma mark - PBHoldButton (OLED Hold-to-Confirm Rectangular Control)

@interface PBHoldButton ()
@property (nonatomic, strong) UIView *boxView;
@property (nonatomic, strong) UIView *fillView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) NSTimer *holdTimer;
@property (nonatomic, assign) NSTimeInterval holdStartTs;
@property (nonatomic, assign) CGFloat holdProgress;
@property (nonatomic, assign) BOOL fired;
@end

@implementation PBHoldButton

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        _holdDuration = 0.85;
        _fillTintColor = [UIColor colorWithRed:46/255.0f green:229/255.0f blue:157/255.0f alpha:0.28f];

        _boxView = [[UIView alloc] initWithFrame:CGRectZero];
        _boxView.backgroundColor = [UIColor colorWithRed:26/255.0f green:26/255.0f blue:32/255.0f alpha:1.0f];
        _boxView.layer.cornerRadius = 10.0f;
        _boxView.layer.borderWidth = 1.0f;
        _boxView.layer.borderColor = [UIColor colorWithRed:44/255.0f green:44/255.0f blue:54/255.0f alpha:1.0f].CGColor;
        _boxView.clipsToBounds = YES;
        _boxView.userInteractionEnabled = NO;
        [self addSubview:_boxView];

        _fillView = [[UIView alloc] initWithFrame:CGRectZero];
        _fillView.backgroundColor = _fillTintColor;
        _fillView.userInteractionEnabled = NO;
        [_boxView addSubview:_fillView];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.font = [PBTheme mediumFontOfSize:13.0f];
        _titleLabel.textColor = [UIColor colorWithRed:228/255.0f green:228/255.0f blue:234/255.0f alpha:1.0f];
        _titleLabel.textAlignment = NSTextAlignmentCenter;
        _titleLabel.userInteractionEnabled = NO;
        [_boxView addSubview:_titleLabel];

        _subLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _subLabel.font = [PBTheme regularFontOfSize:10.0f];
        _subLabel.textColor = [UIColor colorWithRed:126/255.0f green:126/255.0f blue:138/255.0f alpha:1.0f];
        _subLabel.numberOfLines = 2;
        _subLabel.userInteractionEnabled = NO;
        [self addSubview:_subLabel];
    }
    return self;
}

- (void)dealloc {
    [_holdTimer invalidate];
}

- (void)applyTheme:(PBTheme *)theme {
    self.boxView.backgroundColor = theme.cardHighlightColor;
    self.boxView.layer.borderColor = theme.borderColor.CGColor;
    self.titleLabel.textColor = theme.textColor;
    self.subLabel.textColor = theme.mutedColor;
}

- (void)setTitle:(NSString *)title {
    _title = [title copy];
    self.titleLabel.text = _title;
}

- (void)setSubtitle:(NSString *)subtitle {
    _subtitle = [subtitle copy];
    self.subLabel.text = _subtitle;
    [self setNeedsLayout];
}

- (void)setFillTintColor:(UIColor *)fillTintColor {
    _fillTintColor = fillTintColor;
    self.fillView.backgroundColor = fillTintColor;
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    [self.holdTimer invalidate];
    self.fired = NO;
    self.holdProgress = 0.0f;
    self.holdStartTs = [NSDate timeIntervalSinceReferenceDate];
    self.boxView.layer.borderColor = [self.fillTintColor colorWithAlphaComponent:0.85f].CGColor;
    self.holdTimer = [NSTimer scheduledTimerWithTimeInterval:0.033 target:self selector:@selector(onHoldTick) userInfo:nil repeats:YES];
    if (self.onHoldStarted) self.onHoldStarted();
}

- (void)onHoldTick {
    NSTimeInterval elapsed = [NSDate timeIntervalSinceReferenceDate] - self.holdStartTs;
    CGFloat p = (CGFloat)MIN(1.0, elapsed / MAX(0.2, self.holdDuration));
    self.holdProgress = p;
    self.fillView.frame = CGRectMake(0, 0, self.boxView.bounds.size.width * p, self.boxView.bounds.size.height);
    if (p >= 1.0f && !self.fired) {
        self.fired = YES;
        [self.holdTimer invalidate];
        self.holdTimer = nil;
        if (self.onHoldCompleted) self.onHoldCompleted();
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf resetHoldVisual];
        });
    }
}

- (void)resetHoldVisual {
    [self.holdTimer invalidate];
    self.holdTimer = nil;
    self.holdProgress = 0.0f;
    self.fillView.frame = CGRectMake(0, 0, 0, self.boxView.bounds.size.height);
    self.boxView.layer.borderColor = [UIColor colorWithRed:44/255.0f green:44/255.0f blue:54/255.0f alpha:1.0f].CGColor;
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    if (!self.fired) {
        [self resetHoldVisual];
        if (self.onHoldCancelled) self.onHoldCancelled();
    }
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event {
    BOOL wasFired = self.fired;
    [self resetHoldVisual];
    if (!wasFired && self.onHoldCancelled) self.onHoldCancelled();
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    BOOL hasSub = (self.subtitle.length > 0 && h >= 50.0f);
    CGFloat subH = hasSub ? 22.0f : 0.0f;
    CGFloat boxH = MAX(28.0f, h - subH - (hasSub ? 4.0f : 0.0f));
    self.boxView.frame = CGRectMake(0, 0, w, boxH);
    self.fillView.frame = CGRectMake(0, 0, w * self.holdProgress, boxH);
    self.titleLabel.frame = CGRectInset(self.boxView.bounds, 8.0f, 2.0f);
    self.subLabel.hidden = !hasSub;
    if (hasSub) {
        self.subLabel.frame = CGRectMake(2.0f, boxH + 3.0f, w - 4.0f, subH);
    }
}

@end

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

#pragma mark - CoreGraphics Subviews (Ring Gauge & Clean OLED Sparkline Chart)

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
    if (side < 18.0f) return;

    CGFloat lineWidth = MAX(7.0f, floorf(side * 0.13f));
    CGFloat radius = (side - lineWidth) * 0.5f - 1.0f;
    CGPoint center = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));

    CGFloat startAngle = (CGFloat)(-M_PI_2);
    CGFloat fullEnd = startAngle + (CGFloat)(2.0 * M_PI);
    CGFloat valEnd = startAngle + (CGFloat)(2.0 * M_PI * self.fraction);

    CGContextSetLineWidth(ctx, lineWidth);
    CGContextSetLineCap(ctx, kCGLineCapRound);

    CGContextSetStrokeColorWithColor(ctx, (self.trackColor ?: [UIColor colorWithRed:39/255.0f green:39/255.0f blue:42/255.0f alpha:1.0f]).CGColor);
    CGContextAddArc(ctx, center.x, center.y, radius, startAngle, fullEnd, 0);
    CGContextStrokePath(ctx);

    if (self.fraction > 0.005f) {
        CGContextSetStrokeColorWithColor(ctx, (self.fillColor ?: [UIColor colorWithRed:46/255.0f green:229/255.0f blue:157/255.0f alpha:1.0f]).CGColor);
        CGContextAddArc(ctx, center.x, center.y, radius, startAngle, valEnd, 0);
        CGContextStrokePath(ctx);
    }
}

@end

@interface PBLineChartCanvas : UIView
@property (nonatomic, copy) NSArray *seriesArrays;
@property (nonatomic, copy) NSArray *seriesColors;
@property (nonatomic, assign) double maxY;
@property (nonatomic, strong) UIColor *gridColor;
@property (nonatomic, assign) BOOL hideGrid;
@end

@implementation PBLineChartCanvas

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        _hideGrid = YES; // Clean OLED sparkline without heavy grid lines
    }
    return self;
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx || rect.size.width < 20.0f || rect.size.height < 14.0f) return;

    CGFloat w = rect.size.width;
    CGFloat h = rect.size.height;
    CGFloat padTop = 3.0f;
    CGFloat padBottom = 2.0f;
    CGFloat plotH = MAX(4.0f, h - padTop - padBottom);

    if (!self.hideGrid) {
        CGContextSetStrokeColorWithColor(ctx, (self.gridColor ?: [UIColor colorWithWhite:1.0f alpha:0.05f]).CGColor);
        CGContextSetLineWidth(ctx, 0.75f);
        CGFloat midY = floorf(padTop + plotH * 0.5f) + 0.5f;
        CGContextMoveToPoint(ctx, 0, midY);
        CGContextAddLineToPoint(ctx, w, midY);
        CGContextStrokePath(ctx);
    }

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
        UIColor *color = (s < self.seriesColors.count) ? self.seriesColors[s] : [UIColor colorWithRed:46/255.0f green:229/255.0f blue:157/255.0f alpha:1.0f];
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
        CGContextSetFillColorWithColor(ctx, [color colorWithAlphaComponent:0.12f].CGColor);
        CGContextFillPath(ctx);

        CGContextAddPath(ctx, linePath);
        CGContextSetStrokeColorWithColor(ctx, [color colorWithAlphaComponent:0.88f].CGColor);
        CGContextSetLineWidth(ctx, 1.5f);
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
        NSString *cname = PBString(pc[@"cpuName"], @"");
        if (cname.length > 0) *outSub = cname;
        else {
            NSNumber *temp = PBNumber(pc[@"cpuTemp"]);
            if (temp) *outSub = [NSString stringWithFormat:@"%.0f°C", temp.doubleValue];
        }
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
        *outTitle = [m isEqualToString:@"down"] ? @"DOWNLOAD" : @"NETZWERK";
        *outColor = theme.netColor;
        double down = PBDouble(pc[@"netDownBps"], -1);
        double up = PBDouble(pc[@"netUpBps"], 0);
        if (down >= 0) {
            *outValue = PBFormatBytesPerSec(down, useBits);
            *outSub = [NSString stringWithFormat:@"↑ %@", PBFormatBytesPerSec(up, useBits)];
        }
    } else if ([m isEqualToString:@"up"]) {
        *outTitle = @"UPLOAD";
        *outColor = theme.upColor;
        double up = PBDouble(pc[@"netUpBps"], -1);
        if (up >= 0) *outValue = PBFormatBytesPerSec(up, useBits);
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
            if (fan) *outSub = [NSString stringWithFormat:@"Lüfter %.0f%%", fan.doubleValue];
        }
    } else if ([m isEqualToString:@"gpupower"]) {
        *outTitle = @"GPU POWER";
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
            *outSub = [NSString stringWithFormat:@"%.0f%% von %.0f GB", *outPct, t];
        }
    } else if ([m isEqualToString:@"disk"]) {
        *outTitle = @"SPEICHER";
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
        *outTitle = @"LAUFZEIT";
        *outColor = theme.infoColor;
        long long up = PBLongLong(pc[@"uptimeSec"], -1);
        if (up >= 0) *outValue = PBFormatUptime(up);
    } else if ([m isEqualToString:@"battery"]) {
        *outTitle = @"AKKUPFLEGE";
        [UIDevice currentDevice].batteryMonitoringEnabled = YES;
        float lvl = [UIDevice currentDevice].batteryLevel;
        UIDeviceBatteryState st = [UIDevice currentDevice].batteryState;
        if (lvl >= 0) {
            *outPct = lvl * 100.0;
            *outValue = [NSString stringWithFormat:@"%.0f%%", *outPct];
            *outColor = (*outPct <= 20.0) ? theme.errColor : (st == UIDeviceBatteryStateCharging || st == UIDeviceBatteryStateFull ? theme.okColor : [UIColor colorWithRed:219/255.0f green:156/255.0f blue:164/255.0f alpha:1.0f]);
            *outSub = (st == UIDeviceBatteryStateCharging) ? @"Wird geladen" : (st == UIDeviceBatteryStateFull ? @"Vollständig geladen" : @"iPad Akku");
        }
    }
}

static NSString *PBWeatherDescription(NSInteger code) {
    if (code == 0) return @"Klar";
    if (code <= 3) return @"Bewölkt";
    if (code == 45 || code == 48) return @"Nebel";
    if (code >= 51 && code <= 57) return @"Nieselregen";
    if (code >= 61 && code <= 67) return @"Regen";
    if (code >= 71 && code <= 77) return @"Schnee";
    if (code >= 80 && code <= 82) return @"Schauer";
    if (code >= 95) return @"Gewitter";
    return @"Wetter";
}

#pragma mark - PBWidgetCardView (OLED Bento Base Card)

@interface PBWidgetCardView ()
@property (nonatomic, copy, readwrite) NSString *pageId;
@property (nonatomic, copy, readwrite) NSString *widgetId;
@property (nonatomic, copy, readwrite) NSString *widgetType;
@property (nonatomic, strong, readwrite) NSDictionary *options;
@property (nonatomic, strong, readwrite) PBTheme *theme;
@property (nonatomic, strong, readwrite) UILabel *headerLabel;
@property (nonatomic, strong, readwrite) UILabel *subHeaderLabel;
@end

#pragma mark - Concrete Widget Declarations

@interface PBClockWidgetView : PBWidgetCardView
@end
@interface PBGpuWidgetView : PBWidgetCardView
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
    if ([type isEqualToString:@"gpu"]) {
        return [[PBGpuWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"stat"] || [type isEqualToString:@"gauge"] || [type isEqualToString:@"battery"] || [type isEqualToString:@"chargecare"]) {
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
    if ([type isEqualToString:@"shortcuts"] || [type isEqualToString:@"app-dock"] || [type isEqualToString:@"button"]) {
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
        self.layer.cornerRadius = 18.0f;
        self.layer.borderWidth = 1.0f;

        _headerLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _headerLabel.font = [PBTheme mediumFontOfSize:10.5f];
        _headerLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_headerLabel];

        _subHeaderLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _subHeaderLabel.font = [PBTheme tabularRegularFontOfSize:11.0f];
        _subHeaderLabel.textAlignment = NSTextAlignmentRight;
        _subHeaderLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_subHeaderLabel];

        [self applyTheme:theme];
    }
    return self;
}

- (void)setFramelessCard:(BOOL)framelessCard {
    _framelessCard = framelessCard;
    [self applyTheme:self.theme];
}

- (void)setHeaderTitle:(NSString *)title color:(UIColor *)color {
    self.headerLabel.attributedText = [PBTheme headerAttributedString:title color:(color ?: self.theme.mutedColor)];
}

- (void)applyTheme:(PBTheme *)theme {
    self.theme = theme;
    if (self.framelessCard) {
        self.backgroundColor = [UIColor clearColor];
        self.layer.borderWidth = 0.0f;
    } else {
        self.backgroundColor = theme.cardColor;
        self.layer.borderWidth = 1.0f;
        self.layer.borderColor = theme.borderColor.CGColor;
    }
    self.headerLabel.textColor = theme.mutedColor;
    self.subHeaderLabel.textColor = theme.mutedColor;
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
        CGFloat pad = 14.0f;
        CGFloat half = (w - pad * 2.0f) * 0.56f;
        self.headerLabel.frame = CGRectMake(pad, 11.0f, half, 15.0f);
        self.subHeaderLabel.frame = CGRectMake(pad + half, 11.0f, (w - pad * 2.0f) - half, 15.0f);
    }
}

- (CGRect)contentBounds {
    CGFloat pad = self.framelessCard ? 6.0f : 14.0f;
    CGFloat top = self.hidesHeader ? pad : 32.0f;
    return CGRectMake(pad, top, MAX(0, self.bounds.size.width - pad * 2.0f), MAX(0, self.bounds.size.height - top - pad));
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {}
- (void)tickSecond {}

@end

#pragma mark - 1. PBClockWidgetView (Frameless Ultra-Thin Hero Clock matching Screenshot 1)

@interface PBClockWidgetView ()
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UILabel *secLabel;
@property (nonatomic, strong) UILabel *dateLabel;
@property (nonatomic, strong) UILabel *metaLabel;
@property (nonatomic, assign) BOOL showSeconds;
@property (nonatomic, assign) BOOL hour12;
@property (nonatomic, strong) NSDateFormatter *hourMinFmt;
@property (nonatomic, strong) NSDateFormatter *secFmt;
@property (nonatomic, strong) NSDateFormatter *dateFmt;
@end

@implementation PBClockWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.hidesHeader = YES;
        self.framelessCard = YES;
        _showSeconds = YES;
        _hour12 = NO;

        _hourMinFmt = [[NSDateFormatter alloc] init];
        _hourMinFmt.dateFormat = @"HH:mm";
        _secFmt = [[NSDateFormatter alloc] init];
        _secFmt.dateFormat = @"ss";
        _dateFmt = [[NSDateFormatter alloc] init];
        _dateFmt.dateFormat = @"EEEE, d. MMMM";

        _timeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _timeLabel.textColor = theme.textColor;
        _timeLabel.adjustsFontSizeToFitWidth = YES;
        _timeLabel.minimumScaleFactor = 0.4f;
        [self addSubview:_timeLabel];

        _secLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _secLabel.textColor = theme.mutedColor;
        [self addSubview:_secLabel];

        _dateLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _dateLabel.textColor = [UIColor colorWithRed:216/255.0f green:216/255.0f blue:224/255.0f alpha:1.0f];
        _dateLabel.adjustsFontSizeToFitWidth = YES;
        _dateLabel.minimumScaleFactor = 0.6f;
        [self addSubview:_dateLabel];

        _metaLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _metaLabel.textColor = theme.mutedColor;
        _metaLabel.font = [PBTheme regularFontOfSize:13.0f];
        _metaLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_metaLabel];

        [self tickSecond];
    }
    return self;
}

- (void)applyTheme:(PBTheme *)theme {
    [super applyTheme:theme];
    self.timeLabel.textColor = theme.textColor;
    self.secLabel.textColor = theme.mutedColor;
    self.metaLabel.textColor = theme.mutedColor;
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *display = PBDict(snapshot.config[@"display"]);
    BOOL showSec = PBBool(display[@"showSeconds"], YES);
    BOOL h12 = PBBool(display[@"hour12"], NO);
    if (showSec != self.showSeconds || h12 != self.hour12) {
        self.showSeconds = showSec;
        self.hour12 = h12;
        self.hourMinFmt.dateFormat = h12 ? @"h:mm" : @"HH:mm";
    }

    BOOL showWeather = PBBool(self.options[@"weather"], YES);
    NSMutableArray *parts = [NSMutableArray array];
    if (showWeather && snapshot.weather) {
        NSDictionary *cur = PBDict(snapshot.weather[@"current"]);
        NSNumber *temp = PBNumber(cur[@"temperature_2m"]);
        NSInteger code = PBInt(cur[@"weather_code"], -1);
        NSDictionary *wCfg = PBDict(snapshot.config[@"weather"]);
        NSString *city = PBString(wCfg[@"city"], @"");
        NSString *unit = [PBString(wCfg[@"unit"], @"celsius") isEqualToString:@"fahrenheit"] ? @"°F" : @"°C";
        if (temp) {
            NSString *desc = (code >= 0) ? PBWeatherDescription(code) : @"";
            if (city.length > 0) [parts addObject:[NSString stringWithFormat:@"%@ %.0f%@ · %@", city, temp.doubleValue, unit, desc]];
            else [parts addObject:[NSString stringWithFormat:@"%.0f%@ · %@", temp.doubleValue, unit, desc]];
        }
    }
    self.metaLabel.text = [parts componentsJoinedByString:@"  ·  "];
    [self tickSecond];
    [self setNeedsLayout];
}

- (void)tickSecond {
    NSDate *now = [NSDate date];
    NSString *hm = [self.hourMinFmt stringFromDate:now] ?: @"00:00";
    // Subtle dimmer colon like Screenshot 1
    NSMutableAttributedString *att = [[NSMutableAttributedString alloc] initWithString:hm attributes:@{
        NSForegroundColorAttributeName: self.theme.textColor
    }];
    NSRange colon = [hm rangeOfString:@":"];
    if (colon.location != NSNotFound) {
        [att addAttribute:NSForegroundColorAttributeName value:[UIColor colorWithRed:120/255.0f green:120/255.0f blue:132/255.0f alpha:1.0f] range:colon];
    }
    self.timeLabel.attributedText = att;
    self.secLabel.hidden = !self.showSeconds;
    if (self.showSeconds) {
        self.secLabel.text = [self.secFmt stringFromDate:now];
    }
    self.dateLabel.text = [self.dateFmt stringFromDate:now];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    CGFloat timeSize = MAX(42.0f, MIN(b.size.height * 0.66f, b.size.width * 0.28f));
    self.timeLabel.font = [PBTheme ultraLightFontOfSize:timeSize];
    self.secLabel.font = [PBTheme tabularLightFontOfSize:MAX(16.0f, timeSize * 0.25f)];
    self.dateLabel.font = [PBTheme regularFontOfSize:MAX(13.0f, MIN(18.0f, b.size.height * 0.11f))];

    CGSize hmSize = [self.timeLabel sizeThatFits:CGSizeMake(b.size.width, timeSize * 1.1f)];
    CGFloat timeH = MIN(b.size.height * 0.72f, timeSize * 1.02f);
    CGFloat dateH = self.dateLabel.font.lineHeight + 3.0f;
    CGFloat y = b.origin.y + MAX(0.0f, (b.size.height - timeH - dateH - 4.0f) * 0.35f);

    self.timeLabel.frame = CGRectMake(b.origin.x, y, MIN(b.size.width - 36.0f, hmSize.width + 4.0f), timeH);
    if (!self.secLabel.hidden) {
        self.secLabel.frame = CGRectMake(CGRectGetMaxX(self.timeLabel.frame) + 6.0f, y + timeH * 0.08f, 44.0f, timeSize * 0.32f);
    }
    self.dateLabel.frame = CGRectMake(b.origin.x + 2.0f, CGRectGetMaxY(self.timeLabel.frame) + 2.0f, b.size.width, dateH);
    self.metaLabel.hidden = (self.metaLabel.text.length == 0 || b.size.height < 140.0f);
    if (!self.metaLabel.hidden) {
        self.metaLabel.frame = CGRectMake(b.origin.x + 2.0f, CGRectGetMaxY(self.dateLabel.frame) + 2.0f, b.size.width, 18.0f);
    }
}

@end

#pragma mark - 1b. PBGpuWidgetView (Dedicated NVIDIA/GPU Bento Card matching Screenshot 2)

@interface PBGpuWidgetView ()
@property (nonatomic, strong) UILabel *heroUtilLabel;
@property (nonatomic, strong) UILabel *heroTempLabel;
@property (nonatomic, strong) NSMutableArray *barRows; // 4 slim rows: VRAM, Shared Memory, Power, Temperatur
@end

@implementation PBGpuWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        [self setHeaderTitle:@"GPU" color:theme.gpuColor];
        _heroUtilLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        [self addSubview:_heroUtilLabel];

        _heroTempLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _heroTempLabel.font = [PBTheme tabularMediumFontOfSize:13.0f];
        _heroTempLabel.textColor = theme.gpuTempColor;
        _heroTempLabel.textAlignment = NSTextAlignmentRight;
        [self addSubview:_heroTempLabel];

        _barRows = [NSMutableArray array];
        for (int i = 0; i < 4; i++) {
            UIView *row = [[UIView alloc] initWithFrame:CGRectZero];
            UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
            l.tag = 1;
            l.font = [PBTheme regularFontOfSize:11.0f];
            l.textColor = theme.mutedColor;
            UILabel *r = [[UILabel alloc] initWithFrame:CGRectZero];
            r.tag = 2;
            r.font = [PBTheme tabularRegularFontOfSize:11.0f];
            r.textColor = theme.textColor;
            r.textAlignment = NSTextAlignmentRight;
            UIView *track = [[UIView alloc] initWithFrame:CGRectZero];
            track.tag = 3;
            track.backgroundColor = theme.trackColor;
            track.layer.cornerRadius = 2.5f;
            UIView *fill = [[UIView alloc] initWithFrame:CGRectZero];
            fill.tag = 4;
            fill.layer.cornerRadius = 2.5f;
            [track addSubview:fill];
            [row addSubview:l];
            [row addSubview:r];
            [row addSubview:track];
            [self addSubview:row];
            [_barRows addObject:row];
        }
    }
    return self;
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *pc = PBDict(snapshot.state[@"pc"]);
    NSDictionary *gpu = PBDict(pc[@"gpu"]);
    NSString *gname = PBString(gpu[@"name"], @"GPU");
    NSString *up = [gname uppercaseString];
    NSString *vendor = @"GPU";
    if ([up rangeOfString:@"NVIDIA"].location != NSNotFound || [up rangeOfString:@"GEFORCE"].location != NSNotFound || [up rangeOfString:@"RTX"].location != NSNotFound || [up rangeOfString:@"GTX"].location != NSNotFound) {
        vendor = @"NVIDIA";
    } else if ([up rangeOfString:@"AMD"].location != NSNotFound || [up rangeOfString:@"RADEON"].location != NSNotFound) {
        vendor = @"AMD";
    } else if ([up rangeOfString:@"INTEL"].location != NSNotFound) {
        vendor = @"INTEL";
    }
    NSString *cleanName = [[gname stringByReplacingOccurrencesOfString:@"NVIDIA " withString:@""] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    [self setHeaderTitle:vendor color:self.theme.gpuColor];
    self.subHeaderLabel.text = cleanName;

    double util = PBDouble(gpu[@"util"], 0.0);
    NSMutableAttributedString *att = [[NSMutableAttributedString alloc] initWithString:[NSString stringWithFormat:@"%.0f", util] attributes:@{
        NSFontAttributeName: [PBTheme tabularLightFontOfSize:30.0f],
        NSForegroundColorAttributeName: self.theme.textColor
    }];
    [att appendAttributedString:[[NSAttributedString alloc] initWithString:@" % Last" attributes:@{
        NSFontAttributeName: [PBTheme regularFontOfSize:11.5f],
        NSForegroundColorAttributeName: self.theme.mutedColor
    }]];
    self.heroUtilLabel.attributedText = att;

    NSNumber *temp = PBNumber(gpu[@"temp"]);
    self.heroTempLabel.text = temp ? [NSString stringWithFormat:@"%.0f°C", temp.doubleValue] : @"";

    double vramU = PBDouble(gpu[@"vramUsed"], 0.0), vramT = PBDouble(gpu[@"vramTotal"], 0.0);
    double sharedU = PBDouble(gpu[@"sharedUsed"], PBDouble(gpu[@"sharedMemGb"], -1.0));
    double pwr = PBDouble(gpu[@"power"], -1.0), pwrLim = PBDouble(gpu[@"powerLimit"], 0.0);
    double tVal = temp ? temp.doubleValue : 0.0;
    double tMax = PBDouble(gpu[@"tempMax"], 88.0);
    if (tMax < 60.0) tMax = 88.0;

    NSArray *specs = @[
        @{ @"l": @"VRAM",
           @"r": (vramT > 0 ? [NSString stringWithFormat:@"%.1f / %.0f GB", vramU, vramT] : @"--"),
           @"p": @(vramT > 0 ? (vramU / vramT) * 100.0 : 0.0),
           @"c": self.theme.gpuColor },
        @{ @"l": @"Shared Memory",
           @"r": (sharedU >= 0 ? [NSString stringWithFormat:@"%.1f GB", sharedU] : @"0.0 GB"),
           @"p": @(sharedU > 0 ? MIN(100.0, sharedU * 12.0) : 0.0),
           @"c": self.theme.mutedColor },
        @{ @"l": @"Power",
           @"r": (pwr >= 0 ? (pwrLim > 0 ? [NSString stringWithFormat:@"%.0f / %.0f W", pwr, pwrLim] : [NSString stringWithFormat:@"%.0f W", pwr]) : @"--"),
           @"p": @(pwr >= 0 && pwrLim > 0 ? (pwr / pwrLim) * 100.0 : 0.0),
           @"c": self.theme.gpuPowerColor },
        @{ @"l": @"Temperatur",
           @"r": (temp ? [NSString stringWithFormat:@"%.0f / %.0f°C", tVal, tMax] : @"--"),
           @"p": @(temp ? (tVal / tMax) * 100.0 : 0.0),
           @"c": self.theme.gpuTempColor }
    ];

    for (NSUInteger i = 0; i < self.barRows.count; i++) {
        UIView *row = self.barRows[i];
        NSDictionary *sp = specs[i];
        ((UILabel *)[row viewWithTag:1]).text = sp[@"l"];
        ((UILabel *)[row viewWithTag:2]).text = sp[@"r"];
        UIView *track = [row viewWithTag:3];
        UIView *fill = [track viewWithTag:4];
        fill.backgroundColor = sp[@"c"];
        row.accessibilityValue = [sp[@"p"] stringValue];
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    CGFloat heroH = 34.0f;
    self.heroUtilLabel.frame = CGRectMake(b.origin.x, b.origin.y, b.size.width - 54.0f, heroH);
    self.heroTempLabel.frame = CGRectMake(CGRectGetMaxX(b) - 54.0f, b.origin.y + 10.0f, 54.0f, 18.0f);

    CGFloat y = b.origin.y + heroH + 8.0f;
    CGFloat avail = MAX(0.0f, CGRectGetMaxY(b) - y);
    NSUInteger count = (avail < 90.0f) ? 2 : (avail < 128.0f ? 3 : 4);
    CGFloat rowH = avail / (CGFloat)MAX(1, count);

    for (NSUInteger i = 0; i < self.barRows.count; i++) {
        UIView *row = self.barRows[i];
        if (i >= count) { row.hidden = YES; continue; }
        row.hidden = NO;
        row.frame = CGRectMake(b.origin.x, y + (CGFloat)i * rowH, b.size.width, rowH);
        UILabel *l = (UILabel *)[row viewWithTag:1];
        UILabel *r = (UILabel *)[row viewWithTag:2];
        UIView *track = [row viewWithTag:3];
        UIView *fill = [track viewWithTag:4];
        l.frame = CGRectMake(0, 0, b.size.width * 0.50f, 15.0f);
        r.frame = CGRectMake(b.size.width * 0.50f, 0, b.size.width * 0.50f, 15.0f);
        track.frame = CGRectMake(0, 18.0f, b.size.width, 5.0f);
        double pct = [row.accessibilityValue doubleValue];
        fill.frame = CGRectMake(0, 0, b.size.width * (CGFloat)(MAX(0.0, MIN(100.0, pct)) / 100.0), 5.0f);
    }
}

@end

#pragma mark - 2. PBStatWidgetView (stat with Sparkline + gauge/chargecare matching Screenshot 2)

@interface PBStatWidgetView ()
@property (nonatomic, strong) UILabel *valueLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) UIView *barTrack;
@property (nonatomic, strong) UIView *barFill;
@property (nonatomic, strong) PBLineChartCanvas *sparkline;
@property (nonatomic, strong) PBRingGaugeCanvas *ringCanvas;
@property (nonatomic, assign) double lastPct;
@property (nonatomic, assign) BOOL hasSparklineData;
@end

@implementation PBStatWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        _lastPct = -1.0;

        _ringCanvas = [[PBRingGaugeCanvas alloc] initWithFrame:CGRectZero];
        [self addSubview:_ringCanvas];

        _sparkline = [[PBLineChartCanvas alloc] initWithFrame:CGRectZero];
        _sparkline.hideGrid = YES;
        [self addSubview:_sparkline];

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
        _barTrack.backgroundColor = theme.trackColor;
        _barTrack.layer.cornerRadius = 2.5f;
        [self addSubview:_barTrack];

        _barFill = [[UIView alloc] initWithFrame:CGRectZero];
        _barFill.layer.cornerRadius = 2.5f;
        [_barTrack addSubview:_barFill];
    }
    return self;
}

- (NSString *)metricKey {
    if ([self.widgetType isEqualToString:@"battery"] || [self.widgetType isEqualToString:@"chargecare"]) return @"battery";
    return PBString(self.options[@"metric"], @"cpu");
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSString *title = nil, *val = nil, *sub = nil;
    double pct = -1.0;
    UIColor *color = nil;
    NSString *mk = [self metricKey];
    PBExtractMetric(mk, snapshot, self.theme, &title, &val, &sub, &pct, &color);

    [self setHeaderTitle:title color:(self.isGauge && [mk isEqualToString:@"battery"] ? self.theme.mutedColor : color)];
    self.lastPct = pct;
    self.subLabel.text = sub;

    if (!self.isGauge && [val hasSuffix:@"%"]) {
        NSString *numPart = [val substringToIndex:val.length - 1];
        NSMutableAttributedString *att = [[NSMutableAttributedString alloc] initWithString:numPart attributes:@{
            NSFontAttributeName: [PBTheme tabularLightFontOfSize:34.0f],
            NSForegroundColorAttributeName: self.theme.textColor
        }];
        [att appendAttributedString:[[NSAttributedString alloc] initWithString:@" %" attributes:@{
            NSFontAttributeName: [PBTheme regularFontOfSize:13.0f],
            NSForegroundColorAttributeName: self.theme.mutedColor
        }]];
        self.valueLabel.attributedText = att;
    } else {
        self.valueLabel.attributedText = nil;
        self.valueLabel.text = val;
    }

    self.barFill.backgroundColor = color;
    self.ringCanvas.fillColor = color;
    self.ringCanvas.trackColor = self.theme.trackColor;
    self.ringCanvas.fraction = (pct >= 0) ? (CGFloat)(pct / 100.0) : 0.0f;

    NSString *hk = [mk lowercaseString];
    if ([hk isEqualToString:@"net"]) hk = @"down";
    NSArray *hist = [snapshot historyForKey:hk];
    self.hasSparklineData = (!self.isGauge && hist.count >= 2);
    if (self.hasSparklineData) {
        self.sparkline.seriesArrays = @[ hist ];
        self.sparkline.seriesColors = @[ color ];
        self.sparkline.maxY = ([hk isEqualToString:@"cpu"] || [hk isEqualToString:@"gpu"] || [hk isEqualToString:@"ram"]) ? 100.0 : 0.0;
        [self.sparkline setNeedsDisplay];
    }

    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    if (self.isGauge) {
        self.barTrack.hidden = YES;
        self.sparkline.hidden = YES;
        self.ringCanvas.hidden = NO;
        CGFloat subH = (self.subLabel.text.length > 0) ? 18.0f : 0.0f;
        CGFloat availH = MAX(32.0f, b.size.height - subH - 6.0f);
        CGFloat side = MIN(b.size.width, availH);
        CGRect ringFrame = CGRectMake(b.origin.x + (b.size.width - side) * 0.5f,
                                      b.origin.y + (availH - side) * 0.5f, side, side);
        self.ringCanvas.frame = ringFrame;
        self.valueLabel.textAlignment = NSTextAlignmentCenter;
        self.valueLabel.font = [PBTheme tabularLightFontOfSize:MAX(16.0f, MIN(36.0f, side * 0.28f))];
        self.valueLabel.frame = CGRectInset(ringFrame, side * 0.16f, side * 0.25f);
        self.subLabel.textAlignment = NSTextAlignmentCenter;
        self.subLabel.font = [PBTheme regularFontOfSize:11.0f];
        self.subLabel.frame = CGRectMake(b.origin.x, CGRectGetMaxY(b) - subH, b.size.width, subH);
        return;
    }

    self.ringCanvas.hidden = YES;
    self.valueLabel.textAlignment = NSTextAlignmentLeft;
    self.subLabel.textAlignment = NSTextAlignmentLeft;

    BOOL showSpark = self.hasSparklineData && b.size.height >= 92.0f;
    BOOL showBar = (!showSpark && self.lastPct >= 0.0);
    self.sparkline.hidden = !showSpark;
    self.barTrack.hidden = !showBar;

    CGFloat valH = 38.0f;
    self.subLabel.font = [PBTheme regularFontOfSize:11.5f];
    if (!self.valueLabel.attributedText) {
        self.valueLabel.font = [PBTheme tabularLightFontOfSize:MAX(22.0f, MIN(34.0f, b.size.height * 0.42f))];
    }

    self.valueLabel.frame = CGRectMake(b.origin.x, b.origin.y, b.size.width, valH);
    self.subLabel.frame = CGRectMake(b.origin.x, b.origin.y + valH + 2.0f, b.size.width, 16.0f);

    if (showSpark) {
        CGFloat sy = b.origin.y + valH + 22.0f;
        self.sparkline.frame = CGRectMake(b.origin.x, sy, b.size.width, MAX(18.0f, CGRectGetMaxY(b) - sy));
    } else if (showBar) {
        CGFloat y = CGRectGetMaxY(b) - 5.0f;
        self.barTrack.frame = CGRectMake(b.origin.x, y, b.size.width, 5.0f);
        CGFloat fillW = b.size.width * (CGFloat)(MAX(0.0, MIN(100.0, self.lastPct)) / 100.0);
        self.barFill.frame = CGRectMake(0, 0, fillW, 5.0f);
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
        _canvas.hideGrid = YES;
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

    [self setHeaderTitle:[titles componentsJoinedByString:@" · "] color:(colors.firstObject ?: self.theme.mutedColor)];
    self.subHeaderLabel.text = [latest componentsJoinedByString:@" · "];
    self.subHeaderLabel.textColor = self.theme.textColor;

    self.canvas.seriesArrays = arrays;
    self.canvas.seriesColors = colors;
    self.canvas.maxY = allPercent ? 100.0 : 0.0;
    [self.canvas setNeedsDisplay];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.canvas.frame = [self contentBounds];
}

@end

#pragma mark - 4. PBMetersWidgetView (ARBEITSSPEICHER & Split Disks matching Screenshot 2)

@interface PBMetersWidgetView ()
@property (nonatomic, strong) NSMutableArray *mainRows; // RAM, VRAM
@property (nonatomic, strong) NSMutableArray *diskRows; // Side-by-side C: / D:
@end

@implementation PBMetersWidgetView

- (UIView *)makeBarRow {
    UIView *row = [[UIView alloc] initWithFrame:CGRectZero];
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
    l.tag = 1;
    l.font = [PBTheme regularFontOfSize:11.0f];
    l.textColor = self.theme.mutedColor;
    l.lineBreakMode = NSLineBreakByTruncatingTail;
    UILabel *r = [[UILabel alloc] initWithFrame:CGRectZero];
    r.tag = 2;
    r.font = [PBTheme tabularRegularFontOfSize:11.0f];
    r.textColor = self.theme.textColor;
    r.textAlignment = NSTextAlignmentRight;
    UIView *track = [[UIView alloc] initWithFrame:CGRectZero];
    track.tag = 3;
    track.backgroundColor = self.theme.trackColor;
    track.layer.cornerRadius = 2.5f;
    UIView *fill = [[UIView alloc] initWithFrame:CGRectZero];
    fill.tag = 4;
    fill.layer.cornerRadius = 2.5f;
    [track addSubview:fill];
    [row addSubview:l];
    [row addSubview:r];
    [row addSubview:track];
    [self addSubview:row];
    return row;
}

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        [self setHeaderTitle:@"ARBEITSSPEICHER" color:theme.infoColor];
        _mainRows = [NSMutableArray array];
        _diskRows = [NSMutableArray array];
    }
    return self;
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *pc = PBDict(snapshot.state[@"pc"]);
    NSDictionary *gpu = PBDict(pc[@"gpu"]);

    long long up = PBLongLong(pc[@"uptimeSec"], -1);
    self.subHeaderLabel.text = (up >= 0) ? [NSString stringWithFormat:@"Up %@", PBFormatUptime(up)] : @"";

    NSMutableArray *mains = [NSMutableArray array];
    double ramU = PBDouble(pc[@"ramUsedGb"], -1), ramT = PBDouble(pc[@"ramTotalGb"], 0);
    if (ramU >= 0 && ramT > 0) {
        [mains addObject:@{
            @"l": @"RAM",
            @"r": [NSString stringWithFormat:@"%.1f / %.0f GB", ramU, ramT],
            @"p": @((ramU / ramT) * 100.0),
            @"c": self.theme.ramColor
        }];
    }
    double vU = PBDouble(gpu[@"vramUsed"], -1), vT = PBDouble(gpu[@"vramTotal"], 0);
    if (vU >= 0 && vT > 0) {
        NSString *gn = [[PBString(gpu[@"name"], @"") stringByReplacingOccurrencesOfString:@"NVIDIA " withString:@""] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        NSString *lbl = gn.length > 0 ? [NSString stringWithFormat:@"VRAM · %@", gn] : @"VRAM";
        [mains addObject:@{
            @"l": lbl,
            @"r": [NSString stringWithFormat:@"%.1f / %.0f GB", vU, vT],
            @"p": @((vU / vT) * 100.0),
            @"c": self.theme.gpuColor
        }];
    }

    NSMutableArray *disks = [NSMutableArray array];
    for (id dObj in PBArray(pc[@"disks"])) {
        if (disks.count >= 3) break;
        NSDictionary *d = PBDict(dObj);
        double u = PBDouble(d[@"usedGb"], 0), t = PBDouble(d[@"totalGb"], 0);
        if (t > 0) {
            double p = (u / t) * 100.0;
            [disks addObject:@{
                @"l": PBString(d[@"name"], @"Disk"),
                @"r": [NSString stringWithFormat:@"%.0f%%", p],
                @"p": @(p),
                @"c": [UIColor colorWithRed:148/255.0f green:163/255.0f blue:184/255.0f alpha:1.0f]
            }];
        }
    }

    while (self.mainRows.count < mains.count) [self.mainRows addObject:[self makeBarRow]];
    while (self.diskRows.count < disks.count) [self.diskRows addObject:[self makeBarRow]];

    for (NSUInteger i = 0; i < self.mainRows.count; i++) {
        UIView *row = self.mainRows[i];
        row.hidden = (i >= mains.count);
        if (row.hidden) continue;
        NSDictionary *it = mains[i];
        ((UILabel *)[row viewWithTag:1]).text = it[@"l"];
        ((UILabel *)[row viewWithTag:2]).text = it[@"r"];
        [[row viewWithTag:3] viewWithTag:4].backgroundColor = it[@"c"];
        row.accessibilityValue = [it[@"p"] stringValue];
    }
    for (NSUInteger i = 0; i < self.diskRows.count; i++) {
        UIView *row = self.diskRows[i];
        row.hidden = (i >= disks.count);
        if (row.hidden) continue;
        NSDictionary *it = disks[i];
        ((UILabel *)[row viewWithTag:1]).text = it[@"l"];
        ((UILabel *)[row viewWithTag:2]).text = it[@"r"];
        [[row viewWithTag:3] viewWithTag:4].backgroundColor = it[@"c"];
        row.accessibilityValue = [it[@"p"] stringValue];
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    NSMutableArray *visMain = [NSMutableArray array];
    for (UIView *v in self.mainRows) if (!v.hidden) [visMain addObject:v];
    NSMutableArray *visDisk = [NSMutableArray array];
    for (UIView *v in self.diskRows) if (!v.hidden) [visDisk addObject:v];

    NSUInteger bands = visMain.count + (visDisk.count > 0 ? 1 : 0);
    if (bands == 0) return;
    CGFloat bandH = b.size.height / (CGFloat)bands;
    CGFloat y = b.origin.y + 4.0f;

    for (UIView *row in visMain) {
        row.frame = CGRectMake(b.origin.x, y, b.size.width, bandH);
        [row viewWithTag:1].frame = CGRectMake(0, 0, b.size.width * 0.62f, 15.0f);
        [row viewWithTag:2].frame = CGRectMake(b.size.width * 0.62f, 0, b.size.width * 0.38f, 15.0f);
        UIView *track = [row viewWithTag:3];
        track.frame = CGRectMake(0, 19.0f, b.size.width, 5.0f);
        double pct = [row.accessibilityValue doubleValue];
        [track viewWithTag:4].frame = CGRectMake(0, 0, b.size.width * (CGFloat)(MAX(0.0, MIN(100.0, pct)) / 100.0), 5.0f);
        y += bandH;
    }

    if (visDisk.count > 0) {
        CGFloat gap = 10.0f;
        CGFloat dw = (b.size.width - gap * (CGFloat)(visDisk.count - 1)) / (CGFloat)visDisk.count;
        for (NSUInteger i = 0; i < visDisk.count; i++) {
            UIView *row = visDisk[i];
            row.frame = CGRectMake(b.origin.x + (CGFloat)i * (dw + gap), y, dw, bandH);
            [row viewWithTag:1].frame = CGRectMake(0, 0, dw * 0.55f, 15.0f);
            [row viewWithTag:2].frame = CGRectMake(dw * 0.55f, 0, dw * 0.45f, 15.0f);
            UIView *track = [row viewWithTag:3];
            track.frame = CGRectMake(0, 19.0f, dw, 5.0f);
            double pct = [row.accessibilityValue doubleValue];
            [track viewWithTag:4].frame = CGRectMake(0, 0, dw * (CGFloat)(MAX(0.0, MIN(100.0, pct)) / 100.0), 5.0f);
        }
    }
}

@end

#pragma mark - 5. PBMediaWidgetView (OLED Now Playing matching Screenshots 1 & 3)

@interface PBMediaWidgetView ()
@property (nonatomic, strong) UIImageView *artView;
@property (nonatomic, strong) UILabel *appLabel;
@property (nonatomic, strong) UIButton *playerBtn;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) PBPillSlider *seekSlider;
@property (nonatomic, strong) UILabel *posLabel;
@property (nonatomic, strong) UILabel *durLabel;
@property (nonatomic, strong) UIButton *prevBtn;
@property (nonatomic, strong) UIButton *playBtn;
@property (nonatomic, strong) UIButton *nextBtn;
@property (nonatomic, strong) UIButton *muteBtn;
@property (nonatomic, strong) PBPillSlider *volSlider;
@property (nonatomic, strong) UILabel *volNumLabel;
@property (nonatomic, assign) long long durMs;
@property (nonatomic, assign) BOOL isPlaying;
@end

@implementation PBMediaWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.hidesHeader = YES;

        _artView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _artView.contentMode = UIViewContentModeScaleAspectFill;
        _artView.clipsToBounds = YES;
        _artView.layer.cornerRadius = 11.0f;
        _artView.backgroundColor = theme.cardHighlightColor;
        [self addSubview:_artView];

        _appLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _appLabel.font = [PBTheme boldFontOfSize:9.5f];
        _appLabel.textColor = theme.warnColor;
        [self addSubview:_appLabel];

        _playerBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        _playerBtn.titleLabel.font = [PBTheme tabularRegularFontOfSize:10.0f];
        [_playerBtn setTitleColor:theme.mutedColor forState:UIControlStateNormal];
        [_playerBtn addTarget:self action:@selector(onSwitchPlayer) forControlEvents:UIControlEventTouchUpInside];
        _playerBtn.hidden = YES;
        [self addSubview:_playerBtn];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.font = [PBTheme boldFontOfSize:15.5f];
        _titleLabel.textColor = theme.textColor;
        _titleLabel.text = @"Keine Wiedergabe";
        [self addSubview:_titleLabel];

        _artistLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _artistLabel.font = [PBTheme regularFontOfSize:12.5f];
        _artistLabel.textColor = theme.mutedColor;
        [self addSubview:_artistLabel];

        __weak typeof(self) weakSelf = self;
        _seekSlider = [[PBPillSlider alloc] initWithFrame:CGRectZero];
        _seekSlider.thickPillStyle = NO;
        _seekSlider.trackColor = theme.trackColor;
        _seekSlider.fillColor = theme.textColor;
        _seekSlider.thumbColor = theme.textColor;
        _seekSlider.onCommitValue = ^(float frac) {
            PBMediaWidgetView *s = weakSelf;
            if (!s || s.durMs <= 0) return;
            long long target = (long long)((double)frac * (double)s.durMs);
            [s.client postJSON:[NSString stringWithFormat:@"/api/media/seek?ms=%lld", target] body:nil completion:nil];
        };
        [self addSubview:_seekSlider];

        _posLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _posLabel.font = [PBTheme tabularRegularFontOfSize:10.5f];
        _posLabel.textColor = theme.mutedColor;
        [self addSubview:_posLabel];

        _durLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _durLabel.font = [PBTheme tabularRegularFontOfSize:10.5f];
        _durLabel.textColor = theme.mutedColor;
        _durLabel.textAlignment = NSTextAlignmentRight;
        [self addSubview:_durLabel];

        _prevBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        [_prevBtn setImage:[PBTheme vectorIcon:@"prev" size:16.0f color:theme.textColor] forState:UIControlStateNormal];
        [_prevBtn addTarget:self action:@selector(onPrev) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_prevBtn];

        // Signature big WHITE circular Play/Pause button (matching Screenshots 1 & 3!)
        _playBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        _playBtn.backgroundColor = theme.textColor;
        _playBtn.layer.cornerRadius = 21.0f;
        [_playBtn setImage:[PBTheme vectorIcon:@"play" size:18.0f color:theme.backgroundColor] forState:UIControlStateNormal];
        [_playBtn addTarget:self action:@selector(onPlayPause) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_playBtn];

        _nextBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        [_nextBtn setImage:[PBTheme vectorIcon:@"next" size:16.0f color:theme.textColor] forState:UIControlStateNormal];
        [_nextBtn addTarget:self action:@selector(onNext) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_nextBtn];

        _muteBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        [_muteBtn setImage:[PBTheme vectorIcon:@"speaker" size:14.0f color:theme.textColor] forState:UIControlStateNormal];
        [_muteBtn addTarget:self action:@selector(onMute) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_muteBtn];

        _volSlider = [[PBPillSlider alloc] initWithFrame:CGRectZero];
        _volSlider.thickPillStyle = NO;
        _volSlider.trackColor = [UIColor colorWithRed:42/255.0f green:42/255.0f blue:48/255.0f alpha:0.65f];
        _volSlider.fillColor = [UIColor colorWithRed:110/255.0f green:110/255.0f blue:122/255.0f alpha:0.8f];
        _volSlider.thumbColor = theme.textColor;
        _volSlider.onValueChanged = ^(float frac) {
            PBMediaWidgetView *s = weakSelf;
            if (s) s.volNumLabel.text = [NSString stringWithFormat:@"%.0f", frac * 100.0f];
        };
        _volSlider.onCommitValue = ^(float frac) {
            PBMediaWidgetView *s = weakSelf;
            if (!s) return;
            NSInteger lvl = (NSInteger)llround(frac * 100.0);
            [s.client postJSON:[NSString stringWithFormat:@"/api/volume?level=%ld", (long)lvl] body:nil completion:nil];
        };
        [self addSubview:_volSlider];

        _volNumLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _volNumLabel.font = [PBTheme tabularRegularFontOfSize:11.0f];
        _volNumLabel.textColor = theme.mutedColor;
        _volNumLabel.textAlignment = NSTextAlignmentRight;
        [self addSubview:_volNumLabel];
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
    NSDictionary *audio = PBDict(snapshot.state[@"mediaAudio"]) ?: PBDict(snapshot.state[@"audio"]);

    NSString *title = PBString(m[@"title"], @"");
    NSString *artist = PBString(m[@"artist"], @"");
    NSString *app = [PBString(m[@"app"], @"") uppercaseString];
    BOOL playing = PBBool(m[@"playing"], NO);
    NSArray *players = PBArray(m[@"players"]);

    self.appLabel.text = app.length > 0 ? app : @"MEDIA";
    self.playerBtn.hidden = (players.count <= 1);
    if (players.count > 1) {
        NSInteger pIdx = PBInt(m[@"playerIndex"], 0) + 1;
        [self.playerBtn setTitle:[NSString stringWithFormat:@"‹ %ld/%lu ›", (long)pIdx, (unsigned long)players.count] forState:UIControlStateNormal];
    }

    self.titleLabel.text = title.length > 0 ? title : @"Keine Wiedergabe";
    self.artistLabel.text = artist;
    self.artView.image = snapshot.albumArt;

    if (playing != self.isPlaying) {
        self.isPlaying = playing;
        [self.playBtn setImage:[PBTheme vectorIcon:(playing ? @"pause" : @"play") size:17.0f color:self.theme.backgroundColor] forState:UIControlStateNormal];
    }

    BOOL muted = PBBool(audio[@"muted"], NO);
    NSInteger vol = PBInt(audio[@"volume"], 0);
    [self.muteBtn setImage:[PBTheme vectorIcon:(muted ? @"mute" : @"speaker") size:14.0f color:(muted ? self.theme.errColor : self.theme.textColor)] forState:UIControlStateNormal];
    if (!self.volSlider.isTrackingTouch) {
        self.volSlider.value = (float)vol / 100.0f;
        self.volNumLabel.text = [NSString stringWithFormat:@"%ld", (long)vol];
    }

    long long pos = PBLongLong(m[@"posMs"], 0) + (playing ? PBLongLong(m[@"ageMs"], 0) : 0);
    long long dur = PBLongLong(m[@"durMs"], 0);
    self.durMs = dur;
    if (dur > 0) {
        if (!self.seekSlider.isTrackingTouch) {
            self.seekSlider.value = (float)MAX(0.0, MIN(1.0, (double)pos / (double)dur));
        }
        self.posLabel.text = PBFormatDurationMs(pos);
        self.durLabel.text = PBFormatDurationMs(dur);
    } else {
        if (!self.seekSlider.isTrackingTouch) self.seekSlider.value = 0.0f;
        self.posLabel.text = @"";
        self.durLabel.text = @"";
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    CGFloat playSize = MIN(42.0f, MAX(32.0f, b.size.height * 0.26f));
    self.playBtn.layer.cornerRadius = playSize * 0.5f;

    CGFloat botY = CGRectGetMaxY(b) - playSize;
    CGFloat seekH = 16.0f;
    CGFloat timeH = 14.0f;
    CGFloat seekY = botY - timeH - seekH - 4.0f;

    CGFloat topH = MAX(42.0f, seekY - b.origin.y - 8.0f);
    CGFloat artSide = (b.size.width > 200.0f) ? MIN(topH, 74.0f) : 0.0f;
    if (artSide > 0) {
        self.artView.hidden = NO;
        self.artView.frame = CGRectMake(b.origin.x, b.origin.y, artSide, artSide);
    } else {
        self.artView.hidden = YES;
    }

    CGFloat tx = b.origin.x + (artSide > 0 ? artSide + 14.0f : 0.0f);
    CGFloat tw = MAX(20.0f, CGRectGetMaxX(b) - tx);
    CGSize appSz = [self.appLabel sizeThatFits:CGSizeMake(tw, 14.0f)];
    self.appLabel.frame = CGRectMake(tx, b.origin.y + 4.0f, MIN(tw, appSz.width + 4.0f), 14.0f);
    if (!self.playerBtn.hidden) {
        self.playerBtn.frame = CGRectMake(CGRectGetMaxX(self.appLabel.frame) + 6.0f, b.origin.y + 3.0f, 56.0f, 16.0f);
    }
    self.titleLabel.frame = CGRectMake(tx, b.origin.y + 20.0f, tw, 22.0f);
    self.artistLabel.frame = CGRectMake(tx, b.origin.y + 43.0f, tw, 18.0f);

    self.seekSlider.frame = CGRectMake(b.origin.x, seekY, b.size.width, seekH);
    self.posLabel.frame = CGRectMake(b.origin.x, seekY + seekH, 54.0f, timeH);
    self.durLabel.frame = CGRectMake(CGRectGetMaxX(b) - 54.0f, seekY + seekH, 54.0f, timeH);

    // Bottom transport + inline volume bar
    CGFloat x = b.origin.x;
    self.prevBtn.frame = CGRectMake(x, botY + (playSize - 32.0f) * 0.5f, 32.0f, 32.0f);
    x += 36.0f;
    self.playBtn.frame = CGRectMake(x, botY, playSize, playSize);
    x += playSize + 6.0f;
    self.nextBtn.frame = CGRectMake(x, botY + (playSize - 32.0f) * 0.5f, 32.0f, 32.0f);
    x += 40.0f;

    CGFloat rem = CGRectGetMaxX(b) - x;
    BOOL showInlineVol = (rem >= 96.0f);
    self.muteBtn.hidden = !showInlineVol;
    self.volSlider.hidden = !showInlineVol;
    self.volNumLabel.hidden = !showInlineVol;
    if (showInlineVol) {
        self.muteBtn.frame = CGRectMake(x, botY + (playSize - 28.0f) * 0.5f, 26.0f, 28.0f);
        CGFloat numW = 28.0f;
        self.volNumLabel.frame = CGRectMake(CGRectGetMaxX(b) - numW, botY + (playSize - 18.0f) * 0.5f, numW, 18.0f);
        self.volSlider.frame = CGRectMake(x + 28.0f, botY + (playSize - 22.0f) * 0.5f, MAX(30.0f, CGRectGetMinX(self.volNumLabel.frame) - (x + 34.0f)), 22.0f);
    }
}

@end

#pragma mark - 6. PBVolumeWidgetView (Fat Pill Slider + 3 Circular Buttons matching Screenshots 1 & 3)

@interface PBVolumeWidgetView ()
@property (nonatomic, strong) PBPillSlider *pillSlider;
@property (nonatomic, strong) UILabel *pctLabel;
@property (nonatomic, strong) UIButton *muteBtn;
@property (nonatomic, strong) UIButton *downBtn;
@property (nonatomic, strong) UIButton *upBtn;
@property (nonatomic, assign) NSInteger currentVol;
@end

@implementation PBVolumeWidgetView

- (UIButton *)makeCircleBtn:(NSString *)iconName action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.backgroundColor = self.theme.buttonBgColor;
    b.layer.cornerRadius = 17.0f;
    b.layer.borderWidth = 1.0f;
    b.layer.borderColor = self.theme.borderColor.CGColor;
    [b setImage:[PBTheme vectorIcon:iconName size:14.0f color:self.theme.textColor] forState:UIControlStateNormal];
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        [self setHeaderTitle:@"VOLUME" color:theme.mutedColor];

        __weak typeof(self) weakSelf = self;
        _pillSlider = [[PBPillSlider alloc] initWithFrame:CGRectZero];
        _pillSlider.thickPillStyle = YES;
        _pillSlider.trackColor = [UIColor colorWithRed:26/255.0f green:26/255.0f blue:32/255.0f alpha:1.0f];
        _pillSlider.fillColor = [UIColor colorWithRed:74/255.0f green:74/255.0f blue:84/255.0f alpha:1.0f];
        _pillSlider.onValueChanged = ^(float frac) {
            PBVolumeWidgetView *s = weakSelf;
            if (!s) return;
            s.currentVol = (NSInteger)llround(frac * 100.0);
            s.pctLabel.text = [NSString stringWithFormat:@"%ld%%", (long)s.currentVol];
        };
        _pillSlider.onCommitValue = ^(float frac) {
            PBVolumeWidgetView *s = weakSelf;
            if (!s) return;
            NSInteger lvl = (NSInteger)llround(frac * 100.0);
            s.currentVol = lvl;
            [s.client postJSON:[NSString stringWithFormat:@"/api/volume?level=%ld", (long)lvl] body:nil completion:nil];
        };
        [self addSubview:_pillSlider];

        _pctLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _pctLabel.font = [PBTheme tabularRegularFontOfSize:17.0f];
        _pctLabel.textColor = theme.textColor;
        _pctLabel.textAlignment = NSTextAlignmentRight;
        _pctLabel.text = @"--";
        [self addSubview:_pctLabel];

        _muteBtn = [self makeCircleBtn:@"mute" action:@selector(onMute)];
        _downBtn = [self makeCircleBtn:@"minus" action:@selector(onStepDown)];
        _upBtn = [self makeCircleBtn:@"plus" action:@selector(onStepUp)];
        [self addSubview:_muteBtn];
        [self addSubview:_downBtn];
        [self addSubview:_upBtn];
    }
    return self;
}

- (void)onMute { [self.client postJSON:@"/api/volume?op=mute" body:nil completion:nil]; }
- (void)onStepDown {
    NSInteger lvl = MAX(0, self.currentVol - 5);
    self.currentVol = lvl;
    self.pillSlider.value = (float)lvl / 100.0f;
    self.pctLabel.text = [NSString stringWithFormat:@"%ld%%", (long)lvl];
    [self.client postJSON:[NSString stringWithFormat:@"/api/volume?level=%ld", (long)lvl] body:nil completion:nil];
}
- (void)onStepUp {
    NSInteger lvl = MIN(100, self.currentVol + 5);
    self.currentVol = lvl;
    self.pillSlider.value = (float)lvl / 100.0f;
    self.pctLabel.text = [NSString stringWithFormat:@"%ld%%", (long)lvl];
    [self.client postJSON:[NSString stringWithFormat:@"/api/volume?level=%ld", (long)lvl] body:nil completion:nil];
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *audio = PBDict(snapshot.state[@"audio"]);
    if (!audio) return;
    NSInteger vol = PBInt(audio[@"volume"], 0);
    BOOL muted = PBBool(audio[@"muted"], NO);
    if (!self.pillSlider.isTrackingTouch) {
        self.currentVol = vol;
        self.pillSlider.value = (float)vol / 100.0f;
        self.pctLabel.text = [NSString stringWithFormat:@"%ld%%", (long)vol];
    }
    [self.muteBtn setImage:[PBTheme vectorIcon:(muted ? @"mute" : @"speaker") size:14.0f color:(muted ? self.theme.errColor : self.theme.textColor)] forState:UIControlStateNormal];
    self.muteBtn.layer.borderColor = (muted ? self.theme.errColor : self.theme.borderColor).CGColor;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    CGFloat btnD = 34.0f;
    CGFloat btnY = CGRectGetMaxY(b) - btnD;
    CGFloat sliderAreaH = MAX(28.0f, btnY - b.origin.y - 10.0f);
    CGFloat sliderY = b.origin.y + (sliderAreaH - 26.0f) * 0.5f;

    CGFloat pctW = 50.0f;
    self.pillSlider.frame = CGRectMake(b.origin.x, sliderY, MAX(40.0f, b.size.width - pctW - 10.0f), 26.0f);
    self.pctLabel.frame = CGRectMake(CGRectGetMaxX(b) - pctW, sliderY, pctW, 26.0f);

    CGFloat gap = 10.0f;
    CGFloat totalW = btnD * 3.0f + gap * 2.0f;
    CGFloat bx = b.origin.x + (b.size.width - totalW) * 0.5f;
    self.muteBtn.frame = CGRectMake(bx, btnY, btnD, btnD);
    self.downBtn.frame = CGRectMake(bx + btnD + gap, btnY, btnD, btnD);
    self.upBtn.frame = CGRectMake(bx + (btnD + gap) * 2.0f, btnY, btnD, btnD);
}

@end

#pragma mark - 7. PBShortcutsWidgetView (Petrol/Teal Bento Action Tiles, Big Button & Long-Press Support)

@interface PBShortcutsWidgetView ()
@property (nonatomic, strong) NSMutableArray *buttons;
@property (nonatomic, copy) NSArray *shortcuts;
@property (nonatomic, copy) NSString *lastSig;
@property (nonatomic, strong) NSMutableDictionary *iconCache; // scId -> UIImage*
@property (nonatomic, assign) BOOL suppressNextTap;
@end

@implementation PBShortcutsWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        [self setHeaderTitle:@"SHORTCUTS" color:theme.mutedColor];
        _buttons = [NSMutableArray array];
        _iconCache = [NSMutableDictionary dictionary];
        if ([self.widgetType isEqualToString:@"button"]) self.hidesHeader = YES;
    }
    return self;
}

- (void)loadIconForShortcut:(NSDictionary *)sc intoImageView:(UIImageView *)iv fallbackLabel:(UILabel *)glyph {
    NSString *scId = PBString(sc[@"id"], @"");
    id rev = sc[@"iconRev"];
    if (scId.length == 0 || !rev || rev == [NSNull null]) return;
    UIImage *cached = self.iconCache[scId];
    if (cached) {
        iv.image = cached;
        iv.hidden = NO;
        glyph.hidden = YES;
        return;
    }
    NSString *path = [NSString stringWithFormat:@"/api/shortcuts/icon?id=%@", PBPercentEncodeQueryValue(scId)];
    __weak typeof(self) weakSelf = self;
    __weak UIImageView *weakIV = iv;
    __weak UILabel *weakGlyph = glyph;
    [self.client getData:path completion:^(NSInteger status, NSString *ct, NSData *data, NSError *err) {
        UIImage *img = (status == 200) ? [PBWidgetCardView downscaledImageFromData:data maxDimension:96.0f] : nil;
        if (!img) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            PBShortcutsWidgetView *s = weakSelf;
            if (!s) return;
            s.iconCache[scId] = img;
            if (weakIV) { weakIV.image = img; weakIV.hidden = NO; }
            if (weakGlyph) weakGlyph.hidden = YES;
        });
    }];
}

- (void)rebuildButtons:(NSArray *)list {
    for (UIButton *b in self.buttons) [b removeFromSuperview];
    [self.buttons removeAllObjects];
    self.shortcuts = list;

    BOOL singleTile = (list.count == 1) || [self.widgetType isEqualToString:@"button"];
    self.hidesHeader = singleTile;

    for (NSUInteger i = 0; i < list.count; i++) {
        NSDictionary *sc = PBDict(list[i]);
        if (!sc) continue;
        NSString *icon = PBString(sc[@"icon"], @"");
        NSString *label = PBString(sc[@"label"], PBString(sc[@"id"], @"Aktion"));
        NSString *hex = PBString(sc[@"color"], @"");
        UIColor *tint = hex.length > 0 ? [PBTheme colorFromHex:hex fallback:self.theme.infoColor] : self.theme.infoColor;

        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.tag = (NSInteger)i;
        btn.backgroundColor = hex.length > 0 ? [tint colorWithAlphaComponent:0.18f] : self.theme.petrolColor;
        btn.layer.borderColor = [tint colorWithAlphaComponent:0.48f].CGColor;
        btn.layer.borderWidth = 1.0f;
        btn.layer.cornerRadius = singleTile ? 16.0f : 12.0f;
        btn.clipsToBounds = YES;

        UIView *emblem = [[UIView alloc] initWithFrame:CGRectZero];
        emblem.tag = 90;
        emblem.backgroundColor = [UIColor colorWithRed:244/255.0f green:244/255.0f blue:246/255.0f alpha:0.95f];
        emblem.clipsToBounds = YES;
        emblem.userInteractionEnabled = NO;
        [btn addSubview:emblem];

        UILabel *glyph = [[UILabel alloc] initWithFrame:CGRectZero];
        glyph.tag = 91;
        glyph.textAlignment = NSTextAlignmentCenter;
        glyph.textColor = self.theme.backgroundColor;
        glyph.font = [PBTheme boldFontOfSize:18.0f];
        glyph.text = icon.length > 0 ? icon : [[label substringToIndex:MIN((NSUInteger)1, label.length)] uppercaseString];
        glyph.userInteractionEnabled = NO;
        [emblem addSubview:glyph];

        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectZero];
        iv.tag = 93;
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.hidden = YES;
        iv.userInteractionEnabled = NO;
        [emblem addSubview:iv];

        UILabel *cap = [[UILabel alloc] initWithFrame:CGRectZero];
        cap.tag = 92;
        cap.textAlignment = NSTextAlignmentCenter;
        cap.textColor = self.theme.textColor;
        cap.font = [PBTheme mediumFontOfSize:12.5f];
        cap.text = label;
        cap.lineBreakMode = NSLineBreakByTruncatingTail;
        cap.userInteractionEnabled = NO;
        [btn addSubview:cap];

        [btn addTarget:self action:@selector(onTapShortcut:) forControlEvents:UIControlEventTouchUpInside];
        if (PBBool(sc[@"hold"], NO)) {
            UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onHoldShortcut:)];
            lp.minimumPressDuration = 0.5;
            [btn addGestureRecognizer:lp];
        }

        [self loadIconForShortcut:sc intoImageView:iv fallbackLabel:glyph];
        [self addSubview:btn];
        [self.buttons addObject:btn];
    }
    [self setNeedsLayout];
}

- (void)runShortcutAtIndex:(NSUInteger)idx hold:(BOOL)hold sender:(UIButton *)sender {
    if (idx >= self.shortcuts.count) return;
    NSDictionary *sc = PBDict(self.shortcuts[idx]);
    NSString *scId = PBString(sc[@"id"], @"");
    NSString *label = PBString(sc[@"label"], scId);
    if (scId.length == 0) return;

    sender.alpha = 0.50f;
    [UIView animateWithDuration:0.22 animations:^{ sender.alpha = 1.0f; }];

    NSString *path = hold
        ? [NSString stringWithFormat:@"/api/run/%@?hold=true", PBPercentEncodeQueryValue(scId)]
        : [NSString stringWithFormat:@"/api/run/%@", PBPercentEncodeQueryValue(scId)];

    NSString *lowId = [scId lowercaseString];
    NSString *lowLbl = [label lowercaseString];
    BOOL looksLikeMonitorOff = ([lowId rangeOfString:@"monitor"].location != NSNotFound
                                || [lowId rangeOfString:@"screen"].location != NSNotFound
                                || [lowId rangeOfString:@"display"].location != NSNotFound
                                || [lowLbl rangeOfString:@"bildschirm"].location != NSNotFound
                                || [lowLbl rangeOfString:@"monitor"].location != NSNotFound
                                || [lowLbl rangeOfString:@"screen off"].location != NSNotFound);

    __weak typeof(self) weakSelf = self;
    [self.client postJSON:path body:nil completion:^(NSInteger status, id json, NSError *err) {
        if (status >= 200 && status < 300) {
            return;
        }
        // Fallback for built-in monitor-off command if /api/run/{id} failed
        if (looksLikeMonitorOff && !hold && weakSelf) {
            [weakSelf.client postJSON:@"/api/controls/command/monitor-off" body:nil completion:^(NSInteger s2, id j2, NSError *e2) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    NSDictionary *d2 = PBDict(j2);
                    BOOL ok2 = (s2 == 200) && (d2[@"ok"] == nil || PBBool(d2[@"ok"], YES));
                    if (!ok2) {
                        [PBWidgetCardView postToast:PBString(d2[@"error"], @"Bildschirm ausschalten fehlgeschlagen") isError:YES];
                    }
                });
            }];
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *msg = PBString(PBDict(json)[@"error"], PBString(PBDict(json)[@"detail"], [NSString stringWithFormat:@"Shortcut '%@' fehlgeschlagen", label]));
            [PBWidgetCardView postToast:msg isError:YES];
        });
    }];
}

- (void)onTapShortcut:(UIButton *)sender {
    if (self.suppressNextTap) {
        self.suppressNextTap = NO;
        return;
    }
    [self runShortcutAtIndex:(NSUInteger)sender.tag hold:NO sender:sender];
}

- (void)onHoldShortcut:(UILongPressGestureRecognizer *)gr {
    if (gr.state == UIGestureRecognizerStateBegan && [gr.view isKindOfClass:[UIButton class]]) {
        self.suppressNextTap = YES;
        [self runShortcutAtIndex:(NSUInteger)gr.view.tag hold:YES sender:(UIButton *)gr.view];
    }
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSArray *all = PBArray(snapshot.config[@"shortcuts"]) ?: @[];
    NSMutableArray *filtered = [NSMutableArray array];

    if ([self.widgetType isEqualToString:@"button"]) {
        NSString *wantId = PBString(self.options[@"id"], PBString(self.options[@"shortcut"], @""));
        NSDictionary *match = nil;
        if (wantId.length > 0) {
            for (id item in all) {
                if ([PBString(PBDict(item)[@"id"], @"") isEqualToString:wantId]) {
                    match = PBDict(item);
                    break;
                }
            }
        }
        if (!match && all.count > 0) match = PBDict(all.firstObject);
        if (match) [filtered addObject:match];
    } else {
        NSArray *onlyIds = PBArray(self.options[@"ids"]);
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
    }

    NSString *sig = [NSString stringWithFormat:@"%lu", (unsigned long)filtered.count];
    for (id item in filtered) {
        NSDictionary *d = PBDict(item);
        if (!d) continue;
        sig = [sig stringByAppendingFormat:@"|%@:%@:%@:%d", PBString(d[@"id"], @""), PBString(d[@"label"], @""), PBString(d[@"iconRev"], @""), PBBool(d[@"hold"], NO)];
    }
    if (![sig isEqualToString:self.lastSig]) {
        self.lastSig = sig;
        [self rebuildButtons:filtered];
    }

    NSDictionary *toggles = PBDict(snapshot.state[@"toggles"]);
    for (UIButton *btn in self.buttons) {
        NSUInteger idx = (NSUInteger)btn.tag;
        if (idx >= self.shortcuts.count) continue;
        NSDictionary *sc = PBDict(self.shortcuts[idx]);
        NSString *scId = PBString(sc[@"id"], @"");
        BOOL active = PBBool(toggles[scId], NO);
        NSString *hex = PBString(sc[@"color"], @"");
        UIColor *tint = hex.length > 0 ? [PBTheme colorFromHex:hex fallback:self.theme.infoColor] : self.theme.infoColor;
        btn.layer.borderColor = [tint colorWithAlphaComponent:(active ? 0.90f : 0.45f)].CGColor;
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.buttons.count == 0) return;

    CGRect b = (self.buttons.count == 1) ? self.bounds : [self contentBounds];
    NSInteger cols = (self.buttons.count == 1) ? 1 : MAX(1, PBInt(self.options[@"columns"], 3));
    if (b.size.width < 300.0f && cols > 3) cols = 3;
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
        UIView *emblem = [btn viewWithTag:90];
        UILabel *glyph = (UILabel *)[emblem viewWithTag:91];
        UIImageView *iv = (UIImageView *)[emblem viewWithTag:93];
        UILabel *cap = (UILabel *)[btn viewWithTag:92];
        CGFloat d = MAX(26.0f, MIN(52.0f, MIN(cellW, cellH) * 0.36f));
        emblem.frame = CGRectMake((cellW - d) * 0.5f, (cellH - d - 18.0f) * 0.5f, d, d);
        emblem.layer.cornerRadius = d * 0.5f;
        glyph.frame = emblem.bounds;
        iv.frame = CGRectInset(emblem.bounds, 5.0f, 5.0f);
        glyph.font = [PBTheme boldFontOfSize:MAX(13.0f, d * 0.46f)];
        cap.frame = CGRectMake(8.0f, cellH - 24.0f, cellW - 16.0f, 18.0f);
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
        [self setHeaderTitle:@"AI QUOTAS" color:theme.mutedColor];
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
        _emptyLabel.font = [PBTheme regularFontOfSize:12.5f];
        _emptyLabel.text = @"Keine AI-Quotas konfiguriert";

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
        if (!foundProv) foundProv = PBDict(providers.firstObject);
        NSArray *limits = PBArray(foundProv[@"limits"]) ?: @[];
        NSDictionary *lim = (wantLim >= 0 && (NSUInteger)wantLim < limits.count) ? PBDict(limits[(NSUInteger)wantLim]) : PBDict(limits.firstObject);
        if (!foundProv || !lim) {
            self.ringCanvas.hidden = YES;
            self.ringPctLabel.hidden = YES;
            self.ringSubLabel.hidden = YES;
            self.emptyLabel.hidden = NO;
            return;
        }
        self.emptyLabel.hidden = YES;
        self.ringCanvas.hidden = NO;
        self.ringPctLabel.hidden = NO;
        self.ringSubLabel.hidden = NO;

        double pct = PBDouble(lim[@"pct"], 0.0);
        UIColor *col = [self colorForSeverity:PBString(lim[@"severity"], @"") pct:pct];
        [self setHeaderTitle:PBString(foundProv[@"name"], @"AI") color:col];
        self.ringCanvas.fillColor = col;
        self.ringCanvas.trackColor = self.theme.trackColor;
        self.ringCanvas.fraction = (CGFloat)(pct / 100.0);
        self.ringPctLabel.text = [NSString stringWithFormat:@"%.0f%%", pct];
        NSString *rst = PBFormatTimeRemaining(PBLongLong(lim[@"resetsAt"], 0));
        self.ringSubLabel.text = rst.length > 0 ? [NSString stringWithFormat:@"%@ · %@", PBString(lim[@"label"], @""), rst] : PBString(lim[@"label"], @"");
        [self setNeedsLayout];
        return;
    }

    self.ringCanvas.hidden = YES;
    self.ringPctLabel.hidden = YES;
    self.ringSubLabel.hidden = YES;

    NSMutableArray *entries = [NSMutableArray array];
    for (id pObj in providers) {
        NSDictionary *p = PBDict(pObj);
        if (!p || !PBBool(p[@"installed"], YES)) continue;
        NSString *pName = PBString(p[@"name"], PBString(p[@"id"], @"AI"));
        for (id lObj in PBArray(p[@"limits"])) {
            NSDictionary *l = PBDict(lObj);
            if (!l) continue;
            double pct = PBDouble(l[@"pct"], 0.0);
            NSString *rst = PBFormatTimeRemaining(PBLongLong(l[@"resetsAt"], 0));
            [entries addObject:@{
                @"l": [NSString stringWithFormat:@"%@ · %@", pName, PBString(l[@"label"], @"Limit")],
                @"r": rst.length > 0 ? [NSString stringWithFormat:@"%.0f%% (%@)", pct, rst] : [NSString stringWithFormat:@"%.0f%%", pct],
                @"p": @(pct),
                @"c": [self colorForSeverity:PBString(l[@"severity"], @"") pct:pct]
            }];
            if (entries.count >= 6) break;
        }
        if (entries.count >= 6) break;
    }

    self.emptyLabel.hidden = (entries.count > 0);
    while (self.rows.count < entries.count) {
        UIView *row = [[UIView alloc] initWithFrame:CGRectZero];
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
        l.tag = 1;
        l.font = [PBTheme mediumFontOfSize:11.5f];
        UILabel *r = [[UILabel alloc] initWithFrame:CGRectZero];
        r.tag = 2;
        r.font = [PBTheme tabularRegularFontOfSize:11.0f];
        r.textAlignment = NSTextAlignmentRight;
        UIView *tr = [[UIView alloc] initWithFrame:CGRectZero];
        tr.tag = 3;
        tr.backgroundColor = self.theme.trackColor;
        tr.layer.cornerRadius = 2.5f;
        UIView *fl = [[UIView alloc] initWithFrame:CGRectZero];
        fl.tag = 4;
        fl.layer.cornerRadius = 2.5f;
        [tr addSubview:fl];
        [row addSubview:l];
        [row addSubview:r];
        [row addSubview:tr];
        [self addSubview:row];
        [self.rows addObject:row];
    }

    for (NSUInteger i = 0; i < self.rows.count; i++) {
        UIView *row = self.rows[i];
        row.hidden = (i >= entries.count);
        if (row.hidden) continue;
        NSDictionary *e = entries[i];
        UILabel *l = (UILabel *)[row viewWithTag:1];
        UILabel *r = (UILabel *)[row viewWithTag:2];
        UIView *fl = [[row viewWithTag:3] viewWithTag:4];
        l.text = e[@"l"];
        l.textColor = self.theme.textColor;
        r.text = e[@"r"];
        r.textColor = self.theme.mutedColor;
        fl.backgroundColor = e[@"c"];
        row.accessibilityValue = [e[@"p"] stringValue];
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    self.emptyLabel.frame = b;

    if (self.ringMode) {
        CGFloat subH = 16.0f;
        CGFloat availH = MAX(24.0f, b.size.height - subH - 4.0f);
        CGFloat side = MIN(b.size.width, availH);
        CGRect rf = CGRectMake(b.origin.x + (b.size.width - side) * 0.5f, b.origin.y + (availH - side) * 0.5f, side, side);
        self.ringCanvas.frame = rf;
        self.ringPctLabel.font = [PBTheme tabularLightFontOfSize:MAX(14.0f, MIN(28.0f, side * 0.28f))];
        self.ringPctLabel.frame = CGRectInset(rf, side * 0.16f, side * 0.25f);
        self.ringSubLabel.frame = CGRectMake(b.origin.x, CGRectGetMaxY(b) - subH, b.size.width, subH);
        return;
    }

    NSUInteger vis = 0;
    for (UIView *v in self.rows) if (!v.hidden) vis++;
    if (vis == 0) return;
    CGFloat rowH = MIN(34.0f, b.size.height / (CGFloat)vis);
    CGFloat y = b.origin.y;
    for (UIView *row in self.rows) {
        if (row.hidden) continue;
        row.frame = CGRectMake(b.origin.x, y, b.size.width, rowH);
        [row viewWithTag:1].frame = CGRectMake(0, 0, b.size.width * 0.62f, 15.0f);
        [row viewWithTag:2].frame = CGRectMake(b.size.width * 0.62f, 0, b.size.width * 0.38f, 15.0f);
        UIView *tr = [row viewWithTag:3];
        tr.frame = CGRectMake(0, 18.0f, b.size.width, 5.0f);
        double p = [row.accessibilityValue doubleValue];
        [tr viewWithTag:4].frame = CGRectMake(0, 0, b.size.width * (CGFloat)(MAX(0.0, MIN(100.0, p)) / 100.0), 5.0f);
        y += rowH;
    }
}

@end

#pragma mark - 9. PBSessionsWidgetView

@interface PBSessionsWidgetView () <UITableViewDataSource>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, copy) NSArray *sessions;
@end

@implementation PBSessionsWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        [self setHeaderTitle:@"AI SESSIONS" color:theme.cpuColor];
        _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _tableView.backgroundColor = [UIColor clearColor];
        _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
        _tableView.dataSource = self;
        _tableView.rowHeight = 40.0f;
        [self addSubview:_tableView];

        _emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _emptyLabel.textAlignment = NSTextAlignmentCenter;
        _emptyLabel.textColor = theme.dimColor;
        _emptyLabel.font = [PBTheme regularFontOfSize:12.5f];
        _emptyLabel.text = @"Keine aktiven AI-Sessions";
        [self addSubview:_emptyLabel];
    }
    return self;
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSArray *s = PBArray(snapshot.work[@"sessions"]) ?: @[];
    self.sessions = s;
    self.subHeaderLabel.text = s.count > 0 ? [NSString stringWithFormat:@"%lu aktiv", (unsigned long)s.count] : @"";
    self.emptyLabel.hidden = (s.count > 0);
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
        cell.textLabel.font = [PBTheme mediumFontOfSize:12.5f];
        cell.detailTextLabel.font = [PBTheme tabularRegularFontOfSize:10.5f];
    }
    NSDictionary *s = PBDict(self.sessions[(NSUInteger)indexPath.row]);
    NSString *st = [PBString(s[@"state"], @"") lowercaseString];
    UIColor *dotCol = [st isEqualToString:@"running"] ? self.theme.okColor
                    : ([st isEqualToString:@"waiting"] ? self.theme.warnColor : self.theme.mutedColor);
    cell.textLabel.text = [NSString stringWithFormat:@"● %@ — %@", PBString(s[@"project"], @"Session"), PBString(s[@"tool"], @"AI")];
    cell.textLabel.textColor = dotCol;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@ tok · %@",
                                 PBString(s[@"state"], @""),
                                 PBFormatShortTokens(PBLongLong(s[@"tokens"], 0)),
                                 PBString(s[@"branch"], @"")];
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
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, copy) NSArray *items;
@end

@implementation PBGitHubWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        [self setHeaderTitle:@"GITHUB" color:theme.infoColor];
        _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _tableView.backgroundColor = [UIColor clearColor];
        _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
        _tableView.dataSource = self;
        _tableView.rowHeight = 38.0f;
        [self addSubview:_tableView];

        _emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _emptyLabel.textAlignment = NSTextAlignmentCenter;
        _emptyLabel.textColor = theme.dimColor;
        _emptyLabel.font = [PBTheme regularFontOfSize:12.5f];
        _emptyLabel.text = @"Keine offenen PRs";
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
    self.subHeaderLabel.text = notes > 0 ? [NSString stringWithFormat:@"%ld ungelesen", (long)notes] : PBString(gh[@"user"], @"");
    self.emptyLabel.hidden = (all.count > 0);
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return (NSInteger)self.items.count; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"PBGhCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.font = [PBTheme mediumFontOfSize:12.5f];
        cell.detailTextLabel.font = [PBTheme tabularRegularFontOfSize:10.5f];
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

#pragma mark - 11. PBProcessesWidgetView (Compact TOP CPU with 16px Icon Badges matching Screenshot 2)

static UIColor *PBProcessBadgeColor(NSString *name) {
    NSString *low = [name lowercaseString] ?: @"";
    if ([low rangeOfString:@"firefox"].location != NSNotFound) return [UIColor colorWithRed:249/255.0f green:115/255.0f blue:22/255.0f alpha:1.0f];
    if ([low rangeOfString:@"discord"].location != NSNotFound) return [UIColor colorWithRed:88/255.0f green:101/255.0f blue:242/255.0f alpha:1.0f];
    if ([low rangeOfString:@"spotify"].location != NSNotFound) return [UIColor colorWithRed:30/255.0f green:215/255.0f blue:96/255.0f alpha:1.0f];
    if ([low rangeOfString:@"nvidia"].location != NSNotFound) return [UIColor colorWithRed:132/255.0f green:204/255.0f blue:22/255.0f alpha:1.0f];
    if ([low rangeOfString:@"riot"].location != NSNotFound || [low rangeOfString:@"vanguard"].location != NSNotFound) return [UIColor colorWithRed:239/255.0f green:68/255.0f blue:68/255.0f alpha:1.0f];
    if ([low rangeOfString:@"explorer"].location != NSNotFound) return [UIColor colorWithRed:234/255.0f green:179/255.0f blue:8/255.0f alpha:1.0f];
    if ([low rangeOfString:@"xbox"].location != NSNotFound) return [UIColor colorWithRed:192/255.0f green:132/255.0f blue:252/255.0f alpha:1.0f];
    NSArray *pal = @[
        [UIColor colorWithRed:56/255.0f green:189/255.0f blue:248/255.0f alpha:1.0f],
        [UIColor colorWithRed:167/255.0f green:139/255.0f blue:250/255.0f alpha:1.0f],
        [UIColor colorWithRed:46/255.0f green:229/255.0f blue:157/255.0f alpha:1.0f],
        [UIColor colorWithRed:244/255.0f green:114/255.0f blue:182/255.0f alpha:1.0f],
        [UIColor colorWithRed:96/255.0f green:165/255.0f blue:250/255.0f alpha:1.0f],
        [UIColor colorWithRed:251/255.0f green:146/255.0f blue:60/255.0f alpha:1.0f]
    ];
    return pal[low.hash % pal.count];
}

@interface PBProcessesWidgetView () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, copy) NSArray *groups;
@end

@implementation PBProcessesWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        [self setHeaderTitle:@"TOP CPU" color:theme.errColor];
        _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _tableView.backgroundColor = [UIColor clearColor];
        _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
        _tableView.dataSource = self;
        _tableView.delegate = self;
        _tableView.rowHeight = 25.0f;
        [self addSubview:_tableView];
    }
    return self;
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSArray *g = PBArray(snapshot.procs[@"groups"]) ?: @[];
    self.groups = g;
    NSNumber *cpu = PBNumber(PBDict(snapshot.state[@"pc"])[@"cpu"]);
    NSString *hdr = cpu ? [NSString stringWithFormat:@"TOP CPU (%.0f%%)", cpu.doubleValue] : @"TOP CPU";
    [self setHeaderTitle:hdr color:self.theme.errColor];
    self.subHeaderLabel.text = @"";
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)MIN((NSUInteger)30, self.groups.count);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"PBProcOledCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.selectedBackgroundView = [[UIView alloc] initWithFrame:CGRectZero];
        cell.selectedBackgroundView.backgroundColor = [UIColor colorWithWhite:1.0f alpha:0.06f];

        UILabel *badge = [[UILabel alloc] initWithFrame:CGRectMake(0, 4.5f, 16.0f, 16.0f)];
        badge.tag = 10;
        badge.textAlignment = NSTextAlignmentCenter;
        badge.font = [PBTheme boldFontOfSize:9.5f];
        badge.textColor = [UIColor whiteColor];
        badge.layer.cornerRadius = 4.0f;
        badge.clipsToBounds = YES;
        [cell.contentView addSubview:badge];

        UILabel *nameLbl = [[UILabel alloc] initWithFrame:CGRectZero];
        nameLbl.tag = 11;
        nameLbl.lineBreakMode = NSLineBreakByTruncatingTail;
        nameLbl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [cell.contentView addSubview:nameLbl];

        UILabel *valLbl = [[UILabel alloc] initWithFrame:CGRectZero];
        valLbl.tag = 12;
        valLbl.font = [PBTheme tabularRegularFontOfSize:11.5f];
        valLbl.textAlignment = NSTextAlignmentRight;
        valLbl.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
        [cell.contentView addSubview:valLbl];
    }

    CGFloat cw = tableView.bounds.size.width;
    UILabel *badge = (UILabel *)[cell.contentView viewWithTag:10];
    UILabel *nameLbl = (UILabel *)[cell.contentView viewWithTag:11];
    UILabel *valLbl = (UILabel *)[cell.contentView viewWithTag:12];
    nameLbl.frame = CGRectMake(24.0f, 2.0f, MAX(40.0f, cw - 78.0f), 21.0f);
    valLbl.frame = CGRectMake(cw - 50.0f, 2.0f, 48.0f, 21.0f);

    NSDictionary *p = PBDict(self.groups[(NSUInteger)indexPath.row]);
    BOOL locked = PBBool(p[@"locked"], NO);
    cell.selectionStyle = locked ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
    NSString *name = PBString(p[@"title"], @"");
    if (name.length == 0) name = PBString(p[@"name"], @"Process");
    NSInteger cnt = PBInt(p[@"count"], 1);
    double cpu = PBDouble(p[@"cpu"], 0.0);

    badge.backgroundColor = PBProcessBadgeColor(name);
    badge.text = [[name substringToIndex:MIN((NSUInteger)1, name.length)] uppercaseString];

    NSMutableAttributedString *att = [[NSMutableAttributedString alloc] initWithString:name attributes:@{
        NSFontAttributeName: [PBTheme regularFontOfSize:12.0f],
        NSForegroundColorAttributeName: locked ? self.theme.mutedColor : self.theme.textColor
    }];
    if (cnt > 1) {
        [att appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@" ×%ld", (long)cnt] attributes:@{
            NSFontAttributeName: [PBTheme tabularRegularFontOfSize:11.0f],
            NSForegroundColorAttributeName: self.theme.dimColor
        }]];
    }
    nameLbl.attributedText = att;

    valLbl.text = [NSString stringWithFormat:@"%.1f%%", cpu];
    valLbl.textColor = (cpu >= 20.0) ? self.theme.errColor : ((cpu >= 2.0) ? self.theme.textColor : self.theme.mutedColor);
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
        [self setHeaderTitle:PBString(self.options[@"title"], self.widgetType) color:theme.mutedColor];
        _bodyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _bodyLabel.numberOfLines = 0;
        _bodyLabel.textColor = theme.textColor;
        _bodyLabel.font = [PBTheme regularFontOfSize:13.5f];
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
        self.bodyLabel.font = [PBTheme tabularLightFontOfSize:28.0f];
        self.bodyLabel.text = unit.length > 0 && ![val isEqualToString:@"--"] ? [NSString stringWithFormat:@"%@%@", val, unit] : val;
    } else if ([self.widgetType isEqualToString:@"inbox"]) {
        NSDictionary *items = PBDict(snapshot.pushData[@"items"]);
        NSMutableArray *lines = [NSMutableArray array];
        for (NSString *k in items) {
            NSDictionary *it = PBDict(items[k]);
            if (it) [lines addObject:[NSString stringWithFormat:@"%@: %@", k, PBString(it[@"value"], @"")]];
            if (lines.count >= 6) break;
        }
        self.bodyLabel.text = lines.count > 0 ? [lines componentsJoinedByString:@"\n"] : @"Keine Push-Daten";
    } else if ([self.widgetType isEqualToString:@"forecast"]) {
        NSDictionary *daily = PBDict(snapshot.weather[@"daily"]);
        NSArray *dates = PBArray(daily[@"time"]);
        NSArray *hi = PBArray(daily[@"temperature_2m_max"]);
        NSArray *lo = PBArray(daily[@"temperature_2m_min"]);
        NSArray *codes = PBArray(daily[@"weather_code"]);
        NSMutableArray *lines = [NSMutableArray array];
        for (NSUInteger i = 0; i < MIN((NSUInteger)5, dates.count); i++) {
            NSString *d = PBString(dates[i], @"");
            if (d.length >= 10) d = [d substringFromIndex:5];
            double h = (i < hi.count) ? [hi[i] doubleValue] : 0;
            double l = (i < lo.count) ? [lo[i] doubleValue] : 0;
            NSInteger c = (i < codes.count) ? [codes[i] integerValue] : -1;
            [lines addObject:[NSString stringWithFormat:@"%@   %.0f° / %.0f°   %@", d, h, l, PBWeatherDescription(c)]];
        }
        self.bodyLabel.font = [PBTheme tabularRegularFontOfSize:13.0f];
        self.bodyLabel.text = lines.count > 0 ? [lines componentsJoinedByString:@"\n"] : @"Lade Wetter…";
    } else if ([self.widgetType isEqualToString:@"onair"]) {
        NSDictionary *priv = PBDict(snapshot.state[@"privacy"]);
        BOOL cam = PBBool(priv[@"camera"], NO);
        BOOL mic = PBBool(priv[@"mic"], NO);
        BOOL live = cam || mic;
        self.bodyLabel.textAlignment = NSTextAlignmentCenter;
        self.bodyLabel.font = [PBTheme boldFontOfSize:22.0f];
        self.bodyLabel.text = live ? @"● ON AIR" : @"OFF AIR";
        self.bodyLabel.textColor = live ? self.theme.errColor : self.theme.dimColor;
        self.layer.borderColor = (live ? self.theme.errColor : self.theme.borderColor).CGColor;
        if (live) {
            NSMutableArray *who = [NSMutableArray array];
            if (cam) [who addObject:@"Kamera"];
            if (mic) [who addObject:@"Mikrofon"];
            self.subHeaderLabel.text = [who componentsJoinedByString:@" + "];
        } else {
            self.subHeaderLabel.text = @"Bereit";
        }
    } else if ([self.widgetType isEqualToString:@"command"]) {
        NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
        double every = MAX(5.0, PBDouble(self.options[@"every"], 30.0));
        if ((now - self.lastCommandFetch) >= every) {
            self.lastCommandFetch = now;
            NSString *path = [NSString stringWithFormat:@"/api/widget/%@/%@/command",
                              PBPercentEncodeQueryValue(self.pageId),
                              PBPercentEncodeQueryValue(self.widgetId)];
            __weak typeof(self) weakSelf = self;
            [self.client getJSON:path completion:^(NSInteger status, id json, NSError *err) {
                if (status == 200 && PBDict(json)) {
                    NSString *out = PBString(json[@"out"], PBString(json[@"error"], @""));
                    dispatch_async(dispatch_get_main_queue(), ^{
                        weakSelf.commandOutput = out;
                        weakSelf.bodyLabel.font = [PBTheme tabularRegularFontOfSize:12.0f];
                        weakSelf.bodyLabel.text = out;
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

#pragma mark - 13. PBTimerWidgetView

@interface PBTimerWidgetView ()
@property (nonatomic, strong) UILabel *clockLabel;
@property (nonatomic, strong) UIButton *startBtn;
@property (nonatomic, strong) UIButton *resetBtn;
@property (nonatomic, assign) BOOL running;
@property (nonatomic, assign) BOOL countUp;
@property (nonatomic, assign) NSInteger initialSeconds;
@property (nonatomic, assign) NSInteger seconds;
@end

@implementation PBTimerWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        _countUp = [self.widgetType isEqualToString:@"stopwatch"];
        NSInteger mins = PBInt(self.options[@"minutes"], [self.widgetType isEqualToString:@"pomodoro"] ? 25 : 5);
        _initialSeconds = _countUp ? 0 : MAX(60, mins * 60);
        _seconds = _initialSeconds;
        [self setHeaderTitle:self.widgetType color:theme.mutedColor];

        _clockLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _clockLabel.textAlignment = NSTextAlignmentCenter;
        _clockLabel.font = [PBTheme tabularLightFontOfSize:40.0f];
        _clockLabel.textColor = theme.textColor;
        _clockLabel.adjustsFontSizeToFitWidth = YES;
        _clockLabel.minimumScaleFactor = 0.4f;
        [self addSubview:_clockLabel];

        _startBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        [_startBtn setTitle:@"Start" forState:UIControlStateNormal];
        [_startBtn setTitleColor:theme.backgroundColor forState:UIControlStateNormal];
        _startBtn.titleLabel.font = [PBTheme boldFontOfSize:13.0f];
        _startBtn.backgroundColor = theme.cpuColor;
        _startBtn.layer.cornerRadius = 10.0f;
        [_startBtn addTarget:self action:@selector(onToggle) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_startBtn];

        _resetBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        [_resetBtn setTitle:@"Reset" forState:UIControlStateNormal];
        [_resetBtn setTitleColor:theme.textColor forState:UIControlStateNormal];
        _resetBtn.titleLabel.font = [PBTheme mediumFontOfSize:13.0f];
        _resetBtn.backgroundColor = theme.buttonBgColor;
        _resetBtn.layer.cornerRadius = 10.0f;
        _resetBtn.layer.borderWidth = 1.0f;
        _resetBtn.layer.borderColor = theme.borderColor.CGColor;
        [_resetBtn addTarget:self action:@selector(onReset) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_resetBtn];

        [self refreshText];
    }
    return self;
}

- (void)onToggle {
    self.running = !self.running;
    [self.startBtn setTitle:(self.running ? @"Pause" : @"Start") forState:UIControlStateNormal];
}

- (void)onReset {
    self.running = NO;
    self.seconds = self.initialSeconds;
    [self.startBtn setTitle:@"Start" forState:UIControlStateNormal];
    [self refreshText];
}

- (void)tickSecond {
    if (!self.running) return;
    if (self.countUp) {
        self.seconds += 1;
    } else {
        if (self.seconds > 0) self.seconds -= 1;
        else {
            self.running = NO;
            [self.startBtn setTitle:@"Fertig" forState:UIControlStateNormal];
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

#pragma mark - 14. PBDiscordWidgetView (Filtered Single-Server Grid, Large Controls & General Server Chat)

@interface PBDiscordWidgetView () <UITableViewDataSource>
@property (nonatomic, strong) UIColor *blurpleColor;
@property (nonatomic, strong) UILabel *channelTitleLabel;
@property (nonatomic, strong) UIButton *muteBtn;
@property (nonatomic, strong) UIButton *deafenBtn;
@property (nonatomic, strong) UIButton *modeBtn;
@property (nonatomic, strong) UIButton *leaveBtn;

// Speaker chips row
@property (nonatomic, strong) UIScrollView *membersScroll;
// Filtered server pill selector (shows ONLY favorites / active server, 1 expanded at a time!)
@property (nonatomic, strong) UIScrollView *serversScroll;
@property (nonatomic, strong) NSMutableArray *serverButtons;
// Channel Bento grid box (ONLY the selected server's voice channels!)
@property (nonatomic, strong) UIView *channelsBox;
@property (nonatomic, strong) UILabel *guildHeaderLabel;
@property (nonatomic, strong) UIScrollView *channelsScroll;
@property (nonatomic, strong) NSMutableArray *channelButtons;

// Chat / Pings pill header & table
@property (nonatomic, strong) UIView *chatHeaderPill;
@property (nonatomic, strong) UILabel *chatHeaderLabel;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;

@property (nonatomic, copy) NSArray *members;
@property (nonatomic, copy) NSArray *allChannels;
@property (nonatomic, copy) NSArray *visibleGuilds;    // Array of @{ @"id": gid, @"name": name, @"channels": @[...] }
@property (nonatomic, copy) NSArray *displayedChannels; // Channels of selectedGuildId ONLY
@property (nonatomic, copy) NSString *selectedGuildId;
@property (nonatomic, copy) NSString *lastWatchedGuildId;
@property (nonatomic, copy) NSArray *notifications;
@property (nonatomic, copy) NSArray *chatMessages;
@property (nonatomic, copy) NSString *activeChannelId;
@property (nonatomic, copy) NSString *activeGuildId;
@property (nonatomic, copy) NSString *activeGuildName;
@property (nonatomic, copy) NSString *autoChatGuildId;
@property (nonatomic, assign) BOOL chatPickInFlight;
@property (nonatomic, assign) BOOL inCall;
@property (nonatomic, copy) NSString *lastMembersSig;
@property (nonatomic, copy) NSString *lastChannelsSig;
@end

@implementation PBDiscordWidgetView

- (UIButton *)makeIconToolBtn:(NSString *)icon action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.backgroundColor = self.theme.cardHighlightColor;
    b.layer.cornerRadius = 12.0f;
    b.layer.borderWidth = 1.0f;
    b.layer.borderColor = self.theme.borderColor.CGColor;
    if (icon) [b setImage:[PBTheme vectorIcon:icon size:21.0f color:self.theme.textColor] forState:UIControlStateNormal];
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.hidesHeader = YES;
        _blurpleColor = [UIColor colorWithRed:88/255.0f green:101/255.0f blue:242/255.0f alpha:1.0f];
        _serverButtons = [NSMutableArray array];
        _channelButtons = [NSMutableArray array];

        _channelTitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _channelTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_channelTitleLabel];

        _muteBtn = [self makeIconToolBtn:@"mic" action:@selector(onMute)];
        _deafenBtn = [self makeIconToolBtn:@"headphones" action:@selector(onDeafen)];
        _modeBtn = [self makeIconToolBtn:nil action:@selector(onInputMode)];
        _modeBtn.titleLabel.font = [PBTheme boldFontOfSize:12.5f];
        [_modeBtn setTitle:@"VAD" forState:UIControlStateNormal];
        [_modeBtn setTitleColor:theme.textColor forState:UIControlStateNormal];
        _leaveBtn = [self makeIconToolBtn:@"leave" action:@selector(onLeave)];
        [self addSubview:_muteBtn];
        [self addSubview:_deafenBtn];
        [self addSubview:_modeBtn];
        [self addSubview:_leaveBtn];

        _membersScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
        _membersScroll.showsHorizontalScrollIndicator = NO;
        [self addSubview:_membersScroll];

        _serversScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
        _serversScroll.showsHorizontalScrollIndicator = NO;
        [self addSubview:_serversScroll];

        _channelsBox = [[UIView alloc] initWithFrame:CGRectZero];
        _channelsBox.backgroundColor = [UIColor colorWithRed:22/255.0f green:22/255.0f blue:29/255.0f alpha:1.0f];
        _channelsBox.layer.cornerRadius = 14.0f;
        _channelsBox.layer.borderWidth = 1.0f;
        _channelsBox.layer.borderColor = theme.borderColor.CGColor;
        _channelsBox.clipsToBounds = YES;
        [self addSubview:_channelsBox];

        _guildHeaderLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _guildHeaderLabel.font = [PBTheme boldFontOfSize:12.0f];
        _guildHeaderLabel.textColor = theme.textColor;
        [_channelsBox addSubview:_guildHeaderLabel];

        _channelsScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
        [_channelsBox addSubview:_channelsScroll];

        // Chat / Pings pill bar + list
        _chatHeaderPill = [[UIView alloc] initWithFrame:CGRectZero];
        _chatHeaderPill.backgroundColor = [UIColor colorWithRed:24/255.0f green:24/255.0f blue:31/255.0f alpha:1.0f];
        _chatHeaderPill.layer.cornerRadius = 10.0f;
        _chatHeaderPill.layer.borderWidth = 1.0f;
        _chatHeaderPill.layer.borderColor = theme.borderColor.CGColor;
        [self addSubview:_chatHeaderPill];

        _chatHeaderLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _chatHeaderLabel.font = [PBTheme mediumFontOfSize:12.5f];
        _chatHeaderLabel.textColor = theme.textColor;
        [_chatHeaderPill addSubview:_chatHeaderLabel];

        _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _tableView.backgroundColor = [UIColor clearColor];
        _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
        _tableView.dataSource = self;
        _tableView.rowHeight = 40.0f;
        [self addSubview:_tableView];

        _emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _emptyLabel.textAlignment = NSTextAlignmentCenter;
        _emptyLabel.numberOfLines = 2;
        _emptyLabel.font = [PBTheme regularFontOfSize:12.0f];
        _emptyLabel.textColor = theme.dimColor;
        _emptyLabel.text = @"Verbinde mit Discord…";
        [self addSubview:_emptyLabel];
    }
    return self;
}

- (BOOL)isBarOnly { return [self.widgetType isEqualToString:@"discord-bar"] || [self.widgetType isEqualToString:@"discord-controls"]; }
- (BOOL)isPingsOnly { return [self.widgetType isEqualToString:@"discord-pings"]; }
- (BOOL)isChatOnly { return [self.widgetType isEqualToString:@"discord-chat"]; }

- (void)sendDiscordAction:(NSString *)action query:(NSString *)query {
    NSMutableString *path = [NSMutableString stringWithFormat:@"/api/discord/%@", PBPercentEncodeQueryValue(action)];
    if (query.length > 0) [path appendFormat:@"?%@", query];
    [self.client postJSON:path body:nil completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (status == 200) {
                [[NSNotificationCenter defaultCenter] postNotificationName:PBDiscordDidActNotification object:nil];
            } else {
                [PBWidgetCardView postToast:PBString(PBDict(json)[@"error"], @"Discord-Aktion fehlgeschlagen") isError:YES];
            }
        });
    }];
}

- (void)onMute { [self sendDiscordAction:@"mute" query:nil]; }
- (void)onDeafen { [self sendDiscordAction:@"deafen" query:nil]; }
- (void)onInputMode { [self sendDiscordAction:@"inputmode" query:nil]; }
- (void)onLeave { [self sendDiscordAction:@"leave" query:nil]; }

- (void)onTapServerPill:(UIButton *)sender {
    NSUInteger idx = (NSUInteger)sender.tag;
    if (idx >= self.visibleGuilds.count) return;
    NSDictionary *g = self.visibleGuilds[idx];
    NSString *gid = PBString(g[@"id"], @"");
    if (gid.length > 0 && ![gid isEqualToString:self.selectedGuildId]) {
        self.selectedGuildId = gid;
        self.lastChannelsSig = nil;
        [self rebuildServerAndChannelUI];
        [self watchSelectedGuildIfNeeded];
    }
}

- (void)onTapChannelBtn:(UIButton *)sender {
    NSUInteger idx = (NSUInteger)sender.tag;
    if (idx >= self.displayedChannels.count) return;
    NSString *chId = PBString(PBDict(self.displayedChannels[idx])[@"id"], @"");
    if (chId.length > 0) {
        [self sendDiscordAction:@"join" query:[NSString stringWithFormat:@"channel=%@", PBPercentEncodeQueryValue(chId)]];
    }
}

- (void)watchSelectedGuildIfNeeded {
    if (self.selectedGuildId.length == 0 || [self.selectedGuildId isEqualToString:self.lastWatchedGuildId]) return;
    self.lastWatchedGuildId = self.selectedGuildId;
    NSString *p = [NSString stringWithFormat:@"/api/discord/watch?guilds=%@", PBPercentEncodeQueryValue(self.selectedGuildId)];
    [self.client postJSON:p body:nil completion:nil];
}

/// Automatically switches /api/discord/chat to the general (or first) TEXT channel of the server whose voice call we are in!
- (void)autoSelectServerGeneralChatForGuild:(NSString *)guildId {
    if (guildId.length == 0 || self.chatPickInFlight) return;
    self.chatPickInFlight = YES;
    NSString *pickPath = [NSString stringWithFormat:@"/api/discord/chat?picker=true&guild=%@", PBPercentEncodeQueryValue(guildId)];
    __weak typeof(self) weakSelf = self;
    [self.client getJSON:pickPath completion:^(NSInteger status, id json, NSError *err) {
        if (status != 200 || !PBDict(json)) {
            dispatch_async(dispatch_get_main_queue(), ^{ weakSelf.chatPickInFlight = NO; });
            return;
        }
        NSArray *textChans = PBArray(json[@"channels"]) ?: @[];
        if (textChans.count == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                weakSelf.chatPickInFlight = NO;
                weakSelf.autoChatGuildId = guildId;
            });
            return;
        }

        // Priority: 1) exact/clean "allgemein" or "general", 2) contains "allgemein"/"general"/"hauptchat", 3) first text channel
        NSString *chosenId = nil;
        NSCharacterSet *letters = [NSCharacterSet alphanumericCharacterSet];
        for (id cObj in textChans) {
            NSDictionary *c = PBDict(cObj);
            NSString *raw = [PBString(c[@"name"], @"") lowercaseString];
            NSString *clean = [[raw componentsSeparatedByCharactersInSet:[letters invertedSet]] componentsJoinedByString:@""];
            if ([clean isEqualToString:@"allgemein"] || [clean isEqualToString:@"general"]) {
                chosenId = PBString(c[@"id"], @"");
                break;
            }
        }
        if (chosenId.length == 0) {
            for (id cObj in textChans) {
                NSDictionary *c = PBDict(cObj);
                NSString *raw = [PBString(c[@"name"], @"") lowercaseString];
                if ([raw rangeOfString:@"allgemein"].location != NSNotFound
                    || [raw rangeOfString:@"general"].location != NSNotFound
                    || [raw rangeOfString:@"hauptchat"].location != NSNotFound) {
                    chosenId = PBString(c[@"id"], @"");
                    break;
                }
            }
        }
        if (chosenId.length == 0) {
            chosenId = PBString(PBDict(textChans.firstObject)[@"id"], @"");
        }
        if (chosenId.length == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{ weakSelf.chatPickInFlight = NO; });
            return;
        }

        NSString *choosePath = [NSString stringWithFormat:@"/api/discord/chat/choose?channel=%@", PBPercentEncodeQueryValue(chosenId)];
        [weakSelf.client postJSON:choosePath body:nil completion:^(NSInteger s2, id j2, NSError *e2) {
            dispatch_async(dispatch_get_main_queue(), ^{
                PBDiscordWidgetView *s = weakSelf;
                if (!s) return;
                s.chatPickInFlight = NO;
                if (s2 == 200) {
                    s.autoChatGuildId = guildId;
                    [[NSNotificationCenter defaultCenter] postNotificationName:PBRefreshFeedNotification
                                                                        object:nil
                                                                      userInfo:@{ @"feed": @"discordChat" }];
                }
            });
        }];
    }];
}

- (void)rebuildMemberChips {
    for (UIView *v in self.membersScroll.subviews) [v removeFromSuperview];
    CGFloat x = 0.0f;
    for (id mObj in self.members) {
        NSDictionary *m = PBDict(mObj);
        if (!m) continue;
        NSString *name = PBString(m[@"name"], @"User");
        BOOL speaking = PBBool(m[@"speaking"], NO);
        BOOL muted = PBBool(m[@"muted"], NO) || PBBool(m[@"deafened"], NO);

        UIView *chip = [[UIView alloc] initWithFrame:CGRectZero];
        chip.backgroundColor = speaking
            ? [UIColor colorWithRed:34/255.0f green:45/255.0f blue:88/255.0f alpha:1.0f]
            : self.theme.cardHighlightColor;
        chip.layer.cornerRadius = 16.0f;
        chip.layer.borderWidth = 1.0f;
        chip.layer.borderColor = (speaking ? self.theme.activeBorderColor : self.theme.borderColor).CGColor;

        UILabel *av = [[UILabel alloc] initWithFrame:CGRectMake(4.0f, 4.0f, 24.0f, 24.0f)];
        av.backgroundColor = PBProcessBadgeColor(name);
        av.layer.cornerRadius = 12.0f;
        av.clipsToBounds = YES;
        av.textAlignment = NSTextAlignmentCenter;
        av.font = [PBTheme boldFontOfSize:11.0f];
        av.textColor = [UIColor whiteColor];
        av.text = [[name substringToIndex:MIN((NSUInteger)1, name.length)] uppercaseString];
        [chip addSubview:av];

        UILabel *nl = [[UILabel alloc] initWithFrame:CGRectZero];
        nl.font = [PBTheme mediumFontOfSize:12.5f];
        nl.textColor = muted ? self.theme.mutedColor : self.theme.textColor;
        nl.text = muted ? [NSString stringWithFormat:@"%@ (Mute)", name] : name;
        CGSize ns = [nl sizeThatFits:CGSizeMake(140.0f, 24.0f)];
        nl.frame = CGRectMake(34.0f, 4.0f, MIN(120.0f, ns.width + 2.0f), 24.0f);
        [chip addSubview:nl];

        CGFloat cw = CGRectGetMaxX(nl.frame) + 12.0f;
        chip.frame = CGRectMake(x, 0, cw, 32.0f);
        [self.membersScroll addSubview:chip];
        x += cw + 8.0f;
    }
    self.membersScroll.contentSize = CGSizeMake(x, 32.0f);
}

- (void)rebuildServerAndChannelUI {
    for (UIView *v in self.serverButtons) [v removeFromSuperview];
    [self.serverButtons removeAllObjects];
    for (UIView *v in self.channelButtons) [v removeFromSuperview];
    [self.channelButtons removeAllObjects];

    // Pick which server's channels to show inside channelsBox (ONLY ONE server!)
    NSDictionary *chosenGuild = nil;
    for (NSDictionary *g in self.visibleGuilds) {
        if ([PBString(g[@"id"], @"") isEqualToString:self.selectedGuildId]) {
            chosenGuild = g;
            break;
        }
    }
    if (!chosenGuild && self.visibleGuilds.count > 0) {
        chosenGuild = self.visibleGuilds.firstObject;
        self.selectedGuildId = PBString(chosenGuild[@"id"], @"");
    }

    // Build compact horizontal server pills (only visible/filtered servers!)
    CGFloat sx = 0.0f;
    for (NSUInteger i = 0; i < self.visibleGuilds.count; i++) {
        NSDictionary *g = self.visibleGuilds[i];
        NSString *gid = PBString(g[@"id"], @"");
        NSString *gname = PBString(g[@"name"], @"Server");
        BOOL isSel = [gid isEqualToString:self.selectedGuildId];
        BOOL isHere = (self.activeGuildId.length > 0 && [gid isEqualToString:self.activeGuildId]);

        UIButton *sb = [UIButton buttonWithType:UIButtonTypeCustom];
        sb.tag = (NSInteger)i;
        sb.backgroundColor = isSel
            ? [UIColor colorWithRed:38/255.0f green:42/255.0f blue:82/255.0f alpha:1.0f]
            : self.theme.cardHighlightColor;
        sb.layer.cornerRadius = 15.0f;
        sb.layer.borderWidth = 1.0f;
        sb.layer.borderColor = (isSel ? self.theme.activeBorderColor : self.theme.borderColor).CGColor;
        sb.titleLabel.font = [PBTheme mediumFontOfSize:11.5f];
        NSString *title = isHere ? [@"● " stringByAppendingString:gname] : gname;
        [sb setTitle:title forState:UIControlStateNormal];
        [sb setTitleColor:(isSel ? self.theme.textColor : self.theme.mutedColor) forState:UIControlStateNormal];
        sb.contentEdgeInsets = UIEdgeInsetsMake(0, 12.0f, 0, 12.0f);
        [sb sizeToFit];
        CGFloat pw = MAX(60.0f, MIN(170.0f, sb.bounds.size.width + 6.0f));
        sb.frame = CGRectMake(sx, 0, pw, 30.0f);
        [sb addTarget:self action:@selector(onTapServerPill:) forControlEvents:UIControlEventTouchUpInside];
        [self.serversScroll addSubview:sb];
        [self.serverButtons addObject:sb];
        sx += pw + 8.0f;
    }
    self.serversScroll.contentSize = CGSizeMake(sx, 30.0f);

    NSArray *chans = PBArray(chosenGuild[@"channels"]) ?: @[];
    self.displayedChannels = chans;
    NSString *gTitle = PBString(chosenGuild[@"name"], @"Voice-Kanäle");
    self.guildHeaderLabel.text = [NSString stringWithFormat:@"● %@  (%lu Kanäle)", gTitle, (unsigned long)chans.count];

    for (NSUInteger i = 0; i < chans.count; i++) {
        NSDictionary *ch = PBDict(chans[i]);
        if (!ch) continue;
        NSString *cid = PBString(ch[@"id"], @"");
        NSString *cname = PBString(ch[@"name"], @"Voice");
        NSInteger cnt = PBInt(ch[@"count"], (NSInteger)PBArray(ch[@"people"]).count);
        BOOL active = (self.activeChannelId.length > 0 && [cid isEqualToString:self.activeChannelId]);

        UIButton *tile = [UIButton buttonWithType:UIButtonTypeCustom];
        tile.tag = (NSInteger)i;
        tile.backgroundColor = active
            ? [UIColor colorWithRed:38/255.0f green:42/255.0f blue:82/255.0f alpha:1.0f]
            : [UIColor colorWithRed:29/255.0f green:29/255.0f blue:37/255.0f alpha:1.0f];
        tile.layer.cornerRadius = 10.0f;
        tile.layer.borderWidth = 1.0f;
        tile.layer.borderColor = (active ? self.theme.activeBorderColor : self.theme.borderColor).CGColor;
        tile.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        tile.contentEdgeInsets = UIEdgeInsetsMake(6.0f, 10.0f, 6.0f, 8.0f);
        tile.titleLabel.numberOfLines = 2;
        tile.titleLabel.font = [PBTheme mediumFontOfSize:11.5f];

        NSMutableAttributedString *att = [[NSMutableAttributedString alloc] initWithString:cname attributes:@{
            NSFontAttributeName: [PBTheme mediumFontOfSize:11.5f],
            NSForegroundColorAttributeName: self.theme.textColor
        }];
        if (cnt > 0) {
            [att appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"\n● %ld", (long)cnt] attributes:@{
                NSFontAttributeName: [PBTheme tabularBoldFontOfSize:10.0f],
                NSForegroundColorAttributeName: self.theme.cpuColor
            }]];
        }
        [tile setAttributedTitle:att forState:UIControlStateNormal];
        [tile addTarget:self action:@selector(onTapChannelBtn:) forControlEvents:UIControlEventTouchUpInside];
        [self.channelsScroll addSubview:tile];
        [self.channelButtons addObject:tile];
    }
    [self setNeedsLayout];
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *dc = PBDict(snapshot.discord);
    if (!dc) {
        self.emptyLabel.text = snapshot.online ? @"Lade Discord…" : @"PC offline";
        self.emptyLabel.hidden = NO;
        return;
    }

    NSDictionary *snap = PBDict(dc[@"snapshot"]);
    BOOL connected = PBBool(snap[@"connected"], NO);
    NSString *chId = PBString(snap[@"channelId"], @"");
    NSString *chName = PBString(snap[@"channelName"], @"");
    BOOL muted = PBBool(snap[@"muted"], NO);
    BOOL deafened = PBBool(snap[@"deafened"], NO);
    NSString *inputMode = PBString(snap[@"inputMode"], @"");

    self.activeChannelId = chId;
    self.inCall = (chId.length > 0 || chName.length > 0);
    self.members = PBArray(snap[@"members"]) ?: @[];
    self.allChannels = PBArray(snap[@"channels"]) ?: @[];
    self.notifications = PBArray(snap[@"notifications"]) ?: @[];

    // Resolve active voice call's guildId & guildName from channels list
    NSString *foundGid = @"";
    NSString *foundGname = @"";
    if (chId.length > 0) {
        for (id cObj in self.allChannels) {
            NSDictionary *c = PBDict(cObj);
            if ([PBString(c[@"id"], @"") isEqualToString:chId]) {
                foundGid = PBString(c[@"guildId"], @"");
                foundGname = PBString(c[@"guild"], @"");
                break;
            }
        }
    }
    BOOL activeGuildChanged = (foundGid.length > 0 && ![foundGid isEqualToString:self.activeGuildId]);
    self.activeGuildId = foundGid;
    self.activeGuildName = foundGname;

    // Group voice channels by server & apply favorites filter (never dump every server at once!)
    NSSet *favG = [NSSet setWithArray:PBArray(self.options[@"favGuilds"]) ?: @[]];
    NSSet *favC = [NSSet setWithArray:PBArray(self.options[@"favChannels"]) ?: @[]];
    BOOL hasFavs = (favG.count > 0 || favC.count > 0);

    NSMutableArray *guildOrder = [NSMutableArray array];
    NSMutableDictionary *guildChans = [NSMutableDictionary dictionary];
    NSMutableDictionary *guildNames = [NSMutableDictionary dictionary];
    for (id cObj in self.allChannels) {
        NSDictionary *c = PBDict(cObj);
        if (!c) continue;
        NSString *gid = PBString(c[@"guildId"], PBString(c[@"guild"], @"other"));
        if (!guildChans[gid]) {
            guildChans[gid] = [NSMutableArray array];
            guildNames[gid] = PBString(c[@"guild"], @"Server");
            [guildOrder addObject:gid];
        }
        [guildChans[gid] addObject:c];
    }

    // Put active voice call server FIRST
    if (foundGid.length > 0 && [guildOrder containsObject:foundGid]) {
        [guildOrder removeObject:foundGid];
        [guildOrder insertObject:foundGid atIndex:0];
    }

    NSMutableArray *filteredGuilds = [NSMutableArray array];
    for (NSString *gid in guildOrder) {
        NSArray *chans = guildChans[gid];
        BOOL isHere = (foundGid.length > 0 && [gid isEqualToString:foundGid]);
        if (hasFavs) {
            BOOL guildStarred = [favG containsObject:gid];
            NSMutableArray *starredChans = [NSMutableArray array];
            BOOL anyChanStarred = NO;
            for (NSDictionary *c in chans) {
                NSString *cid = PBString(c[@"id"], @"");
                if ([favC containsObject:cid]) anyChanStarred = YES;
                if ([favC containsObject:cid] || [cid isEqualToString:chId]) [starredChans addObject:c];
            }
            if (!guildStarred && !anyChanStarred && !isHere) continue;
            NSArray *useChans = anyChanStarred ? starredChans : chans;
            [filteredGuilds addObject:@{ @"id": gid, @"name": guildNames[gid], @"channels": useChans }];
        } else {
            // Without favorites: if in a call, cap list to active server + at most 4 quick-switch servers (max 5 total!)
            [filteredGuilds addObject:@{ @"id": gid, @"name": guildNames[gid], @"channels": chans }];
            if (filteredGuilds.count >= 5) break;
        }
    }
    self.visibleGuilds = filteredGuilds;

    if (activeGuildChanged || self.selectedGuildId.length == 0) {
        if (foundGid.length > 0) self.selectedGuildId = foundGid;
        else if (filteredGuilds.count > 0) self.selectedGuildId = PBString(filteredGuilds.firstObject[@"id"], @"");
    }

    // Top-left title ("valo VOICE")
    NSMutableAttributedString *ht = [[NSMutableAttributedString alloc] initWithString:(self.inCall ? chName : @"Discord") attributes:@{
        NSFontAttributeName: [PBTheme boldFontOfSize:15.0f],
        NSForegroundColorAttributeName: self.theme.textColor
    }];
    [ht appendAttributedString:[[NSAttributedString alloc] initWithString:(self.inCall ? @"  VOICE" : (connected ? @"  BEREIT" : @"  OFFLINE")) attributes:@{
        NSFontAttributeName: [PBTheme mediumFontOfSize:10.5f],
        NSForegroundColorAttributeName: connected ? self.theme.mutedColor : self.theme.warnColor
    }]];
    self.channelTitleLabel.attributedText = ht;

    // Large control button visuals (21px crisp icons!)
    BOOL effMute = muted || deafened;
    [self.muteBtn setImage:[PBTheme vectorIcon:(effMute ? @"micoff" : @"mic") size:21.0f color:(effMute ? [UIColor whiteColor] : self.theme.textColor)] forState:UIControlStateNormal];
    self.muteBtn.backgroundColor = effMute ? [self.theme.errColor colorWithAlphaComponent:0.88f] : self.theme.cardHighlightColor;
    self.muteBtn.layer.borderColor = (effMute ? self.theme.errColor : self.theme.borderColor).CGColor;

    [self.deafenBtn setImage:[PBTheme vectorIcon:@"headphones" size:21.0f color:(deafened ? [UIColor whiteColor] : self.theme.textColor)] forState:UIControlStateNormal];
    self.deafenBtn.backgroundColor = deafened ? [self.theme.errColor colorWithAlphaComponent:0.88f] : self.theme.cardHighlightColor;
    self.deafenBtn.layer.borderColor = (deafened ? self.theme.errColor : self.theme.borderColor).CGColor;

    BOOL isPTT = [inputMode isEqualToString:@"PUSH_TO_TALK"];
    [self.modeBtn setTitle:(isPTT ? @"PTT" : @"VAD") forState:UIControlStateNormal];
    self.modeBtn.backgroundColor = isPTT ? [self.blurpleColor colorWithAlphaComponent:0.55f] : self.theme.cardHighlightColor;
    self.modeBtn.hidden = (inputMode.length == 0);

    self.leaveBtn.enabled = self.inCall && connected;
    self.leaveBtn.alpha = self.leaveBtn.enabled ? 1.0f : 0.35f;
    self.leaveBtn.backgroundColor = self.leaveBtn.enabled ? [self.theme.errColor colorWithAlphaComponent:0.30f] : self.theme.cardHighlightColor;
    self.leaveBtn.layer.borderColor = (self.leaveBtn.enabled ? self.theme.errColor : self.theme.borderColor).CGColor;

    // Discord Chat: auto-switch from voice chat to the server's General (or first) text channel!
    NSDictionary *chatRoot = PBDict(snapshot.discordChat);
    self.chatMessages = PBArray(chatRoot[@"messages"]) ?: @[];
    if ([self isChatOnly]) {
        BOOL chatEnabled = PBBool(chatRoot[@"enabled"], NO);
        BOOL chatReady = PBBool(chatRoot[@"ready"], NO);
        BOOL isVoiceChat = PBBool(chatRoot[@"voice"], YES);
        NSDictionary *chatCh = PBDict(chatRoot[@"channel"]);
        NSString *chatChName = PBString(chatCh[@"name"], @"");
        NSString *chatChGuild = PBString(chatCh[@"guild"], @"");

        if (chatEnabled && chatReady && self.inCall && foundGid.length > 0) {
            BOOL wrongGuild = (foundGname.length > 0 && chatChGuild.length > 0 && ![chatChGuild isEqualToString:foundGname]);
            if (isVoiceChat || wrongGuild || ![self.autoChatGuildId isEqualToString:foundGid]) {
                [self autoSelectServerGeneralChatForGuild:foundGid];
            }
        }

        if (chatChName.length > 0) {
            NSString *prefix = isVoiceChat ? @"🔊 " : @"# ";
            self.chatHeaderLabel.text = chatChGuild.length > 0
                ? [NSString stringWithFormat:@"%@%@ · %@", prefix, chatChName, chatChGuild]
                : [NSString stringWithFormat:@"%@%@", prefix, chatChName];
        } else {
            self.chatHeaderLabel.text = foundGname.length > 0
                ? [NSString stringWithFormat:@"# Allgemein · %@", foundGname]
                : @"# Discord Chat";
        }

        self.emptyLabel.hidden = (self.chatMessages.count > 0);
        self.emptyLabel.text = !chatEnabled ? @"Discord Chat in PC-Einstellungen aktivieren"
                             : (!chatReady ? @"Warte auf Discord Chat…" : @"Noch keine Nachrichten");
        [self.tableView reloadData];
    } else if ([self isPingsOnly]) {
        self.chatHeaderLabel.text = @"● Discord Pings";
        self.emptyLabel.hidden = (self.notifications.count > 0);
        self.emptyLabel.text = @"Keine Benachrichtigungen";
        [self.tableView reloadData];
    } else if (![self isBarOnly]) {
        NSMutableString *msig = [NSMutableString string];
        for (id m in self.members) {
            NSDictionary *md = PBDict(m);
            [msig appendFormat:@"%@:%d:%d|", PBString(md[@"name"], @""), PBBool(md[@"speaking"], NO), PBBool(md[@"muted"], NO)];
        }
        if (![msig isEqualToString:self.lastMembersSig]) {
            self.lastMembersSig = msig;
            [self rebuildMemberChips];
        }

        NSMutableString *csig = [NSMutableString stringWithFormat:@"%@|%@|", chId, self.selectedGuildId ?: @""];
        for (NSDictionary *g in self.visibleGuilds) {
            [csig appendFormat:@"G%@:", PBString(g[@"id"], @"")];
            for (NSDictionary *cd in PBArray(g[@"channels"])) {
                [csig appendFormat:@"%@:%ld,", PBString(cd[@"id"], @""), (long)PBInt(cd[@"count"], 0)];
            }
        }
        if (![csig isEqualToString:self.lastChannelsSig]) {
            self.lastChannelsSig = csig;
            [self rebuildServerAndChannelUI];
            [self watchSelectedGuildIfNeeded];
        }
        self.emptyLabel.hidden = (self.visibleGuilds.count > 0 || self.members.count > 0);
        if (!self.emptyLabel.hidden) {
            self.emptyLabel.text = connected ? @"Keine Voice-Kanäle gefunden" : @"Discord auf dem PC öffnen";
        }
    }
    [self setNeedsLayout];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if ([self isChatOnly]) return (NSInteger)self.chatMessages.count;
    if ([self isPingsOnly]) return (NSInteger)self.notifications.count;
    return 0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"PBDCChatCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.font = [PBTheme boldFontOfSize:12.0f];
        cell.detailTextLabel.font = [PBTheme regularFontOfSize:12.0f];
        cell.detailTextLabel.numberOfLines = 2;
    }
    NSUInteger r = (NSUInteger)indexPath.row;
    if ([self isChatOnly]) {
        NSDictionary *m = PBDict(self.chatMessages[r]);
        cell.textLabel.text = PBString(m[@"author"], @"User");
        cell.textLabel.textColor = self.blurpleColor;
        NSString *txt = PBString(m[@"text"], @"");
        if (txt.length == 0 && PBInt(m[@"attachments"], 0) > 0) txt = @"[Anhang]";
        if (txt.length == 0 && PBString(m[@"embed"], @"").length > 0) txt = PBString(m[@"embed"], @"");
        cell.detailTextLabel.text = txt;
        cell.detailTextLabel.textColor = self.theme.textColor;
    } else {
        NSDictionary *n = PBDict(self.notifications[r]);
        cell.textLabel.text = PBString(n[@"title"], @"Discord");
        cell.textLabel.textColor = self.theme.textColor;
        cell.detailTextLabel.text = PBString(n[@"body"], @"");
        cell.detailTextLabel.textColor = self.theme.mutedColor;
    }
    return cell;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    BOOL listOnly = [self isChatOnly] || [self isPingsOnly];
    BOOL barOnly = [self isBarOnly];

    self.chatHeaderPill.hidden = !listOnly;
    self.tableView.hidden = !listOnly;
    self.channelTitleLabel.hidden = listOnly;
    self.muteBtn.hidden = listOnly;
    self.deafenBtn.hidden = listOnly;
    self.leaveBtn.hidden = listOnly;
    if (listOnly) self.modeBtn.hidden = YES;
    self.membersScroll.hidden = listOnly || barOnly || (self.members.count == 0);
    self.serversScroll.hidden = listOnly || barOnly || (self.visibleGuilds.count <= 1);
    self.channelsBox.hidden = listOnly || barOnly || (self.visibleGuilds.count == 0);

    if (listOnly) {
        self.chatHeaderPill.frame = CGRectMake(b.origin.x, b.origin.y, b.size.width, 34.0f);
        self.chatHeaderLabel.frame = CGRectInset(self.chatHeaderPill.bounds, 12.0f, 4.0f);
        CGRect lr = CGRectMake(b.origin.x, b.origin.y + 40.0f, b.size.width, MAX(20.0f, b.size.height - 40.0f));
        self.tableView.frame = lr;
        self.emptyLabel.frame = lr;
        return;
    }

    // Large, easy-to-tap control buttons (46x44 on wide cards, or full-width 46px tall row on narrow cards!)
    NSArray *btns = self.modeBtn.hidden
        ? @[ self.muteBtn, self.deafenBtn, self.leaveBtn ]
        : @[ self.muteBtn, self.deafenBtn, self.modeBtn, self.leaveBtn ];
    CGFloat gap = 8.0f;
    CGFloat y = b.origin.y;

    if (b.size.width >= 380.0f && !barOnly) {
        CGFloat btnW = 48.0f;
        CGFloat btnH = 44.0f;
        CGFloat totalBtnsW = (CGFloat)btns.count * btnW + (CGFloat)(btns.count - 1) * gap;
        CGFloat bx = CGRectGetMaxX(b) - totalBtnsW;
        for (NSUInteger i = 0; i < btns.count; i++) {
            ((UIButton *)btns[i]).frame = CGRectMake(bx + (CGFloat)i * (btnW + gap), y, btnW, btnH);
        }
        self.channelTitleLabel.frame = CGRectMake(b.origin.x, y + 10.0f, MAX(40.0f, bx - b.origin.x - 10.0f), 24.0f);
        y += btnH + 10.0f;
    } else {
        self.channelTitleLabel.frame = CGRectMake(b.origin.x, y, b.size.width, 22.0f);
        y += 26.0f;
        CGFloat btnH = barOnly ? MAX(40.0f, MIN(56.0f, CGRectGetMaxY(b) - y)) : 44.0f;
        CGFloat btnW = (b.size.width - gap * (CGFloat)(btns.count - 1)) / (CGFloat)btns.count;
        for (NSUInteger i = 0; i < btns.count; i++) {
            ((UIButton *)btns[i]).frame = CGRectMake(b.origin.x + (CGFloat)i * (btnW + gap), y, btnW, btnH);
        }
        y += btnH + 10.0f;
    }

    if (barOnly) return;

    if (!self.membersScroll.hidden) {
        self.membersScroll.frame = CGRectMake(b.origin.x, y, b.size.width, 34.0f);
        y += 40.0f;
    }

    if (!self.serversScroll.hidden) {
        self.serversScroll.frame = CGRectMake(b.origin.x, y, b.size.width, 32.0f);
        y += 38.0f;
    }

    CGRect boxRect = CGRectMake(b.origin.x, y, b.size.width, MAX(30.0f, CGRectGetMaxY(b) - y));
    self.channelsBox.frame = boxRect;
    self.emptyLabel.frame = boxRect;

    if (!self.channelsBox.hidden) {
        CGFloat pad = 10.0f;
        self.guildHeaderLabel.frame = CGRectMake(pad, 8.0f, boxRect.size.width - pad * 2.0f, 18.0f);
        self.channelsScroll.frame = CGRectMake(pad, 30.0f, boxRect.size.width - pad * 2.0f, MAX(20.0f, boxRect.size.height - 38.0f));

        CGFloat sw = self.channelsScroll.bounds.size.width;
        NSInteger cols = (sw >= 340.0f) ? 3 : 2;
        CGFloat cgap = 8.0f;
        CGFloat tw = (sw - cgap * (cols - 1)) / (CGFloat)cols;
        CGFloat th = 46.0f;
        for (NSUInteger i = 0; i < self.channelButtons.count; i++) {
            NSInteger c = (NSInteger)(i % (NSUInteger)cols);
            NSInteger r = (NSInteger)(i / (NSUInteger)cols);
            UIButton *tile = self.channelButtons[i];
            tile.frame = CGRectMake(c * (tw + cgap), r * (th + cgap), tw, th);
        }
        NSInteger rows = (NSInteger)((self.channelButtons.count + (NSUInteger)cols - 1) / (NSUInteger)cols);
        self.channelsScroll.contentSize = CGSizeMake(sw, MAX(20.0f, rows * (th + cgap)));
    }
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
        [self setHeaderTitle:self.widgetType color:theme.mutedColor];
        _infoLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _infoLabel.textAlignment = NSTextAlignmentCenter;
        _infoLabel.numberOfLines = 2;
        _infoLabel.font = [PBTheme regularFontOfSize:12.0f];
        _infoLabel.textColor = theme.dimColor;
        _infoLabel.text = [NSString stringWithFormat:@"Widget '%@'\n(nicht verfügbar)", self.widgetType];
        [self addSubview:_infoLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.infoLabel.frame = [self contentBounds];
}

@end
