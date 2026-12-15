#import "PBLifeWidgets.h"
#import "PBAgentClient.h"
#import "PBPairingStore.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

#pragma mark - 1. PBAnalogClockWidgetView (CoreGraphics clock face)

@interface PBAnalogClockCanvas : UIView
@property (nonatomic, strong) UIColor *dialColor;
@property (nonatomic, strong) UIColor *handColor;
@property (nonatomic, strong) UIColor *accentColor;
@end

@implementation PBAnalogClockCanvas
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) { self.backgroundColor = [UIColor clearColor]; self.opaque = NO; }
    return self;
}
- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;
    CGFloat side = MIN(rect.size.width, rect.size.height);
    if (side < 28.0f) return;
    CGFloat r = side * 0.46f;
    CGPoint c = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));

    CGContextSetStrokeColorWithColor(ctx, (self.dialColor ?: [UIColor colorWithWhite:1.0f alpha:0.2f]).CGColor);
    CGContextSetLineWidth(ctx, 1.5f);
    CGContextAddArc(ctx, c.x, c.y, r, 0, (CGFloat)(2.0 * M_PI), 0);
    CGContextStrokePath(ctx);

    // 12 hour ticks
    for (int i = 0; i < 12; i++) {
        double a = (i / 12.0) * 2.0 * M_PI - M_PI_2;
        BOOL major = (i % 3 == 0);
        CGFloat r0 = r * (major ? 0.80f : 0.88f);
        CGFloat r1 = r * 0.96f;
        CGContextSetLineWidth(ctx, major ? 2.5f : 1.2f);
        CGContextMoveToPoint(ctx, c.x + (CGFloat)cos(a) * r0, c.y + (CGFloat)sin(a) * r0);
        CGContextAddLineToPoint(ctx, c.x + (CGFloat)cos(a) * r1, c.y + (CGFloat)sin(a) * r1);
        CGContextStrokePath(ctx);
    }

    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDateComponents *dc = [cal components:(NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond) fromDate:[NSDate date]];
    double secA = (dc.second / 60.0) * 2.0 * M_PI - M_PI_2;
    double minA = ((dc.minute + dc.second / 60.0) / 60.0) * 2.0 * M_PI - M_PI_2;
    double hrA = (((dc.hour % 12) + dc.minute / 60.0) / 12.0) * 2.0 * M_PI - M_PI_2;

    CGContextSetLineCap(ctx, kCGLineCapRound);
    // Hour hand
    CGContextSetStrokeColorWithColor(ctx, (self.handColor ?: [UIColor whiteColor]).CGColor);
    CGContextSetLineWidth(ctx, MAX(3.0f, side * 0.032f));
    CGContextMoveToPoint(ctx, c.x, c.y);
    CGContextAddLineToPoint(ctx, c.x + (CGFloat)cos(hrA) * r * 0.52f, c.y + (CGFloat)sin(hrA) * r * 0.52f);
    CGContextStrokePath(ctx);
    // Minute hand
    CGContextSetLineWidth(ctx, MAX(2.0f, side * 0.022f));
    CGContextMoveToPoint(ctx, c.x, c.y);
    CGContextAddLineToPoint(ctx, c.x + (CGFloat)cos(minA) * r * 0.76f, c.y + (CGFloat)sin(minA) * r * 0.76f);
    CGContextStrokePath(ctx);
    // Second hand
    CGContextSetStrokeColorWithColor(ctx, (self.accentColor ?: [UIColor cyanColor]).CGColor);
    CGContextSetLineWidth(ctx, 1.5f);
    CGContextMoveToPoint(ctx, c.x, c.y);
    CGContextAddLineToPoint(ctx, c.x + (CGFloat)cos(secA) * r * 0.84f, c.y + (CGFloat)sin(secA) * r * 0.84f);
    CGContextStrokePath(ctx);
    // Center cap
    CGContextSetFillColorWithColor(ctx, (self.accentColor ?: [UIColor cyanColor]).CGColor);
    CGContextFillEllipseInRect(ctx, CGRectMake(c.x - 3.5f, c.y - 3.5f, 7.0f, 7.0f));
}
@end

@interface PBAnalogClockWidgetView : PBWidgetCardView
@property (nonatomic, strong) PBAnalogClockCanvas *canvas;
@end

@implementation PBAnalogClockWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.hidesHeader = YES;
        _canvas = [[PBAnalogClockCanvas alloc] initWithFrame:CGRectZero];
        _canvas.dialColor = theme.borderColor;
        _canvas.handColor = theme.textColor;
        _canvas.accentColor = theme.accentColor;
        [self addSubview:_canvas];
    }
    return self;
}
- (void)tickSecond { [self.canvas setNeedsDisplay]; }
- (void)layoutSubviews { [super layoutSubviews]; self.canvas.frame = [self contentBounds]; }
@end

#pragma mark - 2. PBWordClockWidgetView & PBWorldClockWidgetView

@interface PBWordClockWidgetView : PBWidgetCardView
@property (nonatomic, strong) UILabel *wordsLabel;
@end

@implementation PBWordClockWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.hidesHeader = YES;
        _wordsLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _wordsLabel.numberOfLines = 0;
        _wordsLabel.textAlignment = NSTextAlignmentCenter;
        _wordsLabel.font = [PBTheme boldFontOfSize:26.0f];
        _wordsLabel.textColor = theme.textColor;
        _wordsLabel.adjustsFontSizeToFitWidth = YES;
        _wordsLabel.minimumScaleFactor = 0.5f;
        [self addSubview:_wordsLabel];
        [self tickSecond];
    }
    return self;
}
- (void)tickSecond {
    static NSArray *hours = nil;
    if (!hours) hours = @[ @"TWELVE", @"ONE", @"TWO", @"THREE", @"FOUR", @"FIVE", @"SIX", @"SEVEN", @"EIGHT", @"NINE", @"TEN", @"ELEVEN" ];
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDateComponents *dc = [cal components:(NSCalendarUnitHour | NSCalendarUnitMinute) fromDate:[NSDate date]];
    NSInteger m = (dc.minute / 5) * 5;
    NSInteger h = dc.hour % 12;
    if (m >= 35) h = (h + 1) % 12;
    NSString *hWord = hours[(NSUInteger)h];
    NSString *phrase = nil;
    switch (m) {
        case 0:  phrase = [NSString stringWithFormat:@"IT IS\n%@ O'CLOCK", hWord]; break;
        case 5:  phrase = [NSString stringWithFormat:@"IT IS FIVE\nPAST %@", hWord]; break;
        case 10: phrase = [NSString stringWithFormat:@"IT IS TEN\nPAST %@", hWord]; break;
        case 15: phrase = [NSString stringWithFormat:@"IT IS QUARTER\nPAST %@", hWord]; break;
        case 20: phrase = [NSString stringWithFormat:@"IT IS TWENTY\nPAST %@", hWord]; break;
        case 25: phrase = [NSString stringWithFormat:@"IT IS TWENTY-FIVE\nPAST %@", hWord]; break;
        case 30: phrase = [NSString stringWithFormat:@"IT IS HALF\nPAST %@", hWord]; break;
        case 35: phrase = [NSString stringWithFormat:@"IT IS TWENTY-FIVE\nTO %@", hWord]; break;
        case 40: phrase = [NSString stringWithFormat:@"IT IS TWENTY\nTO %@", hWord]; break;
        case 45: phrase = [NSString stringWithFormat:@"IT IS QUARTER\nTO %@", hWord]; break;
        case 50: phrase = [NSString stringWithFormat:@"IT IS TEN\nTO %@", hWord]; break;
        default: phrase = [NSString stringWithFormat:@"IT IS FIVE\nTO %@", hWord]; break;
    }
    self.wordsLabel.text = phrase;
}
- (void)layoutSubviews { [super layoutSubviews]; self.wordsLabel.frame = [self contentBounds]; }
@end

@interface PBWorldClockWidgetView : PBWidgetCardView
@property (nonatomic, strong) NSMutableArray *slotViews;
@property (nonatomic, copy) NSArray *zones; // @{ @"label": ..., @"tz": ... }
@end

@implementation PBWorldClockWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"WORLD CLOCKS";
        _slotViews = [NSMutableArray array];
        NSMutableArray *z = [NSMutableArray array];
        for (id item in PBArray(self.options[@"zones"])) {
            NSDictionary *d = PBDict(item);
            if (d) {
                NSString *tz = PBString(d[@"tz"], PBString(d[@"zone"], @"UTC"));
                NSString *lbl = PBString(d[@"label"], PBString(d[@"name"], tz));
                [z addObject:@{ @"label": lbl, @"tz": tz }];
            } else if ([item isKindOfClass:[NSString class]]) {
                NSString *tz = (NSString *)item;
                NSString *lbl = [[tz componentsSeparatedByString:@"/"].lastObject stringByReplacingOccurrencesOfString:@"_" withString:@" "];
                [z addObject:@{ @"label": lbl ?: tz, @"tz": tz }];
            }
        }
        if (z.count == 0) {
            [z addObjectsFromArray:@[
                @{ @"label": @"New York", @"tz": @"America/New_York" },
                @{ @"label": @"London",   @"tz": @"Europe/London" },
                @{ @"label": @"Berlin",   @"tz": @"Europe/Berlin" },
                @{ @"label": @"Tokyo",    @"tz": @"Asia/Tokyo" }
            ]];
        }
        _zones = z;
        for (NSUInteger i = 0; i < z.count; i++) {
            UIView *v = [[UIView alloc] initWithFrame:CGRectZero];
            UILabel *city = [[UILabel alloc] initWithFrame:CGRectZero]; city.tag = 1; city.font = [PBTheme mediumFontOfSize:11.5f]; city.textColor = theme.mutedColor; city.textAlignment = NSTextAlignmentCenter;
            UILabel *tm = [[UILabel alloc] initWithFrame:CGRectZero]; tm.tag = 2; tm.font = [PBTheme monoBoldFontOfSize:20.0f]; tm.textColor = theme.textColor; tm.textAlignment = NSTextAlignmentCenter;
            [v addSubview:city]; [v addSubview:tm];
            [self addSubview:v];
            [_slotViews addObject:v];
        }
        [self tickSecond];
    }
    return self;
}
- (void)tickSecond {
    NSDate *now = [NSDate date];
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"HH:mm";
    for (NSUInteger i = 0; i < self.zones.count && i < self.slotViews.count; i++) {
        NSDictionary *z = self.zones[i];
        UIView *v = self.slotViews[i];
        NSTimeZone *tz = [NSTimeZone timeZoneWithName:z[@"tz"]] ?: [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
        fmt.timeZone = tz;
        ((UILabel *)[v viewWithTag:1]).text = z[@"label"];
        ((UILabel *)[v viewWithTag:2]).text = [fmt stringFromDate:now];
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    if (self.slotViews.count == 0) return;
    CGFloat w = b.size.width / (CGFloat)self.slotViews.count;
    for (NSUInteger i = 0; i < self.slotViews.count; i++) {
        UIView *v = self.slotViews[i];
        v.frame = CGRectMake(b.origin.x + (CGFloat)i * w, b.origin.y, w, b.size.height);
        [v viewWithTag:1].frame = CGRectMake(2, 2, w - 4, 16.0f);
        [v viewWithTag:2].frame = CGRectMake(2, 20.0f, w - 4, MAX(22.0f, b.size.height - 22.0f));
    }
}
@end

#pragma mark - 3. PBCalendarGridWidgetView & PBAgendaWidgetView

@interface PBCalendarGridWidgetView : PBWidgetCardView
@property (nonatomic, strong) NSMutableArray *dayLabels;
@property (nonatomic, assign) NSInteger renderedDay;
@end

@implementation PBCalendarGridWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        _dayLabels = [NSMutableArray array];
        _renderedDay = -1;
        for (int i = 0; i < 49; i++) { // 7 headers + 42 cells
            UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
            l.textAlignment = NSTextAlignmentCenter;
            l.font = (i < 7) ? [PBTheme boldFontOfSize:10.5f] : [PBTheme monoFontOfSize:12.0f];
            l.layer.cornerRadius = 6.0f;
            l.clipsToBounds = YES;
            [self addSubview:l];
            [_dayLabels addObject:l];
        }
        [self rebuildCalendarIfNeeded];
    }
    return self;
}
- (void)tickSecond { [self rebuildCalendarIfNeeded]; }
- (void)rebuildCalendarIfNeeded {
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDate *now = [NSDate date];
    NSDateComponents *cur = [cal components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay) fromDate:now];
    if (cur.day == self.renderedDay) return;
    self.renderedDay = cur.day;

    NSDateFormatter *mf = [[NSDateFormatter alloc] init];
    mf.dateFormat = @"MMMM yyyy";
    self.headerLabel.text = [[mf stringFromDate:now] uppercaseString];

    NSArray *wk = @[ @"Mo", @"Tu", @"We", @"Th", @"Fr", @"Sa", @"Su" ];
    for (int i = 0; i < 7; i++) {
        UILabel *l = self.dayLabels[(NSUInteger)i];
        l.text = wk[(NSUInteger)i];
        l.textColor = self.theme.dimColor;
        l.backgroundColor = [UIColor clearColor];
    }

    NSDateComponents *first = [[NSDateComponents alloc] init];
    first.year = cur.year; first.month = cur.month; first.day = 1;
    NSDate *firstDate = [cal dateFromComponents:first];
    NSInteger wd = [cal component:NSCalendarUnitWeekday fromDate:firstDate]; // Sun=1..Sat=7
    NSInteger offset = (wd + 5) % 7; // Mon=0..Sun=6
    NSRange range = [cal rangeOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitMonth forDate:firstDate];

    for (int i = 0; i < 42; i++) {
        UILabel *l = self.dayLabels[(NSUInteger)(i + 7)];
        NSInteger d = i - offset + 1;
        if (d < 1 || d > (NSInteger)range.length) {
            l.text = @"";
            l.backgroundColor = [UIColor clearColor];
        } else {
            l.text = [NSString stringWithFormat:@"%ld", (long)d];
            BOOL today = (d == cur.day);
            l.backgroundColor = today ? self.theme.accentColor : [UIColor clearColor];
            l.textColor = today ? [UIColor blackColor] : self.theme.textColor;
        }
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    CGFloat cw = b.size.width / 7.0f;
    CGFloat ch = b.size.height / 7.0f;
    for (int i = 0; i < 49; i++) {
        int col = i % 7;
        int row = i / 7;
        ((UILabel *)self.dayLabels[(NSUInteger)i]).frame = CGRectMake(b.origin.x + col * cw + 1.0f, b.origin.y + row * ch + 1.0f, cw - 2.0f, ch - 2.0f);
    }
}
@end

@interface PBAgendaWidgetView : PBWidgetCardView <UITableViewDataSource>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, copy) NSArray *events;
@end

@implementation PBAgendaWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = [self.widgetType isEqualToString:@"nextup"] ? @"NEXT UP" : @"AGENDA";
        _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _tableView.backgroundColor = [UIColor clearColor];
        _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
        _tableView.dataSource = self;
        _tableView.rowHeight = 40.0f;
        _tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
        [self addSubview:_tableView];
        _emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _emptyLabel.textAlignment = NSTextAlignmentCenter;
        _emptyLabel.font = [PBTheme regularFontOfSize:12.5f];
        _emptyLabel.textColor = theme.dimColor;
        _emptyLabel.text = @"No upcoming events";
        [self addSubview:_emptyLabel];
    }
    return self;
}
- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *cal = PBDict([snapshot feedForKey:@"calendar"]);
    NSArray *ev = PBArray(cal[@"events"]) ?: @[];
    if ([self.widgetType isEqualToString:@"nextup"] && ev.count > 2) {
        ev = [ev subarrayWithRange:NSMakeRange(0, 2)];
    }
    self.events = ev;
    self.emptyLabel.hidden = (ev.count > 0);
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return (NSInteger)self.events.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"PBAgendaCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.font = [PBTheme mediumFontOfSize:13.0f];
        cell.detailTextLabel.font = [PBTheme monoFontOfSize:11.0f];
    }
    NSDictionary *e = PBDict(self.events[(NSUInteger)indexPath.row]);
    long long startMs = PBLongLong(e[@"start"], 0);
    NSDate *dt = [NSDate dateWithTimeIntervalSince1970:(startMs > 100000000000LL ? startMs / 1000.0 : (double)startMs)];
    static NSDateFormatter *df = nil;
    if (!df) { df = [[NSDateFormatter alloc] init]; df.dateFormat = @"EEE HH:mm"; }
    cell.textLabel.text = PBString(e[@"title"], @"Event");
    cell.textLabel.textColor = [PBTheme colorFromHex:PBString(e[@"color"], @"") fallback:self.theme.textColor];
    cell.detailTextLabel.text = PBBool(e[@"allDay"], NO) ? @"All day" : [NSString stringWithFormat:@"%@ · %@", [df stringFromDate:dt], PBString(e[@"calendar"], @"")];
    cell.detailTextLabel.textColor = self.theme.mutedColor;
    return cell;
}
- (void)layoutSubviews { [super layoutSubviews]; CGRect b = [self contentBounds]; self.tableView.frame = b; self.emptyLabel.frame = b; }
@end

#pragma mark - 4. PBProgressCountdownWidgetView, PBCounterWaterWidgetView, PBBreatheWidgetView, PBChecklistWidgetView

@interface PBProgressCountdownWidgetView : PBWidgetCardView
@property (nonatomic, strong) UILabel *bodyLabel;
@end

@implementation PBProgressCountdownWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = [PBString(self.options[@"title"], [self.widgetType uppercaseString]) uppercaseString];
        _bodyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _bodyLabel.numberOfLines = 0;
        _bodyLabel.font = [PBTheme monoBoldFontOfSize:14.0f];
        _bodyLabel.textColor = theme.textColor;
        [self addSubview:_bodyLabel];
        [self tickSecond];
    }
    return self;
}
- (void)tickSecond {
    NSDate *now = [NSDate date];
    if ([self.widgetType isEqualToString:@"countdown"]) {
        NSString *targetStr = PBString(self.options[@"date"], PBString(self.options[@"target"], @""));
        NSDateFormatter *f = [[NSDateFormatter alloc] init];
        f.dateFormat = (targetStr.length > 10) ? @"yyyy-MM-dd'T'HH:mm" : @"yyyy-MM-dd";
        NSDate *t = [f dateFromString:targetStr];
        if (!t) { self.bodyLabel.text = @"Set target date in PC Editor"; return; }
        long long rem = (long long)[t timeIntervalSinceDate:now];
        if (rem <= 0) { self.bodyLabel.text = @"0d 0h 0m"; return; }
        long long d = rem / 86400, h = (rem % 86400) / 3600, m = (rem % 3600) / 60;
        self.bodyLabel.font = [PBTheme monoBoldFontOfSize:24.0f];
        self.bodyLabel.textAlignment = NSTextAlignmentCenter;
        self.bodyLabel.text = [NSString stringWithFormat:@"%lldd %lldh %lldm", d, h, m];
        return;
    }
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDateComponents *dc = [cal components:(NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitDay | NSCalendarUnitMonth | NSCalendarUnitWeekday) fromDate:now];
    double dayPct = ((dc.hour * 60 + dc.minute) / 1440.0) * 100.0;
    NSRange mr = [cal rangeOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitMonth forDate:now];
    double monPct = ((double)dc.day / MAX(1.0, (double)mr.length)) * 100.0;
    NSUInteger doy = [cal ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitYear forDate:now];
    double yrPct = ((double)doy / 365.0) * 100.0;
    self.bodyLabel.text = [NSString stringWithFormat:@"Day     %.0f%%\nMonth   %.0f%%\nYear    %.0f%%", dayPct, monPct, yrPct];
}
- (void)layoutSubviews { [super layoutSubviews]; self.bodyLabel.frame = [self contentBounds]; }
@end

@interface PBCounterWaterWidgetView : PBWidgetCardView
@property (nonatomic, strong) UILabel *valLabel;
@property (nonatomic, strong) UIButton *minusBtn;
@property (nonatomic, strong) UIButton *plusBtn;
@property (nonatomic, copy) NSString *storeKey;
@property (nonatomic, assign) NSInteger count;
@property (nonatomic, assign) NSInteger step;
@property (nonatomic, assign) NSInteger goal;
@end

@implementation PBCounterWaterWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        BOOL water = [self.widgetType isEqualToString:@"water-intake"];
        self.headerLabel.text = [PBString(self.options[@"title"], water ? @"WATER" : @"COUNTER") uppercaseString];
        _step = water ? MAX(50, PBInt(self.options[@"step"], 250)) : MAX(1, PBInt(self.options[@"step"], 1));
        _goal = water ? MAX(500, PBInt(self.options[@"goal"], 2000)) : 0;
        _storeKey = [NSString stringWithFormat:@"pb_cnt_%@_%@", pageId, self.widgetId];
        _count = [[NSUserDefaults standardUserDefaults] integerForKey:_storeKey];

        _valLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _valLabel.font = [PBTheme monoBoldFontOfSize:30.0f];
        _valLabel.textColor = water ? theme.infoColor : theme.textColor;
        _valLabel.textAlignment = NSTextAlignmentCenter;
        _valLabel.adjustsFontSizeToFitWidth = YES;
        _valLabel.minimumScaleFactor = 0.5f;
        [self addSubview:_valLabel];

        _minusBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [_minusBtn setTitle:@"−" forState:UIControlStateNormal];
        [_minusBtn setTitleColor:theme.textColor forState:UIControlStateNormal];
        _minusBtn.titleLabel.font = [PBTheme boldFontOfSize:22.0f];
        _minusBtn.backgroundColor = theme.cardHighlightColor;
        _minusBtn.layer.cornerRadius = 8.0f;
        [_minusBtn addTarget:self action:@selector(onMinus) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_minusBtn];

        _plusBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [_plusBtn setTitle:@"+" forState:UIControlStateNormal];
        [_plusBtn setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
        _plusBtn.titleLabel.font = [PBTheme boldFontOfSize:22.0f];
        _plusBtn.backgroundColor = water ? theme.infoColor : theme.accentColor;
        _plusBtn.layer.cornerRadius = 8.0f;
        [_plusBtn addTarget:self action:@selector(onPlus) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_plusBtn];

        [self refresh];
    }
    return self;
}
- (void)onMinus { self.count = MAX(0, self.count - self.step); [self saveAndRefresh]; }
- (void)onPlus { self.count += self.step; [self saveAndRefresh]; }
- (void)saveAndRefresh {
    [[NSUserDefaults standardUserDefaults] setInteger:self.count forKey:self.storeKey];
    [self refresh];
}
- (void)refresh {
    if (self.goal > 0) {
        self.valLabel.text = [NSString stringWithFormat:@"%ld ml", (long)self.count];
        self.subHeaderLabel.text = [NSString stringWithFormat:@"/ %ld ml", (long)self.goal];
    } else {
        self.valLabel.text = [NSString stringWithFormat:@"%ld", (long)self.count];
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    CGFloat btnH = 34.0f;
    self.valLabel.frame = CGRectMake(b.origin.x, b.origin.y, b.size.width, MAX(28.0f, b.size.height - btnH - 8.0f));
    CGFloat bw = (b.size.width - 8.0f) * 0.5f;
    CGFloat y = CGRectGetMaxY(b) - btnH;
    self.minusBtn.frame = CGRectMake(b.origin.x, y, bw, btnH);
    self.plusBtn.frame = CGRectMake(b.origin.x + bw + 8.0f, y, bw, btnH);
}
@end

@interface PBBreatheWidgetView : PBWidgetCardView
@property (nonatomic, strong) UIView *orb;
@property (nonatomic, strong) UILabel *phaseLabel;
@property (nonatomic, assign) NSInteger phaseSec;
@end

@implementation PBBreatheWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"BREATHE";
        _orb = [[UIView alloc] initWithFrame:CGRectZero];
        _orb.backgroundColor = [theme.cpuColor colorWithAlphaComponent:0.25f];
        _orb.layer.borderColor = theme.cpuColor.CGColor;
        _orb.layer.borderWidth = 2.0f;
        [self addSubview:_orb];
        _phaseLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _phaseLabel.font = [PBTheme boldFontOfSize:18.0f];
        _phaseLabel.textColor = theme.textColor;
        _phaseLabel.textAlignment = NSTextAlignmentCenter;
        _phaseLabel.text = @"Inhale";
        [self addSubview:_phaseLabel];
    }
    return self;
}
- (void)tickSecond {
    self.phaseSec = (self.phaseSec + 1) % 14; // 4s inhale, 4s hold, 6s exhale
    CGFloat scale = 1.0f;
    if (self.phaseSec < 4) { self.phaseLabel.text = @"Inhale"; scale = 0.60f + (self.phaseSec + 1) * 0.10f; }
    else if (self.phaseSec < 8) { self.phaseLabel.text = @"Hold"; scale = 1.0f; }
    else { self.phaseLabel.text = @"Exhale"; scale = 1.0f - (self.phaseSec - 7) * 0.065f; }
    [UIView animateWithDuration:0.9 animations:^{
        self.orb.transform = CGAffineTransformMakeScale(scale, scale);
    }];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    CGFloat side = MIN(b.size.width, b.size.height) * 0.78f;
    self.orb.transform = CGAffineTransformIdentity;
    self.orb.frame = CGRectMake(CGRectGetMidX(b) - side * 0.5f, CGRectGetMidY(b) - side * 0.5f, side, side);
    self.orb.layer.cornerRadius = side * 0.5f;
    self.phaseLabel.frame = b;
}
@end

@interface PBChecklistWidgetView : PBWidgetCardView <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSMutableArray *items;
@end

@implementation PBChecklistWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = [PBString(self.options[@"title"], @"CHECKLIST") uppercaseString];
        _items = [NSMutableArray array];
        for (id it in PBArray(self.options[@"items"])) {
            if ([it isKindOfClass:[NSDictionary class]]) [_items addObject:[it mutableCopy]];
            else if ([it isKindOfClass:[NSString class]]) [_items addObject:[@{ @"text": it, @"done": @NO } mutableCopy]];
        }
        _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _tableView.backgroundColor = [UIColor clearColor];
        _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
        _tableView.dataSource = self;
        _tableView.delegate = self;
        _tableView.rowHeight = 36.0f;
        _tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
        [self addSubview:_tableView];
    }
    return self;
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return (NSInteger)self.items.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"PBCheckCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.font = [PBTheme regularFontOfSize:13.5f];
    }
    NSDictionary *it = self.items[(NSUInteger)indexPath.row];
    BOOL done = PBBool(it[@"done"], NO);
    cell.textLabel.text = [NSString stringWithFormat:@"%@ %@", done ? @"☑" : @"☐", PBString(it[@"text"], @"")];
    cell.textLabel.textColor = done ? self.theme.dimColor : self.theme.textColor;
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSUInteger idx = (NSUInteger)indexPath.row;
    if (idx >= self.items.count) return;
    NSMutableDictionary *it = self.items[idx];
    BOOL next = !PBBool(it[@"done"], NO);
    it[@"done"] = @(next);
    [self.tableView reloadData];
    NSString *path = [NSString stringWithFormat:@"/api/widget/%@/%@/checklist?op=toggle&index=%lu",
                      PBPercentEncodeQueryValue(self.pageId),
                      PBPercentEncodeQueryValue(self.widgetId),
                      (unsigned long)idx];
    [self.client postJSON:path body:nil completion:nil];
}
- (void)layoutSubviews { [super layoutSubviews]; self.tableView.frame = [self contentBounds]; }
@end

#pragma mark - 5. PBPrayerTimesWidgetView (OLED GEBETSZEITEN matching Screenshot 1)

static double PBDegToRad(double d) { return d * M_PI / 180.0; }
static double PBRadToDeg(double r) { return r * 180.0 / M_PI; }
static double PBFixAngle(double a) { double r = fmod(a, 360.0); return r < 0 ? r + 360.0 : r; }
static double PBFixHour(double h) { double r = fmod(h, 24.0); return r < 0 ? r + 24.0 : r; }

static void PBComputePrayerHours(NSDate *date, double lat, double lon, double tzHours, double outHours[6]) {
    // Standard astronomical solar position + MWL (18° Fajr / 17° Isha, Shafi Asr)
    NSCalendar *greg = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    NSDateComponents *c = [greg components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay) fromDate:date];
    NSInteger y = c.year, m = c.month, d = c.day;
    if (m <= 2) { y -= 1; m += 12; }
    double A = floor(y / 100.0);
    double B = 2.0 - A + floor(A / 4.0);
    double jd = floor(365.25 * (y + 4716)) + floor(30.6001 * (m + 1)) + d + B - 1524.5;
    double D = jd - 2451545.0;

    double g = PBFixAngle(357.529 + 0.98560028 * D);
    double q = PBFixAngle(280.459 + 0.98564736 * D);
    double L = PBFixAngle(q + 1.915 * sin(PBDegToRad(g)) + 0.020 * sin(PBDegToRad(2.0 * g)));
    double e = 23.439 - 0.00000036 * D;
    double RA = PBRadToDeg(atan2(cos(PBDegToRad(e)) * sin(PBDegToRad(L)), cos(PBDegToRad(L)))) / 15.0;
    double decl = PBRadToDeg(asin(sin(PBDegToRad(e)) * sin(PBDegToRad(L))));
    double eqT = q / 15.0 - PBFixHour(RA);
    if (eqT > 12.0) eqT -= 24.0;
    if (eqT < -12.0) eqT += 24.0;

    double dhuhr = PBFixHour(12.0 + tzHours - lon / 15.0 - eqT);

    // Helper for sun angle hour-offset
    double latR = PBDegToRad(lat);
    double decR = PBDegToRad(decl);
    double (^angleDiff)(double) = ^double(double angleDeg) {
        double num = -sin(PBDegToRad(angleDeg)) - sin(latR) * sin(decR);
        double den = cos(latR) * cos(decR);
        double val = MAX(-1.0, MIN(1.0, num / MAX(1e-6, den)));
        return PBRadToDeg(acos(val)) / 15.0;
    };

    double sunAngle = 0.833;
    double fajr = PBFixHour(dhuhr - angleDiff(18.0));
    double sunrise = PBFixHour(dhuhr - angleDiff(sunAngle));
    double maghrib = PBFixHour(dhuhr + angleDiff(sunAngle));
    double isha = PBFixHour(dhuhr + angleDiff(17.0));

    // Asr (Shafi: shadow factor = 1)
    double asrAlt = -PBRadToDeg(atan(1.0 / (1.0 + tan(fabs(latR - decR)))));
    double asr = PBFixHour(dhuhr + angleDiff(asrAlt));

    outHours[0] = fajr;
    outHours[1] = sunrise;
    outHours[2] = dhuhr;
    outHours[3] = asr;
    outHours[4] = maghrib;
    outHours[5] = isha;
}

static NSString *PBFormatHourMin(double h) {
    NSInteger totalMin = (NSInteger)llround(PBFixHour(h) * 60.0) % (24 * 60);
    return [NSString stringWithFormat:@"%02ld:%02ld", (long)(totalMin / 60), (long)(totalMin % 60)];
}

@interface PBPrayerTimesWidgetView : PBWidgetCardView
@property (nonatomic, strong) UILabel *nextNameLabel;
@property (nonatomic, strong) UILabel *countdownLabel;
@property (nonatomic, strong) UIView *divider;
@property (nonatomic, strong) NSMutableArray *rowLeftLabels;
@property (nonatomic, strong) NSMutableArray *rowRightLabels;
@property (nonatomic, assign) double lat;
@property (nonatomic, assign) double lon;
@property (nonatomic, copy) NSString *cityName;
@end

@implementation PBPrayerTimesWidgetView

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        [self setHeaderTitle:@"GEBETSZEITEN" color:theme.mutedColor];
        _lat = PBDouble(self.options[@"lat"], 50.7753);
        _lon = PBDouble(self.options[@"lon"], 6.0839);
        _cityName = PBString(self.options[@"city"], @"");
        self.subHeaderLabel.text = _cityName;

        _nextNameLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _nextNameLabel.font = [PBTheme boldFontOfSize:18.0f];
        _nextNameLabel.textColor = theme.cpuColor;
        [self addSubview:_nextNameLabel];

        _countdownLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _countdownLabel.font = [PBTheme tabularBoldFontOfSize:18.0f];
        _countdownLabel.textColor = theme.textColor;
        _countdownLabel.textAlignment = NSTextAlignmentRight;
        [self addSubview:_countdownLabel];

        _divider = [[UIView alloc] initWithFrame:CGRectZero];
        _divider.backgroundColor = theme.borderColor;
        [self addSubview:_divider];

        NSArray *names = @[ @"Fadschr", @"Sonnenaufgang", @"Dhuhr", @"Asr", @"Maghrib", @"Ischa" ];
        _rowLeftLabels = [NSMutableArray array];
        _rowRightLabels = [NSMutableArray array];
        for (NSUInteger i = 0; i < names.count; i++) {
            UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
            l.text = names[i];
            l.font = [PBTheme regularFontOfSize:(i == 1 ? 11.5f : 12.5f)];
            l.textColor = (i == 1) ? theme.dimColor : theme.mutedColor;
            [self addSubview:l];
            [_rowLeftLabels addObject:l];

            UILabel *r = [[UILabel alloc] initWithFrame:CGRectZero];
            r.font = [PBTheme tabularRegularFontOfSize:(i == 1 ? 11.5f : 12.5f)];
            r.textColor = (i == 1) ? theme.dimColor : theme.mutedColor;
            r.textAlignment = NSTextAlignmentRight;
            [self addSubview:r];
            [_rowRightLabels addObject:r];
        }
        [self tickSecond];
    }
    return self;
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *wCfg = PBDict(snapshot.config[@"weather"]);
    double lat = PBDouble(self.options[@"lat"], PBDouble(wCfg[@"lat"], self.lat));
    double lon = PBDouble(self.options[@"lon"], PBDouble(wCfg[@"lon"], self.lon));
    NSString *city = PBString(self.options[@"city"], PBString(wCfg[@"city"], @""));
    self.lat = lat;
    self.lon = lon;
    if (city.length > 0) self.subHeaderLabel.text = city;
    [self tickSecond];
}

- (void)tickSecond {
    NSDate *now = [NSDate date];
    double tzHours = (double)[[NSTimeZone localTimeZone] secondsFromGMTForDate:now] / 3600.0;
    double hrs[6];
    PBComputePrayerHours(now, self.lat, self.lon, tzHours, hrs);

    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDateComponents *nc = [cal components:(NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond) fromDate:now];
    double nowSec = nc.hour * 3600.0 + nc.minute * 60.0 + nc.second;

    NSArray *names = @[ @"Fadschr", @"Sonnenaufgang", @"Dhuhr", @"Asr", @"Maghrib", @"Ischa" ];
    NSInteger nextIdx = 0;
    double minDiff = 1e9;
    // Next prayer skips Sonnenaufgang (index 1)
    NSInteger prayerIndices[5] = { 0, 2, 3, 4, 5 };
    for (int k = 0; k < 5; k++) {
        NSInteger idx = prayerIndices[k];
        double targetSec = PBFixHour(hrs[idx]) * 3600.0;
        double diff = targetSec - nowSec;
        if (diff <= 0) diff += 86400.0;
        if (diff < minDiff) {
            minDiff = diff;
            nextIdx = idx;
        }
    }

    NSInteger rem = (NSInteger)llround(minDiff);
    NSInteger rh = rem / 3600;
    NSInteger rm = (rem % 3600) / 60;
    NSInteger rs = rem % 60;
    self.nextNameLabel.text = names[(NSUInteger)nextIdx];
    self.countdownLabel.text = [NSString stringWithFormat:@"%02ld:%02ld:%02ld", (long)rh, (long)rm, (long)rs];

    for (NSUInteger i = 0; i < 6; i++) {
        UILabel *l = self.rowLeftLabels[i];
        UILabel *r = self.rowRightLabels[i];
        r.text = PBFormatHourMin(hrs[i]);
        BOOL isNext = ((NSInteger)i == nextIdx);
        if (i == 1) {
            l.textColor = self.theme.dimColor;
            r.textColor = self.theme.dimColor;
        } else {
            l.textColor = isNext ? self.theme.textColor : self.theme.mutedColor;
            r.textColor = isNext ? self.theme.textColor : self.theme.mutedColor;
        }
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    CGFloat heroH = 24.0f;
    self.nextNameLabel.frame = CGRectMake(b.origin.x, b.origin.y + 2.0f, b.size.width * 0.50f, heroH);
    self.countdownLabel.frame = CGRectMake(b.origin.x + b.size.width * 0.50f, b.origin.y + 2.0f, b.size.width * 0.50f, heroH);

    CGFloat divY = b.origin.y + heroH + 8.0f;
    self.divider.frame = CGRectMake(b.origin.x, divY, b.size.width, 1.0f);

    CGFloat listY = divY + 6.0f;
    CGFloat avail = MAX(30.0f, CGRectGetMaxY(b) - listY);
    CGFloat rowH = avail / 6.0f;
    for (NSUInteger i = 0; i < 6; i++) {
        CGFloat y = listY + (CGFloat)i * rowH;
        ((UILabel *)self.rowLeftLabels[i]).frame = CGRectMake(b.origin.x, y, b.size.width * 0.65f, rowH);
        ((UILabel *)self.rowRightLabels[i]).frame = CGRectMake(b.origin.x + b.size.width * 0.65f, y, b.size.width * 0.35f, rowH);
    }
}

@end

#pragma mark - 5b. PBSunMoonQuoteWidgetView (sun, moon, quote)

@interface PBSunMoonQuoteWidgetView : PBWidgetCardView
@property (nonatomic, strong) UILabel *bigLabel;
@property (nonatomic, strong) UILabel *subLabel;
@end

@implementation PBSunMoonQuoteWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = [[self.widgetType stringByReplacingOccurrencesOfString:@"-" withString:@" "] uppercaseString];
        _bigLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _bigLabel.numberOfLines = 0;
        _bigLabel.textAlignment = NSTextAlignmentCenter;
        _bigLabel.textColor = theme.textColor;
        _bigLabel.font = [PBTheme mediumFontOfSize:15.0f];
        [self addSubview:_bigLabel];
        _subLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _subLabel.textAlignment = NSTextAlignmentCenter;
        _subLabel.textColor = theme.mutedColor;
        _subLabel.font = [PBTheme regularFontOfSize:12.0f];
        [self addSubview:_subLabel];
        [self refreshLocal];
    }
    return self;
}
- (void)refreshLocal {
    if ([self.widgetType isEqualToString:@"moon"]) {
        // Known new moon reference: 2000-01-06 18:14 UTC, synodic month = 29.530588853 days
        double days = ([[NSDate date] timeIntervalSince1970] - 947182440.0) / 86400.0;
        double phase = fmod(days, 29.530588853) / 29.530588853;
        if (phase < 0) phase += 1.0;
        double illum = (1.0 - cos(phase * 2.0 * M_PI)) * 50.0;
        NSString *name = @"New Moon";
        if (phase < 0.0625 || phase >= 0.9375) name = @"New Moon";
        else if (phase < 0.1875) name = @"Waxing Crescent";
        else if (phase < 0.3125) name = @"First Quarter";
        else if (phase < 0.4375) name = @"Waxing Gibbous";
        else if (phase < 0.5625) name = @"Full Moon";
        else if (phase < 0.6875) name = @"Waning Gibbous";
        else if (phase < 0.8125) name = @"Last Quarter";
        else name = @"Waning Crescent";
        self.bigLabel.font = [PBTheme boldFontOfSize:20.0f];
        self.bigLabel.text = name;
        self.subLabel.text = [NSString stringWithFormat:@"%.0f%% illuminated", illum];
    } else if ([self.widgetType isEqualToString:@"quote"]) {
        static NSArray *quotes = nil;
        if (!quotes) quotes = @[
            @"Simplicity is prerequisite for reliability. — E. Dijkstra",
            @"Make it work, make it right, make it fast. — K. Beck",
            @"Focus is a matter of deciding what things you're not going to do. — J. Carmack",
            @"Perfection is achieved when there is nothing left to take away. — Saint-Exupéry",
            @"Programs must be written for people to read. — H. Abelson"
        ];
        NSUInteger idx = ((NSUInteger)([[NSDate date] timeIntervalSince1970] / 3600)) % quotes.count;
        self.bigLabel.text = quotes[idx];
    }
}
- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    if ([self.widgetType isEqualToString:@"sun"]) {
        NSDictionary *daily = PBDict(snapshot.weather[@"daily"]);
        NSString *sr = PBString(PBArray(daily[@"sunrise"]).firstObject, @"");
        NSString *ss = PBString(PBArray(daily[@"sunset"]).firstObject, @"");
        if (sr.length >= 16) sr = [sr substringWithRange:NSMakeRange(11, 5)];
        if (ss.length >= 16) ss = [ss substringWithRange:NSMakeRange(11, 5)];
        self.bigLabel.font = [PBTheme monoBoldFontOfSize:18.0f];
        self.bigLabel.text = (sr.length > 0 && ss.length > 0) ? [NSString stringWithFormat:@"☀ Rise %@\n☾ Set  %@", sr, ss] : @"Waiting for solar data…";
    } else if ([self.widgetType isEqualToString:@"prayer-times"]) {
        self.bigLabel.font = [PBTheme regularFontOfSize:13.0f];
        self.bigLabel.text = PBString(PBDict(snapshot.config[@"weather"])[@"city"], @"Location configured on PC");
        self.subLabel.text = @"Solar times";
    } else {
        [self refreshLocal];
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    self.bigLabel.frame = CGRectMake(b.origin.x, b.origin.y, b.size.width, MAX(24.0f, b.size.height - 20.0f));
    self.subLabel.frame = CGRectMake(b.origin.x, CGRectGetMaxY(b) - 18.0f, b.size.width, 18.0f);
}
@end

#pragma mark - 6. PBNavigationWidgetView (button, pagebuttons, pcswitch, label, rules)

@interface PBNavigationWidgetView : PBWidgetCardView
@property (nonatomic, strong) NSMutableArray *buttons;
@property (nonatomic, strong) UILabel *titleBanner;
@property (nonatomic, copy) NSString *lastSig;
@end

@implementation PBNavigationWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        _buttons = [NSMutableArray array];
        if ([self.widgetType isEqualToString:@"label"]) {
            self.hidesHeader = YES;
            self.backgroundColor = [UIColor clearColor];
            self.layer.borderWidth = 0.0f;
            _titleBanner = [[UILabel alloc] initWithFrame:CGRectZero];
            _titleBanner.font = [PBTheme boldFontOfSize:20.0f];
            _titleBanner.textColor = theme.textColor;
            _titleBanner.text = PBString(self.options[@"text"], PBString(self.options[@"title"], @"Label"));
            [self addSubview:_titleBanner];
        } else if ([self.widgetType isEqualToString:@"button"]) {
            self.hidesHeader = YES;
            UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
            NSString *lbl = PBString(self.options[@"label"], PBString(self.options[@"shortcut"], @"Run"));
            [b setTitle:lbl forState:UIControlStateNormal];
            [b setTitleColor:theme.textColor forState:UIControlStateNormal];
            b.titleLabel.font = [PBTheme boldFontOfSize:18.0f];
            UIColor *tint = [PBTheme colorFromHex:PBString(self.options[@"color"], @"") fallback:theme.accentColor];
            b.backgroundColor = [tint colorWithAlphaComponent:0.25f];
            b.layer.cornerRadius = 10.0f;
            [b addTarget:self action:@selector(onTapBigButton) forControlEvents:UIControlEventTouchUpInside];
            [self addSubview:b];
            [_buttons addObject:b];
        } else if ([self.widgetType isEqualToString:@"rules"]) {
            self.headerLabel.text = @"AUTOMATION RULES";
            _titleBanner = [[UILabel alloc] initWithFrame:CGRectZero];
            _titleBanner.numberOfLines = 0;
            _titleBanner.font = [PBTheme regularFontOfSize:13.0f];
            _titleBanner.textColor = theme.textColor;
            [self addSubview:_titleBanner];
            UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
            [b setTitle:@"Pause rules (1h)" forState:UIControlStateNormal];
            [b setTitleColor:theme.textColor forState:UIControlStateNormal];
            b.titleLabel.font = [PBTheme boldFontOfSize:13.0f];
            b.backgroundColor = theme.cardHighlightColor;
            b.layer.cornerRadius = 8.0f;
            [b addTarget:self action:@selector(onToggleRulesPause) forControlEvents:UIControlEventTouchUpInside];
            [self addSubview:b];
            [_buttons addObject:b];
        } else {
            self.headerLabel.text = [self.widgetType isEqualToString:@"pcswitch"] ? @"COMPUTERS" : @"PAGES";
        }
    }
    return self;
}
- (void)onTapBigButton {
    NSString *sc = PBString(self.options[@"shortcut"], PBString(self.options[@"id"], @""));
    if (sc.length > 0) {
        [self.client postJSON:[NSString stringWithFormat:@"/api/run/%@", PBPercentEncodeQueryValue(sc)] body:nil completion:nil];
    }
}
- (void)onToggleRulesPause {
    UIButton *b = self.buttons.firstObject;
    BOOL paused = [[b titleForState:UIControlStateNormal] hasPrefix:@"Resume"];
    [self.client postJSON:[NSString stringWithFormat:@"/api/rules/pause?minutes=%d", paused ? 0 : 60] body:nil completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [PBWidgetCardView postToast:(paused ? @"Rules resumed" : @"Rules paused for 1h") isError:(status != 200)];
        });
    }];
}
- (void)onPageBtn:(UIButton *)btn {
    [[NSNotificationCenter defaultCenter] postNotificationName:PBNavigateToPageNotification object:nil userInfo:@{ @"index": @(btn.tag) }];
}
- (void)onPCBtn:(UIButton *)btn {
    NSArray *pcs = [PBPairingStore sharedStore].computers;
    if ((NSUInteger)btn.tag < pcs.count) {
        PBPairedComputer *pc = pcs[(NSUInteger)btn.tag];
        [[NSNotificationCenter defaultCenter] postNotificationName:PBSwitchPCNotification object:nil userInfo:@{ @"id": pc.identifier }];
    }
}
- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    if ([self.widgetType isEqualToString:@"rules"]) {
        NSArray *r = PBArray(snapshot.state[@"rules"]) ?: @[];
        long long pausedUntil = PBLongLong(snapshot.state[@"rulesPaused"], 0);
        BOOL paused = pausedUntil > (long long)([[NSDate date] timeIntervalSince1970] * 1000.0);
        self.subHeaderLabel.text = paused ? @"PAUSED" : [NSString stringWithFormat:@"%lu active", (unsigned long)r.count];
        self.subHeaderLabel.textColor = paused ? self.theme.warnColor : self.theme.okColor;
        NSMutableArray *lines = [NSMutableArray array];
        for (id item in r) {
            NSString *s = [item isKindOfClass:[NSString class]] ? (NSString *)item : PBString(PBDict(item)[@"name"], @"Rule");
            [lines addObject:[@"• " stringByAppendingString:s]];
            if (lines.count >= 6) break;
        }
        self.titleBanner.text = lines.count > 0 ? [lines componentsJoinedByString:@"\n"] : @"No active rules right now";
        UIButton *b = self.buttons.firstObject;
        [b setTitle:(paused ? @"Resume rules" : @"Pause rules (1h)") forState:UIControlStateNormal];
        return;
    }
    if ([self.widgetType isEqualToString:@"pagebuttons"]) {
        NSArray *pages = snapshot.pages ?: @[];
        NSString *sig = [NSString stringWithFormat:@"p:%lu:%ld", (unsigned long)pages.count, (long)snapshot.currentPageIndex];
        if ([sig isEqualToString:self.lastSig]) return;
        self.lastSig = sig;
        for (UIButton *b in self.buttons) [b removeFromSuperview];
        [self.buttons removeAllObjects];
        for (NSUInteger i = 0; i < pages.count; i++) {
            NSDictionary *p = PBDict(pages[i]);
            UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
            b.tag = (NSInteger)i;
            [b setTitle:PBString(p[@"title"], @"Page") forState:UIControlStateNormal];
            BOOL cur = ((NSInteger)i == snapshot.currentPageIndex);
            [b setTitleColor:(cur ? [UIColor blackColor] : self.theme.textColor) forState:UIControlStateNormal];
            b.backgroundColor = cur ? self.theme.accentColor : self.theme.cardHighlightColor;
            b.titleLabel.font = [PBTheme boldFontOfSize:12.5f];
            b.layer.cornerRadius = 8.0f;
            [b addTarget:self action:@selector(onPageBtn:) forControlEvents:UIControlEventTouchUpInside];
            [self addSubview:b];
            [self.buttons addObject:b];
        }
        [self setNeedsLayout];
    } else if ([self.widgetType isEqualToString:@"pcswitch"]) {
        NSArray *pcs = [PBPairingStore sharedStore].computers;
        NSString *actId = [PBPairingStore sharedStore].activeComputer.identifier ?: @"";
        NSString *sig = [NSString stringWithFormat:@"pc:%lu:%@", (unsigned long)pcs.count, actId];
        if ([sig isEqualToString:self.lastSig]) return;
        self.lastSig = sig;
        for (UIButton *b in self.buttons) [b removeFromSuperview];
        [self.buttons removeAllObjects];
        for (NSUInteger i = 0; i < pcs.count; i++) {
            PBPairedComputer *pc = pcs[i];
            UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
            b.tag = (NSInteger)i;
            [b setTitle:pc.name forState:UIControlStateNormal];
            BOOL cur = [pc.identifier isEqualToString:actId];
            [b setTitleColor:(cur ? [UIColor blackColor] : self.theme.textColor) forState:UIControlStateNormal];
            b.backgroundColor = cur ? self.theme.cpuColor : self.theme.cardHighlightColor;
            b.titleLabel.font = [PBTheme boldFontOfSize:13.0f];
            b.layer.cornerRadius = 8.0f;
            [b addTarget:self action:@selector(onPCBtn:) forControlEvents:UIControlEventTouchUpInside];
            [self addSubview:b];
            [self.buttons addObject:b];
        }
        [self setNeedsLayout];
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    if ([self.widgetType isEqualToString:@"label"]) { self.titleBanner.frame = b; return; }
    if ([self.widgetType isEqualToString:@"button"]) { ((UIButton *)self.buttons.firstObject).frame = b; return; }
    if ([self.widgetType isEqualToString:@"rules"]) {
        CGFloat bh = 34.0f;
        self.titleBanner.frame = CGRectMake(b.origin.x, b.origin.y, b.size.width, MAX(20.0f, b.size.height - bh - 8.0f));
        ((UIButton *)self.buttons.firstObject).frame = CGRectMake(b.origin.x, CGRectGetMaxY(b) - bh, b.size.width, bh);
        return;
    }
    if (self.buttons.count == 0) return;
    NSInteger cols = (b.size.width > b.size.height * 1.4f) ? (NSInteger)MIN((NSUInteger)4, self.buttons.count) : 2;
    NSInteger rows = (NSInteger)((self.buttons.count + (NSUInteger)cols - 1) / (NSUInteger)cols);
    CGFloat gap = 6.0f;
    CGFloat cw = (b.size.width - gap * (cols - 1)) / (CGFloat)cols;
    CGFloat ch = (b.size.height - gap * (rows - 1)) / (CGFloat)MAX(1, rows);
    for (NSUInteger i = 0; i < self.buttons.count; i++) {
        NSInteger col = (NSInteger)(i % (NSUInteger)cols);
        NSInteger row = (NSInteger)(i / (NSUInteger)cols);
        ((UIButton *)self.buttons[i]).frame = CGRectMake(b.origin.x + col * (cw + gap), b.origin.y + row * (ch + gap), cw, ch);
    }
}
@end

#pragma mark - 7. PBFeedMonitorWidgetView (slack, mail, trello, gitea, github-stars, websites, feeds, stocks, jellyfin, 3D printers, batteries, computer-time, llama-swap, weather, air, crypto, exchange, hackernews, hermes)

@interface PBFeedMonitorWidgetView : PBWidgetCardView <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, copy) NSArray *rows; // @{ @"title":..., @"detail":..., @"color":..., @"action":... }
@end

@implementation PBFeedMonitorWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = [[self.widgetType stringByReplacingOccurrencesOfString:@"-" withString:@" "] uppercaseString];
        _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _tableView.backgroundColor = [UIColor clearColor];
        _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
        _tableView.dataSource = self;
        _tableView.delegate = self;
        _tableView.rowHeight = 38.0f;
        _tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
        [self addSubview:_tableView];
        _emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _emptyLabel.textAlignment = NSTextAlignmentCenter;
        _emptyLabel.numberOfLines = 3;
        _emptyLabel.font = [PBTheme regularFontOfSize:12.5f];
        _emptyLabel.textColor = theme.dimColor;
        _emptyLabel.text = @"Waiting for data…";
        [self addSubview:_emptyLabel];
    }
    return self;
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSString *t = self.widgetType;
    NSMutableArray *out = [NSMutableArray array];
    NSString *emptyMsg = @"No data";

    if ([t isEqualToString:@"slack"]) {
        NSDictionary *sn = PBDict(PBDict([snapshot feedForKey:@"slack"])[@"snapshot"]);
        self.subHeaderLabel.text = [NSString stringWithFormat:@"%ld unread", (long)PBInt(sn[@"count"], 0)];
        for (id it in PBArray(sn[@"items"])) {
            NSDictionary *d = PBDict(it);
            [out addObject:@{ @"title": [NSString stringWithFormat:@"%@ · %@", PBString(d[@"sender"], @""), PBString(d[@"conversation"], @"")],
                              @"detail": PBString(d[@"text"], PBString(d[@"kind"], @"")),
                              @"color": self.theme.textColor }];
        }
        emptyMsg = PBString(sn[@"error"], @"No unread Slack messages");
    } else if ([t isEqualToString:@"mail"]) {
        NSArray *accs = PBArray(PBDict([snapshot feedForKey:@"mail"])[@"accounts"]) ?: PBArray([snapshot feedForKey:@"mail"]) ?: @[];
        for (id it in accs) {
            NSDictionary *d = PBDict(it);
            NSInteger u = PBInt(d[@"unread"], 0);
            [out addObject:@{ @"title": PBString(d[@"name"], @"Mail"),
                              @"detail": [NSString stringWithFormat:@"%ld unread · %@", (long)u, PBString(d[@"state"], @"")],
                              @"color": u > 0 ? self.theme.warnColor : self.theme.textColor }];
        }
        emptyMsg = @"No mail accounts configured";
    } else if ([t isEqualToString:@"trello"]) {
        NSDictionary *sn = PBDict(PBDict([snapshot feedForKey:@"trello"])[@"snapshot"]) ?: PBDict([snapshot feedForKey:@"trello"]);
        for (id it in PBArray(sn[@"cards"])) {
            NSDictionary *d = PBDict(it);
            [out addObject:@{ @"title": PBString(d[@"name"], @"Card"),
                              @"detail": [NSString stringWithFormat:@"%@ · %@", PBString(d[@"board"], @""), PBString(d[@"list"], @"")],
                              @"color": self.theme.textColor,
                              @"trelloId": PBString(d[@"id"], @"") }];
        }
        emptyMsg = @"No Trello cards";
    } else if ([t isEqualToString:@"gitea"]) {
        NSDictionary *sn = PBDict(PBDict([snapshot feedForKey:@"gitea"])[@"snapshot"]) ?: PBDict([snapshot feedForKey:@"gitea"]);
        for (id it in PBArray(sn[@"reviewRequests"])) {
            NSDictionary *d = PBDict(it);
            [out addObject:@{ @"title": PBString(d[@"title"], @"PR"),
                              @"detail": [NSString stringWithFormat:@"Review · %@#%ld", PBString(d[@"repo"], @""), (long)PBInt(d[@"number"], 0)],
                              @"color": self.theme.warnColor }];
        }
        for (id it in PBArray(sn[@"myPrs"])) {
            NSDictionary *d = PBDict(it);
            [out addObject:@{ @"title": PBString(d[@"title"], @"PR"),
                              @"detail": [NSString stringWithFormat:@"PR · %@#%ld", PBString(d[@"repo"], @""), (long)PBInt(d[@"number"], 0)],
                              @"color": self.theme.textColor }];
        }
        emptyMsg = @"No Gitea pull requests";
    } else if ([t isEqualToString:@"github-stars"]) {
        NSArray *repos = PBArray(PBDict([snapshot feedForKey:@"githubStars"])[@"repos"]) ?: PBArray([snapshot feedForKey:@"githubStars"]) ?: @[];
        for (id it in repos) {
            NSDictionary *d = PBDict(it);
            [out addObject:@{ @"title": PBString(d[@"repo"], PBString(d[@"name"], @"Repo")),
                              @"detail": [NSString stringWithFormat:@"★ %ld", (long)PBInt(d[@"stars"], 0)],
                              @"color": self.theme.gpuPowerColor }];
        }
        emptyMsg = @"No tracked GitHub repos";
    } else if ([t isEqualToString:@"websites"]) {
        NSArray *sites = PBArray(PBDict([snapshot feedForKey:@"websites"])[@"sites"]) ?: PBArray([snapshot feedForKey:@"websites"]) ?: @[];
        for (id it in sites) {
            NSDictionary *d = PBDict(it);
            NSString *st = [PBString(d[@"state"], @"") lowercaseString];
            BOOL ok = [st isEqualToString:@"up"] || [st isEqualToString:@"ok"];
            [out addObject:@{ @"title": [NSString stringWithFormat:@"%@ %@", ok ? @"●" : @"✕", PBString(d[@"name"], @"Site")],
                              @"detail": [NSString stringWithFormat:@"%@ · %ld ms", [st uppercaseString], (long)PBInt(d[@"ms"], 0)],
                              @"color": ok ? self.theme.okColor : self.theme.errColor }];
        }
        emptyMsg = @"No websites monitored";
    } else if ([t isEqualToString:@"feeds"]) {
        NSArray *items = PBArray(PBDict([snapshot feedForKey:@"feeds"])[@"items"]) ?: @[];
        for (id it in items) {
            NSDictionary *d = PBDict(it);
            [out addObject:@{ @"title": PBString(d[@"title"], @""),
                              @"detail": PBString(d[@"source"], @""),
                              @"color": self.theme.textColor }];
            if (out.count >= 20) break;
        }
        emptyMsg = @"No RSS headlines";
    } else if ([t isEqualToString:@"stocks"] || [t isEqualToString:@"guba"]) {
        id rawStock = [t isEqualToString:@"guba"] ? ([snapshot feedForKey:@"guba"] ?: [snapshot feedForKey:@"stocks"]) : [snapshot feedForKey:@"stocks"];
        NSArray *items = PBArray(PBDict(rawStock)[@"items"]) ?: PBArray(PBDict(rawStock)[@"quotes"]) ?: PBArray(PBDict(rawStock)[@"posts"]) ?: PBArray(rawStock) ?: @[];
        for (id it in items) {
            NSDictionary *d = PBDict(it);
            if (!d) continue;
            if ([t isEqualToString:@"guba"] && PBString(d[@"title"], @"").length > 0) {
                [out addObject:@{ @"title": PBString(d[@"title"], @""),
                                  @"detail": PBString(d[@"author"], PBString(d[@"time"], @"")),
                                  @"color": self.theme.textColor }];
            } else {
                double chg = PBDouble(d[@"changePct"], PBDouble(d[@"pct"], 0.0));
                [out addObject:@{ @"title": PBString(d[@"symbol"], PBString(d[@"name"], @"Stock")),
                                  @"detail": [NSString stringWithFormat:@"%.2f (%+.2f%%)", PBDouble(d[@"price"], 0.0), chg],
                                  @"color": chg >= 0 ? self.theme.okColor : self.theme.errColor }];
            }
            if (out.count >= 20) break;
        }
        emptyMsg = [t isEqualToString:@"guba"] ? @"No Guba feed items" : @"No stocks configured";
    } else if ([t isEqualToString:@"jellyfin"]) {
        NSDictionary *jf = PBDict([snapshot feedForKey:@"jellyfin"]);
        for (id it in PBArray(jf[@"playing"])) {
            NSDictionary *d = PBDict(it);
            NSDictionary *item = PBDict(d[@"item"]);
            [out addObject:@{ @"title": [@"▶ " stringByAppendingString:PBString(item[@"title"], @"Playing")],
                              @"detail": [NSString stringWithFormat:@"%@ · %@", PBString(d[@"user"], @""), PBString(d[@"device"], @"")],
                              @"color": self.theme.cpuColor }];
        }
        for (id it in PBArray(jf[@"latest"])) {
            NSDictionary *d = PBDict(it);
            [out addObject:@{ @"title": PBString(d[@"title"], @"Media"),
                              @"detail": PBString(d[@"tag"], @"Latest"),
                              @"color": self.theme.textColor }];
            if (out.count >= 12) break;
        }
        emptyMsg = @"Jellyfin not configured";
    } else if ([t isEqualToString:@"bambu"] || [t isEqualToString:@"klipper"] || [t isEqualToString:@"octoprint"]) {
        NSDictionary *pr = PBDict([snapshot feedForKey:t]);
        NSArray *list = PBArray(pr[@"printers"]) ?: PBArray([snapshot feedForKey:t]) ?: @[];
        for (id it in list) {
            NSDictionary *p = PBDict(it);
            NSDictionary *job = PBDict(p[@"job"]);
            NSString *st = PBString(p[@"state"], @"offline");
            double prog = PBDouble(job[@"progress"], -1.0);
            NSString *detail = prog >= 0 ? [NSString stringWithFormat:@"%@ · %.0f%% · %@", st, prog, PBString(job[@"file"], @"")] : st;
            [out addObject:@{ @"title": PBString(p[@"name"], [t uppercaseString]),
                              @"detail": detail,
                              @"color": [[st lowercaseString] isEqualToString:@"printing"] ? self.theme.okColor : self.theme.textColor }];
        }
        emptyMsg = [NSString stringWithFormat:@"No %@ printers configured", t];
    } else if ([t isEqualToString:@"batteries"]) {
        NSArray *devs = PBArray(PBDict([snapshot feedForKey:@"batteries"])[@"devices"]) ?: @[];
        for (id it in devs) {
            NSDictionary *d = PBDict(it);
            NSInteger lvl = PBInt(d[@"level"], 0);
            BOOL chg = PBBool(d[@"charging"], NO);
            [out addObject:@{ @"title": PBString(d[@"name"], @"Device"),
                              @"detail": [NSString stringWithFormat:@"%ld%%%@", (long)lvl, chg ? @" ⚡" : @""],
                              @"color": lvl <= 20 ? self.theme.errColor : self.theme.okColor }];
        }
        emptyMsg = @"No peripheral batteries";
    } else if ([t isEqualToString:@"computer-time"] || [t isEqualToString:@"focushistory"]) {
        NSDictionary *ct = PBDict([snapshot feedForKey:@"computerTime"]);
        self.subHeaderLabel.text = PBFormatUptime(PBLongLong(ct[@"totalSec"], PBLongLong(ct[@"todaySec"], 0)));
        for (id it in PBArray(ct[@"apps"]) ?: PBArray(ct[@"top"])) {
            NSDictionary *d = PBDict(it);
            [out addObject:@{ @"title": PBString(d[@"name"], @"App"),
                              @"detail": PBFormatUptime(PBLongLong(d[@"seconds"], PBLongLong(d[@"sec"], 0))),
                              @"color": self.theme.textColor }];
        }
        emptyMsg = @"Computer time tracking is off";
    } else if ([t isEqualToString:@"llama-swap"]) {
        NSDictionary *ls = PBDict([snapshot feedForKey:@"llamaswap"]);
        BOOL conn = PBBool(ls[@"connected"], NO);
        self.subHeaderLabel.text = conn ? [NSString stringWithFormat:@"%.1f tok/s", PBDouble(ls[@"genTps"], 0.0)] : @"Offline";
        for (id m in PBArray(ls[@"loadedModels"])) {
            NSString *name = [m isKindOfClass:[NSString class]] ? (NSString *)m : PBString(PBDict(m)[@"id"], @"Model");
            [out addObject:@{ @"title": name, @"detail": @"Loaded", @"color": self.theme.cpuColor }];
        }
        if (out.count == 0 && conn) {
            [out addObject:@{ @"title": @"llama-swap ready", @"detail": [NSString stringWithFormat:@"%ld requests today", (long)PBInt(ls[@"todayRequests"], 0)], @"color": self.theme.okColor }];
        }
        emptyMsg = @"Configure llama-swap in PC Settings";
    } else if ([t isEqualToString:@"weather"] || [t isEqualToString:@"air"]) {
        NSDictionary *cur = PBDict(snapshot.weather[@"current"]);
        if (cur) {
            NSDictionary *wCfg = PBDict(snapshot.config[@"weather"]);
            NSString *unit = [PBString(wCfg[@"unit"], @"celsius") isEqualToString:@"fahrenheit"] ? @"°F" : @"°C";
            [out addObject:@{ @"title": [NSString stringWithFormat:@"%@  %.0f%@", PBString(wCfg[@"city"], @"Weather"), PBDouble(cur[@"temperature_2m"], 0.0), unit],
                              @"detail": [NSString stringWithFormat:@"Code %ld", (long)PBInt(cur[@"weather_code"], 0)],
                              @"color": self.theme.infoColor }];
        }
        emptyMsg = @"Loading weather…";
    } else if ([t isEqualToString:@"hermes-office"]) {
        NSDictionary *h = PBDict(snapshot.work[@"hermes"]);
        for (id a in PBArray(h[@"agents"])) {
            NSDictionary *d = PBDict(a);
            [out addObject:@{ @"title": PBString(d[@"name"], @"Agent"), @"detail": PBString(d[@"status"], @""), @"color": self.theme.cpuColor }];
        }
        emptyMsg = @"Hermes office is off";
    } else if ([t isEqualToString:@"crypto"] || [t isEqualToString:@"exchange"] || [t isEqualToString:@"hackernews"]) {
        NSArray *arr = PBArray([snapshot feedForKey:t]) ?: @[];
        [out addObjectsFromArray:arr];
        emptyMsg = [NSString stringWithFormat:@"Loading %@…", t];
    }

    self.rows = out;
    self.emptyLabel.hidden = (out.count > 0);
    self.emptyLabel.text = emptyMsg;
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return (NSInteger)self.rows.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"PBFeedCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.font = [PBTheme mediumFontOfSize:13.0f];
        cell.detailTextLabel.font = [PBTheme monoFontOfSize:11.0f];
    }
    NSDictionary *r = self.rows[(NSUInteger)indexPath.row];
    cell.selectionStyle = (PBString(r[@"trelloId"], @"").length > 0) ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    cell.textLabel.text = PBString(r[@"title"], @"");
    cell.textLabel.textColor = r[@"color"] ?: self.theme.textColor;
    cell.detailTextLabel.text = PBString(r[@"detail"], @"");
    cell.detailTextLabel.textColor = self.theme.mutedColor;
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *r = self.rows[(NSUInteger)indexPath.row];
    NSString *tid = PBString(r[@"trelloId"], @"");
    if (tid.length > 0) {
        NSString *path = [NSString stringWithFormat:@"/api/trello/open?id=%@&page=%@&widget=%@",
                          PBPercentEncodeQueryValue(tid), PBPercentEncodeQueryValue(self.pageId), PBPercentEncodeQueryValue(self.widgetId)];
        [self.client postJSON:path body:nil completion:nil];
    }
}
- (void)layoutSubviews { [super layoutSubviews]; CGRect b = [self contentBounds]; self.tableView.frame = b; self.emptyLabel.frame = b; }
@end

#pragma mark - 8. PBMediaImageWidgetView (photos slideshow, live camera snapshots, static image)

@interface PBMediaImageWidgetView : PBWidgetCardView
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, copy) NSArray *photoIds;
@property (nonatomic, assign) NSUInteger photoIndex;
@property (nonatomic, assign) NSTimeInterval lastFetch;
@property (nonatomic, assign) BOOL inFlight;
@end

@implementation PBMediaImageWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.hidesHeader = [self.widgetType isEqualToString:@"photos"] || [self.widgetType isEqualToString:@"image"];
        self.headerLabel.text = [self.widgetType uppercaseString];
        _imageView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _imageView.contentMode = UIViewContentModeScaleAspectFill;
        _imageView.clipsToBounds = YES;
        [self addSubview:_imageView];
        _statusLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _statusLabel.textAlignment = NSTextAlignmentCenter;
        _statusLabel.font = [PBTheme regularFontOfSize:12.0f];
        _statusLabel.textColor = theme.dimColor;
        _statusLabel.text = [NSString stringWithFormat:@"Loading %@…", self.widgetType];
        [self addSubview:_statusLabel];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTapImage)];
        [self addGestureRecognizer:tap];
    }
    return self;
}
- (void)onTapImage {
    self.lastFetch = 0;
    if ([self.widgetType isEqualToString:@"photos"] && self.photoIds.count > 0) {
        self.photoIndex = (self.photoIndex + 1) % self.photoIds.count;
        [self loadNextPhoto];
    }
}
- (void)loadNextPhoto {
    if (self.inFlight || self.photoIds.count == 0) return;
    NSString *pid = PBString(self.photoIds[self.photoIndex % self.photoIds.count], @"");
    if (pid.length == 0) return;
    self.inFlight = YES;
    __weak typeof(self) weakSelf = self;
    [self.client getData:[NSString stringWithFormat:@"/api/photos/%@", PBPercentEncodeQueryValue(pid)] completion:^(NSInteger status, NSString *ct, NSData *data, NSError *err) {
        UIImage *img = (status == 200) ? [PBWidgetCardView downscaledImageFromData:data maxDimension:512.0f] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            PBMediaImageWidgetView *s = weakSelf;
            if (!s) return;
            s.inFlight = NO;
            s.lastFetch = [NSDate timeIntervalSinceReferenceDate];
            if (img) { s.imageView.image = img; s.statusLabel.hidden = YES; }
        });
    }];
}
- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    if (!snapshot.online) return;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if ([self.widgetType isEqualToString:@"photos"]) {
        if (self.photoIds.count == 0 && !self.inFlight) {
            self.inFlight = YES;
            __weak typeof(self) weakSelf = self;
            [self.client getJSON:@"/api/photos" completion:^(NSInteger status, id json, NSError *err) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    PBMediaImageWidgetView *s = weakSelf;
                    if (!s) return;
                    s.inFlight = NO;
                    NSArray *ids = PBArray(PBDict(json)[@"ids"]);
                    if (ids.count > 0) { s.photoIds = ids; [s loadNextPhoto]; }
                    else s.statusLabel.text = @"No photos configured";
                });
            }];
        } else if (self.photoIds.count > 0 && (now - self.lastFetch) > MAX(10.0, PBDouble(self.options[@"interval"], 30.0))) {
            self.photoIndex = (self.photoIndex + 1) % self.photoIds.count;
            [self loadNextPhoto];
        }
    } else if ([self.widgetType isEqualToString:@"camera"]) {
        if (!self.inFlight && (now - self.lastFetch) >= 2.0) {
            self.inFlight = YES;
            NSString *wref = [NSString stringWithFormat:@"%@/%@", self.pageId, self.widgetId];
            NSString *path = [NSString stringWithFormat:@"/api/camera?widget=%@&fresh=1", PBPercentEncodeQueryValue(wref)];
            __weak typeof(self) weakSelf = self;
            [self.client getData:path completion:^(NSInteger status, NSString *ct, NSData *data, NSError *err) {
                UIImage *img = (status == 200) ? [PBWidgetCardView downscaledImageFromData:data maxDimension:512.0f] : nil;
                dispatch_async(dispatch_get_main_queue(), ^{
                    PBMediaImageWidgetView *s = weakSelf;
                    if (!s) return;
                    s.inFlight = NO;
                    s.lastFetch = [NSDate timeIntervalSinceReferenceDate];
                    if (img) { s.imageView.image = img; s.statusLabel.hidden = YES; }
                    else s.statusLabel.text = @"Camera offline";
                });
            }];
        }
    } else if ([self.widgetType isEqualToString:@"image"]) {
        if (!self.inFlight && !self.imageView.image && (now - self.lastFetch) >= 15.0) {
            NSString *urlStr = PBString(self.options[@"url"], PBString(self.options[@"src"], @""));
            if (urlStr.length == 0) {
                self.statusLabel.text = @"No image URL set";
            } else if ([urlStr hasPrefix:@"data:image/"]) {
                NSRange comma = [urlStr rangeOfString:@","];
                if (comma.location != NSNotFound) {
                    NSData *d = [[NSData alloc] initWithBase64EncodedString:[urlStr substringFromIndex:comma.location + 1] options:NSDataBase64DecodingIgnoreUnknownCharacters];
                    UIImage *img = [PBWidgetCardView downscaledImageFromData:d maxDimension:512.0f];
                    if (img) { self.imageView.image = img; self.statusLabel.hidden = YES; }
                }
                self.lastFetch = now;
            } else if ([urlStr hasPrefix:@"/"]) {
                self.inFlight = YES;
                __weak typeof(self) weakSelf = self;
                [self.client getData:urlStr completion:^(NSInteger status, NSString *ct, NSData *data, NSError *err) {
                    UIImage *img = (status == 200) ? [PBWidgetCardView downscaledImageFromData:data maxDimension:512.0f] : nil;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        PBMediaImageWidgetView *s = weakSelf;
                        if (!s) return;
                        s.inFlight = NO;
                        s.lastFetch = [NSDate timeIntervalSinceReferenceDate];
                        if (img) { s.imageView.image = img; s.statusLabel.hidden = YES; }
                        else s.statusLabel.text = @"Image unavailable";
                    });
                }];
            } else {
                NSURL *u = [NSURL URLWithString:urlStr];
                if (u) {
                    self.inFlight = YES;
                    __weak typeof(self) weakSelf = self;
                    NSURLSession *sess = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration ephemeralSessionConfiguration]];
                    [[sess dataTaskWithURL:u completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
                        UIImage *img = (!err && data.length > 0) ? [PBWidgetCardView downscaledImageFromData:data maxDimension:512.0f] : nil;
                        dispatch_async(dispatch_get_main_queue(), ^{
                            PBMediaImageWidgetView *s = weakSelf;
                            if (!s) return;
                            s.inFlight = NO;
                            s.lastFetch = [NSDate timeIntervalSinceReferenceDate];
                            if (img) { s.imageView.image = img; s.statusLabel.hidden = YES; }
                            else s.statusLabel.text = @"Image load failed";
                        });
                        [sess finishTasksAndInvalidate];
                    }] resume];
                }
            }
        }
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect r = self.hidesHeader ? self.bounds : [self contentBounds];
    self.imageView.frame = r;
    self.statusLabel.frame = r;
}
@end

#pragma mark - 9. PBStackWidgetView (Smart Stack mounting real child widgets!)

@interface PBStackWidgetView : PBWidgetCardView
@property (nonatomic, strong) NSMutableArray *children;
@property (nonatomic, strong) UIButton *nextBtn;
@property (nonatomic, assign) NSUInteger currentIndex;
@property (nonatomic, assign) NSInteger rotateSeconds;
@property (nonatomic, assign) NSInteger elapsed;
@end

@implementation PBStackWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.hidesHeader = YES;
        _children = [NSMutableArray array];
        _rotateSeconds = MAX(0, PBInt(self.options[@"interval"], 10));
        NSArray *items = PBArray(self.options[@"items"]) ?: PBArray(self.options[@"widgets"]) ?: @[];
        for (id it in items) {
            NSDictionary *childSpec = PBDict(it);
            if (!childSpec) continue;
            if ([[PBString(childSpec[@"type"], @"") lowercaseString] isEqualToString:@"stack"]) continue; // prevent recursion
            PBWidgetCardView *cv = [PBWidgetCardView widgetViewForSpec:childSpec pageId:pageId theme:theme client:client];
            cv.layer.borderWidth = 0.0f;
            cv.backgroundColor = [UIColor clearColor];
            [self addSubview:cv];
            [_children addObject:cv];
            if (_children.count >= 12) break;
        }
        _nextBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [_nextBtn setTitleColor:theme.mutedColor forState:UIControlStateNormal];
        _nextBtn.titleLabel.font = [PBTheme monoBoldFontOfSize:10.5f];
        _nextBtn.backgroundColor = [UIColor colorWithWhite:0.0f alpha:0.45f];
        _nextBtn.layer.cornerRadius = 8.0f;
        [_nextBtn addTarget:self action:@selector(onNextChild) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_nextBtn];
        [self syncVisibleChild];
    }
    return self;
}
- (void)onNextChild {
    if (self.children.count < 2) return;
    self.currentIndex = (self.currentIndex + 1) % self.children.count;
    self.elapsed = 0;
    [self syncVisibleChild];
}
- (void)syncVisibleChild {
    for (NSUInteger i = 0; i < self.children.count; i++) {
        ((UIView *)self.children[i]).hidden = (i != self.currentIndex);
    }
    self.nextBtn.hidden = (self.children.count < 2);
    if (self.children.count >= 2) {
        [self.nextBtn setTitle:[NSString stringWithFormat:@"%lu/%lu ▸", (unsigned long)(self.currentIndex + 1), (unsigned long)self.children.count]
                      forState:UIControlStateNormal];
    }
}
- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    for (PBWidgetCardView *cv in self.children) [cv updateWithSnapshot:snapshot];
}
- (void)tickSecond {
    for (PBWidgetCardView *cv in self.children) [cv tickSecond];
    if (self.children.count >= 2 && self.rotateSeconds > 0) {
        self.elapsed += 1;
        if (self.elapsed >= self.rotateSeconds) [self onNextChild];
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    for (UIView *cv in self.children) cv.frame = self.bounds;
    self.nextBtn.frame = CGRectMake(self.bounds.size.width - 48.0f, 6.0f, 42.0f, 20.0f);
    [self bringSubviewToFront:self.nextBtn];
}
@end

#pragma mark - PBLifeWidgetFactory

@implementation PBLifeWidgetFactory

+ (PBWidgetCardView *)widgetViewForType:(NSString *)type
                                   spec:(NSDictionary *)spec
                                 pageId:(NSString *)pageId
                                  theme:(PBTheme *)theme
                                 client:(PBAgentClient *)client {
    if ([type isEqualToString:@"analog"]) return [[PBAnalogClockWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    if ([type isEqualToString:@"wordclock"]) return [[PBWordClockWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    if ([type isEqualToString:@"worldclock"]) return [[PBWorldClockWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    if ([type isEqualToString:@"calendar"]) return [[PBCalendarGridWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    if ([type isEqualToString:@"agenda"] || [type isEqualToString:@"nextup"]) return [[PBAgendaWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    if ([type isEqualToString:@"progress"] || [type isEqualToString:@"countdown"]) return [[PBProgressCountdownWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    if ([type isEqualToString:@"counter"] || [type isEqualToString:@"water-intake"]) return [[PBCounterWaterWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    if ([type isEqualToString:@"breathe"]) return [[PBBreatheWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    if ([type isEqualToString:@"checklist"]) return [[PBChecklistWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    if ([type isEqualToString:@"prayer-times"]) {
        return [[PBPrayerTimesWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"sun"] || [type isEqualToString:@"moon"] || [type isEqualToString:@"quote"]) {
        return [[PBSunMoonQuoteWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"button"] || [type isEqualToString:@"pagebuttons"] || [type isEqualToString:@"pcswitch"] || [type isEqualToString:@"label"] || [type isEqualToString:@"rules"]) {
        return [[PBNavigationWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"photos"] || [type isEqualToString:@"camera"] || [type isEqualToString:@"image"]) {
        return [[PBMediaImageWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"stack"]) {
        return [[PBStackWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }

    static NSSet *feedTypes = nil;
    if (!feedTypes) {
        feedTypes = [NSSet setWithArray:@[
            @"slack", @"mail", @"trello", @"gitea", @"github-stars", @"websites", @"feeds",
            @"stocks", @"guba", @"jellyfin", @"bambu", @"klipper", @"octoprint", @"batteries",
            @"computer-time", @"focushistory", @"llama-swap", @"weather", @"air",
            @"crypto", @"exchange", @"hackernews", @"hermes-office"
        ]];
    }
    if ([feedTypes containsObject:type]) {
        return [[PBFeedMonitorWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    return nil;
}

@end
