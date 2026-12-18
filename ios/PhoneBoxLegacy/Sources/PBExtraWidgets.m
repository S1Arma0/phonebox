#import "PBExtraWidgets.h"
#import "PBAgentClient.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

#pragma mark - 1. PBTrackpadWidgetView (60 FPS multi-touch PC mouse & scroll pad)

@interface PBTrackpadWidgetView : PBWidgetCardView
@property (nonatomic, strong) UIView *padSurface;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, strong) UIButton *leftBtn;
@property (nonatomic, strong) UIButton *rightBtn;
@property (nonatomic, strong) UIButton *scrollUpBtn;
@property (nonatomic, strong) UIButton *scrollDownBtn;
@property (nonatomic, assign) CGPoint lastPanPoint;
@property (nonatomic, assign) CGFloat accumDx;
@property (nonatomic, assign) CGFloat accumDy;
@property (nonatomic, assign) BOOL flushScheduled;
@end

@implementation PBTrackpadWidgetView

- (UIButton *)makePadButton:(NSString *)title action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:self.theme.textColor forState:UIControlStateNormal];
    b.titleLabel.font = [PBTheme mediumFontOfSize:12.5f];
    b.backgroundColor = self.theme.cardHighlightColor;
    b.layer.cornerRadius = 7.0f;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"TRACKPAD";
        self.subHeaderLabel.text = @"1-finger move/tap · 2-finger scroll/right-click";

        _padSurface = [[UIView alloc] initWithFrame:CGRectZero];
        _padSurface.backgroundColor = [UIColor colorWithWhite:1.0f alpha:0.035f];
        _padSurface.layer.cornerRadius = 10.0f;
        _padSurface.layer.borderWidth = 1.0f;
        _padSurface.layer.borderColor = theme.borderColor.CGColor;
        _padSurface.multipleTouchEnabled = YES;
        [self addSubview:_padSurface];

        _hintLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _hintLabel.text = @"Touchpad";
        _hintLabel.textAlignment = NSTextAlignmentCenter;
        _hintLabel.font = [PBTheme mediumFontOfSize:13.0f];
        _hintLabel.textColor = theme.dimColor;
        _hintLabel.userInteractionEnabled = NO;
        [_padSurface addSubview:_hintLabel];

        UIPanGestureRecognizer *pan1 = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan1:)];
        pan1.minimumNumberOfTouches = 1;
        pan1.maximumNumberOfTouches = 1;
        [_padSurface addGestureRecognizer:pan1];

        UIPanGestureRecognizer *pan2 = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan2:)];
        pan2.minimumNumberOfTouches = 2;
        pan2.maximumNumberOfTouches = 2;
        [_padSurface addGestureRecognizer:pan2];

        UITapGestureRecognizer *tap1 = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTap1)];
        tap1.numberOfTouchesRequired = 1;
        [_padSurface addGestureRecognizer:tap1];

        UITapGestureRecognizer *tap2 = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTap2)];
        tap2.numberOfTouchesRequired = 2;
        [_padSurface addGestureRecognizer:tap2];

        _leftBtn = [self makePadButton:@"Left" action:@selector(onTap1)];
        _rightBtn = [self makePadButton:@"Right" action:@selector(onTap2)];
        _scrollUpBtn = [self makePadButton:@"Scroll Up" action:@selector(onScrollUp)];
        _scrollDownBtn = [self makePadButton:@"Scroll Dn" action:@selector(onScrollDown)];
        [self addSubview:_leftBtn];
        [self addSubview:_rightBtn];
        [self addSubview:_scrollUpBtn];
        [self addSubview:_scrollDownBtn];
    }
    return self;
}

- (void)sendEvent:(NSString *)type dx:(double)dx dy:(double)dy delta:(double)delta {
    NSDictionary *payload = @{ @"type": type, @"dx": @(dx), @"dy": @(dy), @"delta": @(delta) };
    [self.client postJSON:@"/api/trackpad" body:payload completion:nil];
}

- (void)scheduleFlushMove {
    if (self.flushScheduled) return;
    self.flushScheduled = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(45 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
        PBTrackpadWidgetView *s = weakSelf;
        if (!s) return;
        s.flushScheduled = NO;
        CGFloat dx = s.accumDx;
        CGFloat dy = s.accumDy;
        s.accumDx = 0;
        s.accumDy = 0;
        if (fabsf(dx) >= 0.5f || fabsf(dy) >= 0.5f) {
            double clampedDx = MAX(-500.0, MIN(500.0, (double)dx));
            double clampedDy = MAX(-500.0, MIN(500.0, (double)dy));
            [s sendEvent:@"move" dx:clampedDx dy:clampedDy delta:0];
        }
    });
}

- (void)onPan1:(UIPanGestureRecognizer *)gr {
    CGPoint pt = [gr translationInView:self.padSurface];
    [gr setTranslation:CGPointZero inView:self.padSurface];
    CGFloat sens = (CGFloat)PBDouble(self.options[@"sensitivity"], 1.8);
    self.accumDx += pt.x * sens;
    self.accumDy += pt.y * sens;
    [self scheduleFlushMove];
}

- (void)onPan2:(UIPanGestureRecognizer *)gr {
    CGPoint pt = [gr translationInView:self.padSurface];
    if (fabsf(pt.y) >= 12.0f) {
        [gr setTranslation:CGPointZero inView:self.padSurface];
        double delta = MAX(-400.0, MIN(400.0, (double)(-pt.y * 2.5)));
        [self sendEvent:@"scroll" dx:0 dy:0 delta:delta];
    }
}

- (void)onTap1 { [self sendEvent:@"click" dx:0 dy:0 delta:0]; }
- (void)onTap2 { [self sendEvent:@"rightClick" dx:0 dy:0 delta:0]; }
- (void)onScrollUp { [self sendEvent:@"scroll" dx:0 dy:0 delta:120]; }
- (void)onScrollDown { [self sendEvent:@"scroll" dx:0 dy:0 delta:-120]; }

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    CGFloat btnH = 34.0f;
    CGFloat padH = MAX(40.0f, b.size.height - btnH - 8.0f);
    self.padSurface.frame = CGRectMake(b.origin.x, b.origin.y, b.size.width, padH);
    self.hintLabel.frame = self.padSurface.bounds;

    CGFloat y = CGRectGetMaxY(b) - btnH;
    CGFloat gap = 6.0f;
    CGFloat bw = (b.size.width - gap * 3.0f) / 4.0f;
    self.leftBtn.frame = CGRectMake(b.origin.x, y, bw, btnH);
    self.rightBtn.frame = CGRectMake(b.origin.x + (bw + gap) * 1.0f, y, bw, btnH);
    self.scrollUpBtn.frame = CGRectMake(b.origin.x + (bw + gap) * 2.0f, y, bw, btnH);
    self.scrollDownBtn.frame = CGRectMake(b.origin.x + (bw + gap) * 3.0f, y, bw, btnH);
}

@end

#pragma mark - 2. PBObsWidgetView (obs, obs-scenes, obs-recording, obs-sources, obs-mixer, obs-replay, obs-camera, obs-transition)

@interface PBObsWidgetView : PBWidgetCardView <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UILabel *statusBanner;
@property (nonatomic, strong) UIButton *streamBtn;
@property (nonatomic, strong) UIButton *recordBtn;
@property (nonatomic, strong) UIButton *auxBtn;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, copy) NSArray *rows;
@property (nonatomic, copy) NSString *activeScene;
@property (nonatomic, assign) BOOL obsConnected;
@end

@implementation PBObsWidgetView

- (UIButton *)makeObsBtn:(NSString *)title action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:self.theme.textColor forState:UIControlStateNormal];
    b.titleLabel.font = [PBTheme boldFontOfSize:13.0f];
    b.backgroundColor = self.theme.cardHighlightColor;
    b.layer.cornerRadius = 8.0f;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = [[self.widgetType stringByReplacingOccurrencesOfString:@"-" withString:@" "] uppercaseString];
        self.headerLabel.textColor = theme.infoColor;

        _statusBanner = [[UILabel alloc] initWithFrame:CGRectZero];
        _statusBanner.font = [PBTheme boldFontOfSize:13.5f];
        _statusBanner.textColor = theme.mutedColor;
        [self addSubview:_statusBanner];

        _streamBtn = [self makeObsBtn:@"Stream" action:@selector(onStream)];
        _recordBtn = [self makeObsBtn:@"Record" action:@selector(onRecord)];
        _auxBtn = [self makeObsBtn:@"Mic" action:@selector(onAux)];
        [self addSubview:_streamBtn];
        [self addSubview:_recordBtn];
        [self addSubview:_auxBtn];

        _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _tableView.backgroundColor = [UIColor clearColor];
        _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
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
        _emptyLabel.text = @"Waiting for OBS Studio…";
        [self addSubview:_emptyLabel];
    }
    return self;
}

- (void)postObs:(NSString *)path {
    [self.client postJSON:path body:nil completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (status == 200) {
                [[NSNotificationCenter defaultCenter] postNotificationName:PBRefreshFeedNotification object:nil userInfo:@{ @"feed": @"obs" }];
            } else {
                NSString *msg = PBString(PBDict(json)[@"error"], @"OBS action failed");
                [PBWidgetCardView postToast:msg isError:YES];
            }
        });
    }];
}

- (void)onStream { [self postObs:@"/api/obs/stream"]; }
- (void)onRecord { [self postObs:@"/api/obs/record"]; }
- (void)onAux {
    if ([self.widgetType isEqualToString:@"obs-replay"]) [self postObs:@"/api/controls/obs/replay"];
    else if ([self.widgetType isEqualToString:@"obs-camera"]) [self postObs:@"/api/controls/obs/virtualcam"];
    else [self postObs:@"/api/obs/mic"];
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *obsRoot = PBDict([snapshot feedForKey:@"obs"]);
    NSDictionary *snap = PBDict(obsRoot[@"snapshot"]) ?: obsRoot;
    NSDictionary *deck = PBDict([snapshot feedForKey:@"obsDeck"]);

    BOOL connected = PBBool(snap[@"connected"], PBBool(deck[@"connected"], NO));
    self.obsConnected = connected;
    BOOL streaming = PBBool(snap[@"streaming"], NO);
    BOOL recording = PBBool(snap[@"recording"], NO);
    BOOL micMuted = PBBool(snap[@"micMuted"], NO);
    self.activeScene = PBString(snap[@"scene"], PBString(deck[@"scene"], @""));

    self.subHeaderLabel.text = connected ? (self.activeScene.length > 0 ? self.activeScene : @"Connected") : @"Offline";
    self.subHeaderLabel.textColor = connected ? self.theme.okColor : self.theme.dimColor;

    if (!connected) {
        self.statusBanner.text = PBString(snap[@"error"], @"OBS not connected");
        self.statusBanner.textColor = self.theme.warnColor;
    } else if (streaming && recording) {
        self.statusBanner.text = [NSString stringWithFormat:@"● LIVE %@ · REC %@",
                                  PBFormatDurationMs(PBLongLong(snap[@"streamMs"], 0)),
                                  PBFormatDurationMs(PBLongLong(snap[@"recordMs"], 0))];
        self.statusBanner.textColor = self.theme.errColor;
    } else if (streaming) {
        self.statusBanner.text = [NSString stringWithFormat:@"● LIVE %@", PBFormatDurationMs(PBLongLong(snap[@"streamMs"], 0))];
        self.statusBanner.textColor = self.theme.errColor;
    } else if (recording) {
        self.statusBanner.text = [NSString stringWithFormat:@"● REC %@", PBFormatDurationMs(PBLongLong(snap[@"recordMs"], 0))];
        self.statusBanner.textColor = self.theme.warnColor;
    } else {
        self.statusBanner.text = self.activeScene.length > 0 ? [@"Scene: " stringByAppendingString:self.activeScene] : @"OBS Ready";
        self.statusBanner.textColor = self.theme.textColor;
    }

    [self.streamBtn setTitle:(streaming ? @"Stop Live" : @"Stream") forState:UIControlStateNormal];
    self.streamBtn.backgroundColor = streaming ? [self.theme.errColor colorWithAlphaComponent:0.8f] : self.theme.cardHighlightColor;
    [self.recordBtn setTitle:(recording ? @"Stop Rec" : @"Record") forState:UIControlStateNormal];
    self.recordBtn.backgroundColor = recording ? [self.theme.warnColor colorWithAlphaComponent:0.8f] : self.theme.cardHighlightColor;

    if ([self.widgetType isEqualToString:@"obs-replay"]) {
        [self.auxBtn setTitle:@"Save Replay" forState:UIControlStateNormal];
    } else if ([self.widgetType isEqualToString:@"obs-camera"]) {
        [self.auxBtn setTitle:@"Virtual Cam" forState:UIControlStateNormal];
    } else {
        [self.auxBtn setTitle:(micMuted ? @"Mic Off" : @"Mic On") forState:UIControlStateNormal];
        self.auxBtn.backgroundColor = micMuted ? [self.theme.errColor colorWithAlphaComponent:0.75f] : self.theme.cardHighlightColor;
    }

    if ([self.widgetType isEqualToString:@"obs-mixer"]) {
        self.rows = PBArray(deck[@"inputs"]) ?: @[];
    } else if ([self.widgetType isEqualToString:@"obs-sources"]) {
        self.rows = PBArray(deck[@"items"]) ?: @[];
    } else {
        self.rows = PBArray(snap[@"scenes"]) ?: @[];
    }

    BOOL showList = !([self.widgetType isEqualToString:@"obs-recording"] || [self.widgetType isEqualToString:@"obs-replay"] || [self.widgetType isEqualToString:@"obs-camera"]);
    self.tableView.hidden = !showList;
    self.emptyLabel.hidden = !showList || (self.rows.count > 0);
    if (!connected) self.emptyLabel.text = PBString(snap[@"error"], @"Configure OBS WebSocket in PC Settings");
    else self.emptyLabel.text = @"No items";
    [self.tableView reloadData];
    [self setNeedsLayout];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.rows.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"PBObsCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.font = [PBTheme mediumFontOfSize:13.0f];
        cell.detailTextLabel.font = [PBTheme monoFontOfSize:11.5f];
    }
    id item = self.rows[(NSUInteger)indexPath.row];
    if ([item isKindOfClass:[NSString class]]) {
        NSString *scene = (NSString *)item;
        BOOL cur = [scene isEqualToString:self.activeScene];
        cell.textLabel.text = cur ? [@"▶ " stringByAppendingString:scene] : scene;
        cell.textLabel.textColor = cur ? self.theme.okColor : self.theme.textColor;
        cell.detailTextLabel.text = cur ? @"ACTIVE" : @"Switch";
        cell.detailTextLabel.textColor = cur ? self.theme.okColor : self.theme.dimColor;
    } else {
        NSDictionary *d = PBDict(item);
        cell.textLabel.text = PBString(d[@"name"], @"Item");
        cell.textLabel.textColor = self.theme.textColor;
        if ([self.widgetType isEqualToString:@"obs-mixer"]) {
            BOOL m = PBBool(d[@"muted"], NO);
            NSInteger vol = PBInt(d[@"volume"], 100);
            cell.detailTextLabel.text = m ? @"MUTED" : [NSString stringWithFormat:@"%ld%%", (long)vol];
            cell.detailTextLabel.textColor = m ? self.theme.errColor : self.theme.mutedColor;
        } else {
            BOOL en = PBBool(d[@"enabled"], YES);
            cell.detailTextLabel.text = en ? @"Visible" : @"Hidden";
            cell.detailTextLabel.textColor = en ? self.theme.okColor : self.theme.dimColor;
        }
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    id item = self.rows[(NSUInteger)indexPath.row];
    if ([item isKindOfClass:[NSString class]]) {
        NSString *p = [NSString stringWithFormat:@"/api/obs/scene?scene=%@", PBPercentEncodeQueryValue((NSString *)item)];
        [self postObs:p];
    } else {
        NSDictionary *d = PBDict(item);
        NSString *iid = PBString(d[@"id"], @"");
        if ([self.widgetType isEqualToString:@"obs-mixer"] && iid.length > 0) {
            BOOL m = PBBool(d[@"muted"], NO);
            NSString *p = [NSString stringWithFormat:@"/api/controls/obs/mute?id=%@&enabled=%@", PBPercentEncodeQueryValue(iid), m ? @"false" : @"true"];
            [self postObs:p];
        } else if ([self.widgetType isEqualToString:@"obs-sources"] && iid.length > 0) {
            BOOL en = PBBool(d[@"enabled"], YES);
            NSString *p = [NSString stringWithFormat:@"/api/controls/obs/source?id=%@&enabled=%@", PBPercentEncodeQueryValue(iid), en ? @"false" : @"true"];
            [self postObs:p];
        }
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    CGFloat btnH = 34.0f;
    CGFloat y = b.origin.y;
    self.statusBanner.frame = CGRectMake(b.origin.x, y, b.size.width, 20.0f);
    y += 24.0f;

    CGFloat btnY = self.tableView.hidden ? (y + 8.0f) : (CGRectGetMaxY(b) - btnH);
    CGFloat gap = 6.0f;
    CGFloat bw = (b.size.width - gap * 2.0f) / 3.0f;
    self.streamBtn.frame = CGRectMake(b.origin.x, btnY, bw, btnH);
    self.recordBtn.frame = CGRectMake(b.origin.x + bw + gap, btnY, bw, btnH);
    self.auxBtn.frame = CGRectMake(b.origin.x + (bw + gap) * 2.0f, btnY, bw, btnH);

    if (!self.tableView.hidden) {
        CGRect lr = CGRectMake(b.origin.x, y, b.size.width, MAX(0.0f, btnY - y - 6.0f));
        self.tableView.frame = lr;
        self.emptyLabel.frame = lr;
    }
}

@end

#pragma mark - 2b. PBPowerControlsWidgetView (Hold-to-Confirm OLED Power Controls with Server Lease >= 1500ms)

@interface PBPowerControlsWidgetView : PBWidgetCardView
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) PBHoldButton *sleepBtn;
@property (nonatomic, strong) PBHoldButton *hibernateBtn;
@property (nonatomic, strong) PBHoldButton *restartBtn;
@property (nonatomic, strong) PBHoldButton *shutdownBtn;
@property (nonatomic, assign) BOOL allowPower;
@property (nonatomic, assign) BOOL showHibernate;
@property (nonatomic, copy) NSString *pendingOp;
@property (nonatomic, copy) NSString *pendingLease;
@property (nonatomic, assign) NSTimeInterval armedAtTs;
@property (nonatomic, assign) BOOL waitingForLeaseCommit;
@property (nonatomic, assign) NSInteger armSeq;
@end

@implementation PBPowerControlsWidgetView

- (PBHoldButton *)makePowerBtn:(NSString *)title op:(NSString *)op label:(NSString *)label tint:(UIColor *)tint theme:(PBTheme *)theme {
    __weak typeof(self) weakSelf = self;
    PBHoldButton *b = [[PBHoldButton alloc] initWithFrame:CGRectZero];
    b.title = title;
    b.subtitle = @"2 Sek. gedrückt halten";
    b.holdDuration = 1.75; // Server PowerConfirmations requires >= 1500ms and <= 6000ms
    b.fillTintColor = tint;
    [b applyTheme:theme];
    b.onHoldStarted = ^{ [weakSelf armPowerOp:op]; };
    b.onHoldCancelled = ^{ [weakSelf cancelPowerArm]; };
    b.onHoldCompleted = ^{ [weakSelf commitPowerOp:op label:label]; };
    return b;
}

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        [self setHeaderTitle:@"LEISTUNGSSTEUERUNGEN" color:theme.mutedColor];
        _showHibernate = PBBool(self.options[@"showHibernate"], NO);

        _scrollView = [[UIScrollView alloc] initWithFrame:CGRectZero];
        _scrollView.showsVerticalScrollIndicator = NO;
        [self addSubview:_scrollView];

        _sleepBtn = [self makePowerBtn:@"Halten: Energiesparen" op:@"sleep" label:@"Energiesparen"
                                  tint:[theme.infoColor colorWithAlphaComponent:0.35f] theme:theme];
        [_scrollView addSubview:_sleepBtn];

        if (_showHibernate) {
            _hibernateBtn = [self makePowerBtn:@"Halten: Ruhezustand" op:@"hibernate" label:@"Ruhezustand"
                                          tint:[theme.ramColor colorWithAlphaComponent:0.35f] theme:theme];
            [_scrollView addSubview:_hibernateBtn];
        }

        _restartBtn = [self makePowerBtn:@"Halten: Neu starten" op:@"restart" label:@"Neu starten"
                                    tint:[theme.warnColor colorWithAlphaComponent:0.35f] theme:theme];
        [_scrollView addSubview:_restartBtn];

        _shutdownBtn = [self makePowerBtn:@"Halten: Herunterfahren" op:@"shutdown" label:@"Herunterfahren"
                                     tint:[theme.errColor colorWithAlphaComponent:0.38f] theme:theme];
        [_scrollView addSubview:_shutdownBtn];
    }
    return self;
}

- (void)cancelPowerArm {
    self.armSeq += 1;
    self.pendingOp = nil;
    self.pendingLease = nil;
    self.armedAtTs = 0;
    self.waitingForLeaseCommit = NO;
}

- (void)armPowerOp:(NSString *)op {
    self.armSeq += 1;
    NSInteger seq = self.armSeq;
    self.pendingOp = op;
    self.pendingLease = nil;
    self.armedAtTs = 0;
    self.waitingForLeaseCommit = NO;

    NSString *armPath = [NSString stringWithFormat:@"/api/controls/command/power-arm?id=%@&op=begin", PBPercentEncodeQueryValue(op)];
    __weak typeof(self) weakSelf = self;
    [self.client postJSON:armPath body:nil completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PBPowerControlsWidgetView *s = weakSelf;
            if (!s || s.armSeq != seq) return;
            NSDictionary *d = PBDict(json);
            BOOL ok = (status == 200) && PBBool(d[@"ok"], NO);
            NSString *lease = PBString(d[@"lease"], @"");
            if (ok && lease.length > 0) {
                s.pendingLease = lease;
                s.armedAtTs = [NSDate timeIntervalSinceReferenceDate];
                if (s.waitingForLeaseCommit) {
                    [s commitPowerOp:op label:op];
                }
            } else {
                NSString *msg = PBString(d[@"error"], @"Energiesteuerung in Desktop-Einstellungen aktivieren");
                [PBWidgetCardView postToast:msg isError:YES];
                s.waitingForLeaseCommit = NO;
            }
        });
    }];
}

- (void)commitPowerOp:(NSString *)op label:(NSString *)label {
    if (![self.pendingOp isEqualToString:op]) return;
    if (self.pendingLease.length == 0) {
        // Arm reply is still in flight; commit as soon as it arrives
        self.waitingForLeaseCommit = YES;
        return;
    }

    NSString *lease = [self.pendingLease copy];
    NSInteger seq = self.armSeq;
    NSTimeInterval elapsed = [NSDate timeIntervalSinceReferenceDate] - self.armedAtTs;
    // Server strictly enforces >= 1500ms after arming; pad to 1.60s so clock/network jitter never rejects it
    NSTimeInterval waitSec = (elapsed < 1.60) ? (1.60 - elapsed) : 0.0;

    self.pendingLease = nil;
    self.waitingForLeaseCommit = NO;

    __weak typeof(self) weakSelf = self;
    void (^sendNow)(void) = ^{
        PBPowerControlsWidgetView *s = weakSelf;
        if (!s || s.armSeq != seq) return;
        NSString *runPath = [NSString stringWithFormat:@"/api/controls/command/power?id=%@&lease=%@",
                             PBPercentEncodeQueryValue(op),
                             PBPercentEncodeQueryValue(lease)];
        [s.client postJSON:runPath body:nil completion:^(NSInteger status, id json, NSError *err) {
            dispatch_async(dispatch_get_main_queue(), ^{
                NSDictionary *d = PBDict(json);
                BOOL ok = (status == 200) && PBBool(d[@"ok"], NO);
                if (ok) {
                    [PBWidgetCardView postToast:[NSString stringWithFormat:@"PC: %@ ausgeführt", label] isError:NO];
                } else {
                    NSString *msg = PBString(d[@"error"], @"Energiesteuerung fehlgeschlagen");
                    [PBWidgetCardView postToast:msg isError:YES];
                }
            });
        }];
    };

    if (waitSec > 0.01) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(waitSec * NSEC_PER_SEC)), dispatch_get_main_queue(), sendNow);
    } else {
        sendNow();
    }
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *ctrlState = PBDict([snapshot feedForKey:@"controls"]);
    NSDictionary *ctrlCfg = PBDict(snapshot.config[@"controls"]);
    BOOL allowed = (ctrlState[@"allowPower"] != nil)
        ? PBBool(ctrlState[@"allowPower"], NO)
        : PBBool(ctrlCfg[@"allowPower"], NO);
    self.allowPower = allowed;
    NSString *hint = allowed ? @"2 Sek. gedrückt halten" : @"Energiesteuerung in Desktop-Einstellungen aktivieren";
    self.sleepBtn.subtitle = hint;
    self.hibernateBtn.subtitle = hint;
    self.restartBtn.subtitle = hint;
    self.shutdownBtn.subtitle = hint;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    self.scrollView.frame = b;
    CGFloat w = b.size.width;
    NSMutableArray *list = [NSMutableArray arrayWithObject:self.sleepBtn];
    if (self.hibernateBtn) [list addObject:self.hibernateBtn];
    [list addObject:self.restartBtn];
    [list addObject:self.shutdownBtn];

    CGFloat gap = 8.0f;
    CGFloat btnH = MAX(56.0f, MIN(68.0f, (b.size.height - gap * (CGFloat)(list.count - 1)) / (CGFloat)list.count));
    CGFloat y = 0.0f;
    for (PBHoldButton *btn in list) {
        btn.frame = CGRectMake(0, y, w, btnH);
        y += btnH + gap;
    }
    self.scrollView.contentSize = CGSizeMake(w, MAX(b.size.height, y));
}

@end

#pragma mark - 3. PBControlDeckWidgetView (audio mixer, brightness, desktops, meeting, dev, spotify, radio, pads)

@interface PBControlDeckWidgetView : PBWidgetCardView <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIButton *primaryBtn;
@property (nonatomic, strong) UIButton *secondaryBtn;
@property (nonatomic, strong) UISlider *mainSlider;
@property (nonatomic, strong) UILabel *sliderLabel;
@property (nonatomic, copy) NSArray *rows;
@property (nonatomic, copy) NSString *sliderTargetId;
@property (nonatomic, copy) NSString *sliderKind;
@property (nonatomic, assign) BOOL dragging;
@end

@implementation PBControlDeckWidgetView

- (UIButton *)makeDeckBtn:(NSString *)title action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:self.theme.textColor forState:UIControlStateNormal];
    b.titleLabel.font = [PBTheme boldFontOfSize:13.5f];
    b.backgroundColor = self.theme.cardHighlightColor;
    b.layer.cornerRadius = 9.0f;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        [self setHeaderTitle:[self.widgetType stringByReplacingOccurrencesOfString:@"-" withString:@" "] color:theme.mutedColor];

        _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _tableView.backgroundColor = [UIColor clearColor];
        _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
        _tableView.dataSource = self;
        _tableView.delegate = self;
        _tableView.rowHeight = 36.0f;
        [self addSubview:_tableView];

        _emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _emptyLabel.textAlignment = NSTextAlignmentCenter;
        _emptyLabel.numberOfLines = 3;
        _emptyLabel.font = [PBTheme regularFontOfSize:12.5f];
        _emptyLabel.textColor = theme.dimColor;
        [self addSubview:_emptyLabel];

        _primaryBtn = [self makeDeckBtn:@"Action" action:@selector(onPrimary)];
        _secondaryBtn = [self makeDeckBtn:@"Alt" action:@selector(onSecondary)];
        [self addSubview:_primaryBtn];
        [self addSubview:_secondaryBtn];

        _sliderLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _sliderLabel.font = [PBTheme monoBoldFontOfSize:22.0f];
        _sliderLabel.textColor = theme.textColor;
        _sliderLabel.textAlignment = NSTextAlignmentCenter;
        [self addSubview:_sliderLabel];

        _mainSlider = [[UISlider alloc] initWithFrame:CGRectZero];
        _mainSlider.minimumValue = 0.0f;
        _mainSlider.maximumValue = 100.0f;
        _mainSlider.minimumTrackTintColor = theme.accentColor;
        [_mainSlider addTarget:self action:@selector(onSlideStart) forControlEvents:UIControlEventTouchDown];
        [_mainSlider addTarget:self action:@selector(onSlideChange) forControlEvents:UIControlEventValueChanged];
        [_mainSlider addTarget:self action:@selector(onSlideEnd) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [self addSubview:_mainSlider];
    }
    return self;
}

- (void)sendCommand:(NSString *)kind query:(NSString *)query {
    NSMutableString *path = [NSMutableString stringWithFormat:@"/api/controls/command/%@", PBPercentEncodeQueryValue(kind)];
    if (query.length > 0) [path appendFormat:@"?%@", query];
    [self.client postJSON:path body:nil completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSDictionary *d = PBDict(json);
            BOOL ok = (status == 200) && (d[@"ok"] == nil || PBBool(d[@"ok"], YES));
            if (ok) {
                [[NSNotificationCenter defaultCenter] postNotificationName:PBRefreshFeedNotification object:nil userInfo:@{ @"feed": @"controls" }];
            } else {
                [PBWidgetCardView postToast:PBString(d[@"error"], @"Steuerbefehl fehlgeschlagen") isError:YES];
            }
        });
    }];
}

- (void)sendSpotify:(NSString *)action query:(NSString *)query {
    NSMutableString *path = [NSMutableString stringWithFormat:@"/api/controls/spotify/action/%@", PBPercentEncodeQueryValue(action)];
    if (query.length > 0) [path appendFormat:@"?%@", query];
    [self.client postJSON:path body:nil completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (status == 200) {
                [[NSNotificationCenter defaultCenter] postNotificationName:PBRefreshFeedNotification object:nil userInfo:@{ @"feed": @"spotify" }];
            }
        });
    }];
}

- (BOOL)isTwoButtonMode {
    NSString *t = self.widgetType;
    return [t isEqualToString:@"panic-mute"] || [t isEqualToString:@"mics-camera-off"]
        || [t isEqualToString:@"push-to-talk"] || [t isEqualToString:@"desktops"]
        || [t isEqualToString:@"system-keys"] || [t isEqualToString:@"presentation"]
        || [t isEqualToString:@"media-modes"] || [t isEqualToString:@"audio-ducking"]
        || [t isEqualToString:@"power-controls"] || [t isEqualToString:@"meeting-status"]
        || [t isEqualToString:@"meeting-timer"];
}

- (BOOL)isSliderMode {
    NSString *t = self.widgetType;
    return [t isEqualToString:@"brightness"] || [t isEqualToString:@"microphone"];
}

- (void)onSlideStart { self.dragging = YES; }
- (void)onSlideChange { self.sliderLabel.text = [NSString stringWithFormat:@"%.0f%%", self.mainSlider.value]; }
- (void)onSlideEnd {
    self.dragging = NO;
    NSInteger val = (NSInteger)roundf(self.mainSlider.value);
    if (self.sliderKind.length > 0) {
        NSString *q = self.sliderTargetId.length > 0
            ? [NSString stringWithFormat:@"id=%@&value=%ld", PBPercentEncodeQueryValue(self.sliderTargetId), (long)val]
            : [NSString stringWithFormat:@"value=%ld", (long)val];
        [self sendCommand:self.sliderKind query:q];
    }
}

- (void)onPrimary {
    NSString *t = self.widgetType;
    if ([t isEqualToString:@"panic-mute"]) [self sendCommand:@"panic" query:nil];
    else if ([t isEqualToString:@"mics-camera-off"]) [self sendCommand:@"mics-camera-off" query:nil];
    else if ([t isEqualToString:@"push-to-talk"]) [self sendCommand:@"ptt" query:@"op=toggle"];
    else if ([t isEqualToString:@"desktops"]) [self sendCommand:@"desktop" query:@"value=-1"];
    else if ([t isEqualToString:@"system-keys"]) [self sendCommand:@"lock" query:nil];
    else if ([t isEqualToString:@"presentation"]) [self sendCommand:@"media" query:@"op=prev"];
    else if ([t isEqualToString:@"media-modes"]) [self sendSpotify:@"shuffle" query:nil];
    else if ([t isEqualToString:@"audio-ducking"]) [self sendCommand:@"duck" query:@"op=toggle"];
    else if ([t isEqualToString:@"power-controls"]) [self sendCommand:@"power-arm" query:@"op=sleep"];
    else if ([t isEqualToString:@"microphone"]) {
        if (self.sliderTargetId.length > 0) [self sendCommand:@"device" query:[NSString stringWithFormat:@"id=%@&op=mute", PBPercentEncodeQueryValue(self.sliderTargetId)]];
        else [self sendCommand:@"mics-camera-off" query:nil];
    } else if ([t isEqualToString:@"meeting-status"] || [t isEqualToString:@"meeting-timer"]) {
        [self sendCommand:@"mics-camera-off" query:nil];
    }
}

- (void)onSecondary {
    NSString *t = self.widgetType;
    if ([t isEqualToString:@"panic-mute"]) [self sendCommand:@"mics-on" query:nil];
    else if ([t isEqualToString:@"mics-camera-off"]) [self sendCommand:@"mics-on" query:nil];
    else if ([t isEqualToString:@"desktops"]) [self sendCommand:@"desktop" query:@"value=1"];
    else if ([t isEqualToString:@"system-keys"]) [self sendCommand:@"monitor-off" query:nil];
    else if ([t isEqualToString:@"presentation"]) [self sendCommand:@"media" query:@"op=next"];
    else if ([t isEqualToString:@"media-modes"]) [self sendSpotify:@"repeat" query:nil];
    else if ([t isEqualToString:@"power-controls"]) [self sendCommand:@"lock" query:nil];
    else if ([t isEqualToString:@"push-to-talk"]) [self sendCommand:@"mics-on" query:nil];
    else if ([t isEqualToString:@"audio-ducking"]) [self sendCommand:@"sound-stop" query:nil];
}

- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *ctrl = PBDict([snapshot feedForKey:@"controls"]);
    NSDictionary *audio = PBDict(ctrl[@"audio"]);
    NSDictionary *spotify = PBDict([snapshot feedForKey:@"spotify"]);
    NSString *t = self.widgetType;

    if ([self isTwoButtonMode]) {
        if ([t isEqualToString:@"panic-mute"]) {
            [self.primaryBtn setTitle:@"PANIC MUTE ALL" forState:UIControlStateNormal];
            self.primaryBtn.backgroundColor = [self.theme.errColor colorWithAlphaComponent:0.8f];
            [self.secondaryBtn setTitle:@"Unmute Mics" forState:UIControlStateNormal];
        } else if ([t isEqualToString:@"mics-camera-off"]) {
            [self.primaryBtn setTitle:@"Mics & Cam OFF" forState:UIControlStateNormal];
            self.primaryBtn.backgroundColor = [self.theme.errColor colorWithAlphaComponent:0.8f];
            [self.secondaryBtn setTitle:@"Mics ON" forState:UIControlStateNormal];
        } else if ([t isEqualToString:@"desktops"]) {
            [self.primaryBtn setTitle:@"◀ Prev Desktop" forState:UIControlStateNormal];
            [self.secondaryBtn setTitle:@"Next Desktop ▶" forState:UIControlStateNormal];
        } else if ([t isEqualToString:@"system-keys"]) {
            [self.primaryBtn setTitle:@"Lock PC" forState:UIControlStateNormal];
            [self.secondaryBtn setTitle:@"Screen Off" forState:UIControlStateNormal];
        } else if ([t isEqualToString:@"presentation"]) {
            [self.primaryBtn setTitle:@"◀ Prev Slide" forState:UIControlStateNormal];
            [self.secondaryBtn setTitle:@"Next Slide ▶" forState:UIControlStateNormal];
        } else if ([t isEqualToString:@"media-modes"]) {
            BOOL shuf = PBBool(spotify[@"shuffle"], NO);
            NSString *rep = PBString(spotify[@"repeat"], @"off");
            [self.primaryBtn setTitle:(shuf ? @"Shuffle: ON" : @"Shuffle: OFF") forState:UIControlStateNormal];
            self.primaryBtn.backgroundColor = shuf ? [self.theme.okColor colorWithAlphaComponent:0.45f] : self.theme.cardHighlightColor;
            [self.secondaryBtn setTitle:[NSString stringWithFormat:@"Repeat: %@", rep] forState:UIControlStateNormal];
        } else if ([t isEqualToString:@"audio-ducking"]) {
            BOOL duck = PBBool(ctrl[@"ducking"], NO);
            [self.primaryBtn setTitle:(duck ? @"Ducking: ON" : @"Audio Duck") forState:UIControlStateNormal];
            self.primaryBtn.backgroundColor = duck ? [self.theme.warnColor colorWithAlphaComponent:0.6f] : self.theme.cardHighlightColor;
            [self.secondaryBtn setTitle:@"Stop Sounds" forState:UIControlStateNormal];
        } else if ([t isEqualToString:@"power-controls"]) {
            [self.primaryBtn setTitle:@"Sleep PC" forState:UIControlStateNormal];
            [self.secondaryBtn setTitle:@"Lock PC" forState:UIControlStateNormal];
        } else if ([t isEqualToString:@"push-to-talk"]) {
            [self.primaryBtn setTitle:@"Toggle Mic / PTT" forState:UIControlStateNormal];
            [self.secondaryBtn setTitle:@"Mics ON" forState:UIControlStateNormal];
        } else {
            NSDictionary *priv = PBDict(snapshot.state[@"privacy"]);
            BOOL cam = PBBool(priv[@"camera"], NO), mic = PBBool(priv[@"mic"], NO);
            self.subHeaderLabel.text = (cam || mic) ? @"IN MEETING" : @"Idle";
            self.subHeaderLabel.textColor = (cam || mic) ? self.theme.errColor : self.theme.dimColor;
            [self.primaryBtn setTitle:(cam || mic ? @"Mute Mic & Cam" : @"Meeting Ready") forState:UIControlStateNormal];
            [self.secondaryBtn setTitle:@"Mics ON" forState:UIControlStateNormal];
        }
        [self setNeedsLayout];
        return;
    }

    if ([self isSliderMode]) {
        if ([t isEqualToString:@"brightness"]) {
            NSArray *mons = PBArray(ctrl[@"monitors"]);
            NSDictionary *m = PBDict(mons.firstObject);
            self.sliderKind = @"brightness";
            self.sliderTargetId = PBString(m[@"id"], @"");
            self.subHeaderLabel.text = PBString(m[@"name"], @"Display");
            NSNumber *br = PBNumber(m[@"brightness"]);
            if (!self.dragging && br) {
                self.mainSlider.value = br.floatValue;
                self.sliderLabel.text = [NSString stringWithFormat:@"%.0f%%", br.doubleValue];
            } else if (!br) {
                self.sliderLabel.text = @"--";
            }
            self.primaryBtn.hidden = YES;
        } else {
            // Microphone
            NSArray *devs = PBArray(audio[@"devices"]);
            NSDictionary *mic = nil;
            for (id dObj in devs) {
                NSDictionary *d = PBDict(dObj);
                if ([[PBString(d[@"flow"], @"") lowercaseString] isEqualToString:@"capture"] && PBBool(d[@"isDefault"], NO)) {
                    mic = d; break;
                }
            }
            if (!mic) {
                for (id dObj in devs) {
                    NSDictionary *d = PBDict(dObj);
                    if ([[PBString(d[@"flow"], @"") lowercaseString] isEqualToString:@"capture"]) { mic = d; break; }
                }
            }
            self.sliderKind = @"device";
            self.sliderTargetId = PBString(mic[@"id"], @"");
            self.subHeaderLabel.text = PBString(mic[@"name"], @"Microphone");
            BOOL muted = PBBool(mic[@"muted"], NO);
            if (!self.dragging) {
                float vol = (float)PBDouble(mic[@"volume"], 0.0);
                self.mainSlider.value = vol;
                self.sliderLabel.text = muted ? @"MUTED" : [NSString stringWithFormat:@"%.0f%%", vol];
            }
            self.primaryBtn.hidden = NO;
            [self.primaryBtn setTitle:(muted ? @"Unmute Mic" : @"Mute Mic") forState:UIControlStateNormal];
            self.primaryBtn.backgroundColor = muted ? [self.theme.errColor colorWithAlphaComponent:0.8f] : self.theme.cardHighlightColor;
        }
        [self setNeedsLayout];
        return;
    }

    // List / Action-Pad modes
    NSMutableArray *list = [NSMutableArray array];
    if ([t isEqualToString:@"audio-mixer"] || [t isEqualToString:@"app-volume"] || [t isEqualToString:@"audio-meter"]) {
        for (id sObj in PBArray(audio[@"sessions"])) {
            NSDictionary *s = PBDict(sObj);
            if (!s) continue;
            BOOL muted = PBBool(s[@"muted"], NO);
            [list addObject:@{
                @"title": PBString(s[@"name"], PBString(s[@"process"], @"App")),
                @"detail": muted ? @"MUTED (tap)" : [NSString stringWithFormat:@"%ld%% · tap mute", (long)PBInt(s[@"volume"], 0)],
                @"kind": @"session",
                @"id": PBString(s[@"id"], @""),
                @"op": @"mute",
                @"active": @(!muted)
            }];
        }
    } else if ([t isEqualToString:@"audio-outputs"] || [t isEqualToString:@"audio-inputs"] || [t isEqualToString:@"device-volume"]) {
        BOOL wantIn = [t isEqualToString:@"audio-inputs"];
        for (id dObj in PBArray(audio[@"devices"])) {
            NSDictionary *d = PBDict(dObj);
            NSString *flow = [PBString(d[@"flow"], @"") lowercaseString];
            if (wantIn && ![flow isEqualToString:@"capture"]) continue;
            if (!wantIn && [t isEqualToString:@"audio-outputs"] && ![flow isEqualToString:@"render"]) continue;
            BOOL isDef = PBBool(d[@"isDefault"], NO);
            [list addObject:@{
                @"title": isDef ? [@"✓ " stringByAppendingString:PBString(d[@"name"], @"Device")] : PBString(d[@"name"], @"Device"),
                @"detail": isDef ? [NSString stringWithFormat:@"Default · %ld%%", (long)PBInt(d[@"volume"], 0)] : @"Tap to select",
                @"kind": [t isEqualToString:@"device-volume"] ? @"device" : @"default",
                @"id": PBString(d[@"id"], @""),
                @"op": [t isEqualToString:@"device-volume"] ? @"mute" : @"",
                @"active": @(isDef)
            }];
        }
    } else if ([t isEqualToString:@"power-plans"]) {
        for (id pObj in PBArray(ctrl[@"powerPlans"])) {
            NSDictionary *p = PBDict(pObj);
            BOOL act = PBBool(p[@"active"], NO);
            [list addObject:@{
                @"title": act ? [@"✓ " stringByAppendingString:PBString(p[@"name"], @"Plan")] : PBString(p[@"name"], @"Plan"),
                @"detail": act ? @"Active" : @"Tap to activate",
                @"kind": @"power-plan",
                @"id": PBString(p[@"id"], @""),
                @"op": @"",
                @"active": @(act)
            }];
        }
    } else if ([t isEqualToString:@"audio-profiles"]) {
        for (id pObj in PBArray(ctrl[@"profiles"])) {
            NSDictionary *p = PBDict(pObj);
            [list addObject:@{
                @"title": PBString(p[@"label"], PBString(p[@"name"], @"Profile")),
                @"detail": @"Tap to apply",
                @"kind": @"profile",
                @"id": PBString(p[@"id"], @""),
                @"op": @"",
                @"active": @NO
            }];
        }
    } else if ([t isEqualToString:@"media-queue"] || [t isEqualToString:@"media-favorites"] || [t isEqualToString:@"spotify-library"] || [t isEqualToString:@"playlists"]) {
        NSArray *tracks = PBArray(spotify[@"queue"]) ?: PBArray(spotify[@"playlists"]) ?: @[];
        for (id trObj in tracks) {
            NSDictionary *tr = PBDict(trObj);
            [list addObject:@{
                @"title": PBString(tr[@"name"], PBString(tr[@"title"], @"Track")),
                @"detail": PBString(tr[@"artist"], PBString(tr[@"owner"], @"Spotify")),
                @"kind": @"spotify",
                @"id": PBString(tr[@"uri"], PBString(tr[@"id"], @"")),
                @"op": @"play",
                @"active": @NO
            }];
        }
    } else {
        // Generic Control Deck actions filtered by matching category/kind if possible
        NSArray *actions = PBArray(ctrl[@"actions"]) ?: @[];
        for (id aObj in actions) {
            NSDictionary *a = PBDict(aObj);
            if (!a) continue;
            NSString *ak = [PBString(a[@"kind"], @"") lowercaseString];
            BOOL match = YES;
            if ([t isEqualToString:@"radio"]) match = [ak isEqualToString:@"radio"];
            else if ([t isEqualToString:@"soundboard"]) match = [ak isEqualToString:@"sound"];
            else if ([t isEqualToString:@"task-runner"]) match = [ak isEqualToString:@"task"];
            else if ([t isEqualToString:@"dev-servers"]) match = [ak isEqualToString:@"server"];
            else if ([t isEqualToString:@"workflow-runner"]) match = [ak isEqualToString:@"workflow"];
            else if ([t isEqualToString:@"macro-pad"] || [t isEqualToString:@"hotkeys"]) match = [ak isEqualToString:@"macro"] || [ak isEqualToString:@"keys"] || [ak isEqualToString:@"shortcut"];
            else if ([t isEqualToString:@"snippets"]) match = [ak isEqualToString:@"snippet"] || [ak isEqualToString:@"text"];
            else if ([t isEqualToString:@"meeting-controls"] || [t isEqualToString:@"meeting-profile"]) match = [ak isEqualToString:@"meeting"];
            else if ([t isEqualToString:@"midi-pad"]) match = [ak isEqualToString:@"midi"];
            else if ([t isEqualToString:@"osc-pad"]) match = [ak isEqualToString:@"osc"];
            else if ([t isEqualToString:@"project-launcher"]) match = [ak isEqualToString:@"project"];
            if (!match) continue;
            BOOL running = PBBool(a[@"running"], PBBool(a[@"active"], NO));
            [list addObject:@{
                @"title": PBString(a[@"label"], PBString(a[@"name"], PBString(a[@"id"], @"Action"))),
                @"detail": running ? @"Running · tap" : (ak.length > 0 ? ak : @"Run"),
                @"kind": @"action",
                @"id": PBString(a[@"id"], @""),
                @"op": running ? @"stop" : @"",
                @"active": @(running)
            }];
        }
    }

    self.rows = list;
    self.emptyLabel.hidden = (list.count > 0);
    self.emptyLabel.text = ctrl ? @"No controls configured in PC Control Deck" : @"Loading Control Deck…";
    [self.tableView reloadData];
    [self setNeedsLayout];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.rows.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"PBDeckCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.font = [PBTheme mediumFontOfSize:13.0f];
        cell.detailTextLabel.font = [PBTheme monoFontOfSize:11.0f];
    }
    NSDictionary *r = self.rows[(NSUInteger)indexPath.row];
    BOOL active = PBBool(r[@"active"], NO);
    cell.textLabel.text = PBString(r[@"title"], @"");
    cell.textLabel.textColor = active ? self.theme.cpuColor : self.theme.textColor;
    cell.detailTextLabel.text = PBString(r[@"detail"], @"");
    cell.detailTextLabel.textColor = self.theme.mutedColor;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *r = self.rows[(NSUInteger)indexPath.row];
    NSString *kind = PBString(r[@"kind"], @"action");
    NSString *rid = PBString(r[@"id"], @"");
    NSString *op = PBString(r[@"op"], @"");
    if ([kind isEqualToString:@"spotify"]) {
        [self sendSpotify:@"play" query:[NSString stringWithFormat:@"id=%@", PBPercentEncodeQueryValue(rid)]];
        return;
    }
    NSMutableString *q = [NSMutableString stringWithFormat:@"id=%@", PBPercentEncodeQueryValue(rid)];
    if (op.length > 0) [q appendFormat:@"&op=%@", PBPercentEncodeQueryValue(op)];
    [self sendCommand:kind query:q];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    BOOL twoBtn = [self isTwoButtonMode];
    BOOL slider = [self isSliderMode];

    self.tableView.hidden = twoBtn || slider;
    self.emptyLabel.hidden = twoBtn || slider || (self.rows.count > 0);
    self.mainSlider.hidden = !slider;
    self.sliderLabel.hidden = !slider;
    self.primaryBtn.hidden = !(twoBtn || (slider && [self.widgetType isEqualToString:@"microphone"]));
    self.secondaryBtn.hidden = !twoBtn;

    if (twoBtn) {
        CGFloat gap = 8.0f;
        if (b.size.width > b.size.height * 1.3f) {
            CGFloat bw = (b.size.width - gap) * 0.5f;
            CGFloat bh = MIN(54.0f, b.size.height);
            CGFloat y = b.origin.y + (b.size.height - bh) * 0.5f;
            self.primaryBtn.frame = CGRectMake(b.origin.x, y, bw, bh);
            self.secondaryBtn.frame = CGRectMake(b.origin.x + bw + gap, y, bw, bh);
        } else {
            CGFloat bh = MIN(46.0f, (b.size.height - gap) * 0.5f);
            CGFloat y = b.origin.y + (b.size.height - (bh * 2.0f + gap)) * 0.5f;
            self.primaryBtn.frame = CGRectMake(b.origin.x, y, b.size.width, bh);
            self.secondaryBtn.frame = CGRectMake(b.origin.x, y + bh + gap, b.size.width, bh);
        }
    } else if (slider) {
        self.sliderLabel.frame = CGRectMake(b.origin.x, b.origin.y, b.size.width, 28.0f);
        self.mainSlider.frame = CGRectMake(b.origin.x, b.origin.y + 34.0f, b.size.width, 32.0f);
        if (!self.primaryBtn.hidden) {
            self.primaryBtn.frame = CGRectMake(b.origin.x, CGRectGetMaxY(b) - 34.0f, b.size.width, 34.0f);
        }
    } else {
        self.tableView.frame = b;
        self.emptyLabel.frame = b;
    }
}

@end

#pragma mark - 4. PBSpectrumWidgetView (CoreGraphics animated audio visualizer)

@interface PBSpectrumCanvas : UIView
@property (nonatomic, copy) NSArray *bands; // NSNumber* (0..1)
@property (nonatomic, strong) UIColor *barColor;
@property (nonatomic, strong) UIColor *peakColor;
@end

@implementation PBSpectrumCanvas
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) { self.backgroundColor = [UIColor clearColor]; self.opaque = NO; }
    return self;
}
- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx || self.bands.count == 0) return;
    NSUInteger n = self.bands.count;
    CGFloat gap = 3.0f;
    CGFloat bw = MAX(2.0f, (rect.size.width - gap * (CGFloat)(n - 1)) / (CGFloat)n);
    for (NSUInteger i = 0; i < n; i++) {
        CGFloat v = (CGFloat)MAX(0.04, MIN(1.0, PBDouble(self.bands[i], 0.0)));
        CGFloat bh = rect.size.height * v;
        CGFloat x = (CGFloat)i * (bw + gap);
        CGFloat y = rect.size.height - bh;
        UIColor *col = (v > 0.78f && self.peakColor) ? self.peakColor : (self.barColor ?: [UIColor cyanColor]);
        CGContextSetFillColorWithColor(ctx, col.CGColor);
        CGContextFillRect(ctx, CGRectMake(x, y, bw, bh));
    }
}
@end

@interface PBSpectrumWidgetView : PBWidgetCardView
@property (nonatomic, strong) PBSpectrumCanvas *canvas;
@property (nonatomic, strong) UILabel *idleLabel;
@end

@implementation PBSpectrumWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"SPECTRUM";
        _canvas = [[PBSpectrumCanvas alloc] initWithFrame:CGRectZero];
        _canvas.barColor = theme.cpuColor;
        _canvas.peakColor = theme.warnColor;
        [self addSubview:_canvas];

        _idleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _idleLabel.textAlignment = NSTextAlignmentCenter;
        _idleLabel.font = [PBTheme regularFontOfSize:12.0f];
        _idleLabel.textColor = theme.dimColor;
        _idleLabel.text = @"No PC audio playing";
        [self addSubview:_idleLabel];
    }
    return self;
}
- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *sp = PBDict([snapshot feedForKey:@"spectrum"]);
    NSArray *b = PBArray(sp[@"b"]);
    BOOL active = PBBool(sp[@"active"], NO) && b.count > 0;
    self.canvas.barColor = self.theme.accentColor;
    self.canvas.bands = active ? b : @[];
    self.idleLabel.hidden = active;
    [self.canvas setNeedsDisplay];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    self.canvas.frame = b;
    self.idleLabel.frame = b;
}
@end

#pragma mark - 5. PBLyricsWidgetView & PBMediaSeekWidgetView

@interface PBLyricsWidgetView : PBWidgetCardView
@property (nonatomic, strong) UITextView *textView;
@end

@implementation PBLyricsWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"LYRICS";
        _textView = [[UITextView alloc] initWithFrame:CGRectZero];
        _textView.editable = NO;
        _textView.selectable = NO;
        _textView.backgroundColor = [UIColor clearColor];
        _textView.font = [PBTheme regularFontOfSize:14.0f];
        _textView.textColor = theme.textColor;
        _textView.text = @"Waiting for lyrics…";
        [self addSubview:_textView];
    }
    return self;
}
- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *lyr = PBDict([snapshot feedForKey:@"lyrics"]);
    NSArray *lines = PBArray(lyr[@"lines"]);
    NSString *plain = PBString(lyr[@"plain"], @"");
    self.subHeaderLabel.text = PBString(lyr[@"title"], @"");
    if (lines.count > 0) {
        NSDictionary *m = PBDict(snapshot.media) ?: PBDict(snapshot.state[@"media"]);
        long long pos = PBLongLong(m[@"posMs"], 0);
        NSInteger activeIdx = 0;
        for (NSUInteger i = 0; i < lines.count; i++) {
            long long t = PBLongLong(PBDict(lines[i])[@"ms"], 0);
            if (t <= pos) activeIdx = (NSInteger)i;
        }
        NSMutableArray *out = [NSMutableArray array];
        NSInteger start = MAX(0, activeIdx - 2);
        NSInteger end = MIN((NSInteger)lines.count - 1, activeIdx + 8);
        for (NSInteger i = start; i <= end; i++) {
            NSString *txt = PBString(PBDict(lines[(NSUInteger)i])[@"text"], @"");
            [out addObject:(i == activeIdx ? [@"▶ " stringByAppendingString:txt] : txt)];
        }
        self.textView.text = [out componentsJoinedByString:@"\n"];
        self.textView.textColor = self.theme.textColor;
    } else if (plain.length > 0) {
        self.textView.text = plain;
        self.textView.textColor = self.theme.textColor;
    } else {
        self.textView.text = PBString(lyr[@"error"], @"No synced lyrics available");
        self.textView.textColor = self.theme.dimColor;
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.textView.frame = [self contentBounds];
}
@end

@interface PBMediaSeekWidgetView : PBWidgetCardView
@property (nonatomic, strong) UILabel *posLabel;
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, assign) long long durMs;
@property (nonatomic, assign) BOOL dragging;
@end

@implementation PBMediaSeekWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"SEEK";
        _posLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _posLabel.font = [PBTheme monoFontOfSize:13.0f];
        _posLabel.textColor = theme.mutedColor;
        _posLabel.textAlignment = NSTextAlignmentCenter;
        _posLabel.text = @"0:00 / 0:00";
        [self addSubview:_posLabel];

        _slider = [[UISlider alloc] initWithFrame:CGRectZero];
        _slider.minimumValue = 0.0f;
        _slider.maximumValue = 1.0f;
        _slider.minimumTrackTintColor = theme.accentColor;
        [_slider addTarget:self action:@selector(onStart) forControlEvents:UIControlEventTouchDown];
        [_slider addTarget:self action:@selector(onChange) forControlEvents:UIControlEventValueChanged];
        [_slider addTarget:self action:@selector(onEnd) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [self addSubview:_slider];
    }
    return self;
}
- (void)onStart { self.dragging = YES; }
- (void)onChange {
    long long target = (long long)(self.slider.value * (double)self.durMs);
    self.posLabel.text = [NSString stringWithFormat:@"%@ / %@", PBFormatDurationMs(target), PBFormatDurationMs(self.durMs)];
}
- (void)onEnd {
    self.dragging = NO;
    if (self.durMs <= 0) return;
    long long target = (long long)(self.slider.value * (double)self.durMs);
    [self.client postJSON:[NSString stringWithFormat:@"/api/media/seek?ms=%lld", target] body:nil completion:nil];
}
- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *m = PBDict(snapshot.media) ?: PBDict(snapshot.state[@"media"]);
    long long pos = PBLongLong(m[@"posMs"], 0);
    long long dur = PBLongLong(m[@"durMs"], 0);
    self.durMs = dur;
    self.subHeaderLabel.text = PBString(m[@"title"], @"");
    if (!self.dragging) {
        self.slider.value = (dur > 0) ? (float)MAX(0.0, MIN(1.0, (double)pos / (double)dur)) : 0.0f;
        self.posLabel.text = [NSString stringWithFormat:@"%@ / %@", PBFormatDurationMs(pos), PBFormatDurationMs(dur)];
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = [self contentBounds];
    self.posLabel.frame = CGRectMake(b.origin.x, b.origin.y, b.size.width, 20.0f);
    self.slider.frame = CGRectMake(b.origin.x, b.origin.y + 24.0f, b.size.width, MAX(28.0f, b.size.height - 24.0f));
}
@end

#pragma mark - 6. PBDockerWidgetView, PBHomeAssistantWidgetView, PBMqttWidgetView, PBClipboardWidgetView, PBSteamWidgetView

@interface PBDockerWidgetView : PBWidgetCardView <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, copy) NSArray *containers;
@end

@implementation PBDockerWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"DOCKER";
        self.headerLabel.textColor = theme.infoColor;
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
        _emptyLabel.font = [PBTheme regularFontOfSize:12.5f];
        _emptyLabel.textColor = theme.dimColor;
        _emptyLabel.text = @"No Docker containers";
        [self addSubview:_emptyLabel];
    }
    return self;
}
- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *dk = PBDict([snapshot feedForKey:@"docker"]);
    self.containers = PBArray(dk[@"containers"]) ?: @[];
    self.emptyLabel.hidden = (self.containers.count > 0);
    if (!self.emptyLabel.hidden) {
        self.emptyLabel.text = PBString(dk[@"error"], @"No Docker containers found");
    }
    self.subHeaderLabel.text = [NSString stringWithFormat:@"%lu total", (unsigned long)self.containers.count];
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return (NSInteger)self.containers.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"PBDockCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.font = [PBTheme mediumFontOfSize:13.0f];
        cell.detailTextLabel.font = [PBTheme monoFontOfSize:10.5f];
    }
    NSDictionary *c = PBDict(self.containers[(NSUInteger)indexPath.row]);
    BOOL up = [[PBString(c[@"state"], @"") lowercaseString] isEqualToString:@"running"];
    cell.textLabel.text = [NSString stringWithFormat:@"%@ %@", up ? @"●" : @"○", PBString(c[@"name"], @"Container")];
    cell.textLabel.textColor = up ? self.theme.okColor : self.theme.mutedColor;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@", PBString(c[@"status"], @""), up ? @"Tap to stop" : @"Tap to start"];
    cell.detailTextLabel.textColor = self.theme.dimColor;
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *c = PBDict(self.containers[(NSUInteger)indexPath.row]);
    NSString *cid = PBString(c[@"id"], @"");
    BOOL up = [[PBString(c[@"state"], @"") lowercaseString] isEqualToString:@"running"];
    if (cid.length == 0) return;
    NSString *action = up ? @"stop" : @"start";
    NSString *path = [NSString stringWithFormat:@"/api/docker/%@/%@", PBPercentEncodeQueryValue(cid), action];
    [self.client postJSON:path body:nil completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [PBWidgetCardView postToast:(status == 200 ? [NSString stringWithFormat:@"Docker %@: %@", action, PBString(c[@"name"], @"")] : @"Docker action failed") isError:(status != 200)];
            [[NSNotificationCenter defaultCenter] postNotificationName:PBRefreshFeedNotification object:nil userInfo:@{ @"feed": @"docker" }];
        });
    }];
}
- (void)layoutSubviews { [super layoutSubviews]; CGRect b = [self contentBounds]; self.tableView.frame = b; self.emptyLabel.frame = b; }
@end

@interface PBHomeAssistantWidgetView : PBWidgetCardView <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, copy) NSArray *entities;
@end

@implementation PBHomeAssistantWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"HOME ASSISTANT";
        self.headerLabel.textColor = theme.infoColor;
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
        _emptyLabel.numberOfLines = 2;
        _emptyLabel.font = [PBTheme regularFontOfSize:12.5f];
        _emptyLabel.textColor = theme.dimColor;
        _emptyLabel.text = @"Configure Home Assistant in PC Settings";
        [self addSubview:_emptyLabel];
    }
    return self;
}
- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    id ha = [snapshot feedForKey:@"ha"];
    NSArray *list = PBArray(ha) ?: PBArray(PBDict(ha)[@"entities"]) ?: PBArray(PBDict(ha)[@"states"]) ?: @[];
    self.entities = list;
    self.emptyLabel.hidden = (list.count > 0);
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return (NSInteger)self.entities.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"PBHaCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.font = [PBTheme mediumFontOfSize:13.0f];
        cell.detailTextLabel.font = [PBTheme monoBoldFontOfSize:12.0f];
    }
    NSDictionary *e = PBDict(self.entities[(NSUInteger)indexPath.row]);
    NSDictionary *attrs = PBDict(e[@"attributes"]);
    NSString *name = PBString(attrs[@"friendly_name"], PBString(e[@"name"], PBString(e[@"entity_id"], @"Entity")));
    NSString *st = PBString(e[@"state"], @"");
    NSString *unit = PBString(attrs[@"unit_of_measurement"], @"");
    BOOL isOn = [[st lowercaseString] isEqualToString:@"on"];
    cell.textLabel.text = name;
    cell.textLabel.textColor = self.theme.textColor;
    cell.detailTextLabel.text = unit.length > 0 ? [NSString stringWithFormat:@"%@ %@", st, unit] : [st uppercaseString];
    cell.detailTextLabel.textColor = isOn ? self.theme.warnColor : self.theme.mutedColor;
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *e = PBDict(self.entities[(NSUInteger)indexPath.row]);
    NSString *eid = PBString(e[@"entity_id"], PBString(e[@"id"], @""));
    if (eid.length == 0) return;
    [self.client postJSON:[NSString stringWithFormat:@"/api/ha/toggle/%@", PBPercentEncodeQueryValue(eid)] body:nil completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:PBRefreshFeedNotification object:nil userInfo:@{ @"feed": @"ha" }];
        });
    }];
}
- (void)layoutSubviews { [super layoutSubviews]; CGRect b = [self contentBounds]; self.tableView.frame = b; self.emptyLabel.frame = b; }
@end

@interface PBMqttWidgetView : PBWidgetCardView <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, copy) NSArray *actions;
@end

@implementation PBMqttWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"MQTT";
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
- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *mq = PBDict([snapshot feedForKey:@"mqtt"]);
    BOOL conn = PBBool(mq[@"connected"], NO);
    self.subHeaderLabel.text = conn ? @"Connected" : PBString(mq[@"error"], @"Offline");
    self.subHeaderLabel.textColor = conn ? self.theme.okColor : self.theme.warnColor;
    self.actions = PBArray(PBDict(snapshot.config[@"mqtt"])[@"actions"]) ?: @[];
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return (NSInteger)self.actions.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"PBMqttCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.font = [PBTheme mediumFontOfSize:13.0f];
        cell.detailTextLabel.font = [PBTheme monoFontOfSize:11.0f];
    }
    NSDictionary *a = PBDict(self.actions[(NSUInteger)indexPath.row]);
    cell.textLabel.text = PBString(a[@"name"], PBString(a[@"id"], @"MQTT"));
    cell.textLabel.textColor = self.theme.textColor;
    cell.detailTextLabel.text = @"Publish";
    cell.detailTextLabel.textColor = self.theme.accentColor;
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *a = PBDict(self.actions[(NSUInteger)indexPath.row]);
    NSString *aid = PBString(a[@"id"], @"");
    if (aid.length == 0) return;
    NSString *wref = [NSString stringWithFormat:@"%@/%@", self.pageId, self.widgetId];
    NSString *path = [NSString stringWithFormat:@"/api/mqtt/action/%@?widget=%@", PBPercentEncodeQueryValue(aid), PBPercentEncodeQueryValue(wref)];
    [self.client postJSON:path body:nil completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [PBWidgetCardView postToast:(status == 200 ? @"MQTT sent" : @"MQTT failed") isError:(status != 200)];
        });
    }];
}
- (void)layoutSubviews { [super layoutSubviews]; self.tableView.frame = [self contentBounds]; }
@end

@interface PBClipboardWidgetView : PBWidgetCardView <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, copy) NSArray *items;
@end

@implementation PBClipboardWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = @"CLIPBOARD";
        _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _tableView.backgroundColor = [UIColor clearColor];
        _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
        _tableView.dataSource = self;
        _tableView.delegate = self;
        _tableView.rowHeight = 36.0f;
        _tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
        [self addSubview:_tableView];
        _emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _emptyLabel.textAlignment = NSTextAlignmentCenter;
        _emptyLabel.font = [PBTheme regularFontOfSize:12.5f];
        _emptyLabel.textColor = theme.dimColor;
        _emptyLabel.text = @"Clipboard history empty";
        [self addSubview:_emptyLabel];
    }
    return self;
}
- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    NSDictionary *cb = PBDict([snapshot feedForKey:@"clipboard"]);
    self.items = PBArray(cb[@"items"]) ?: @[];
    self.emptyLabel.hidden = (self.items.count > 0);
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return (NSInteger)self.items.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"PBClipCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.font = [PBTheme monoFontOfSize:12.0f];
    }
    NSDictionary *it = PBDict(self.items[(NSUInteger)indexPath.row]);
    cell.textLabel.text = PBString(it[@"text"], PBString(it[@"preview"], @""));
    cell.textLabel.textColor = self.theme.textColor;
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *it = PBDict(self.items[(NSUInteger)indexPath.row]);
    NSString *txt = PBString(it[@"text"], @"");
    if (txt.length > 0) {
        [UIPasteboard generalPasteboard].string = txt;
        [PBWidgetCardView postToast:@"Copied to iPad clipboard" isError:NO];
    }
    NSInteger itemId = PBInt(it[@"id"], -1);
    if (itemId >= 0) {
        NSString *wref = [NSString stringWithFormat:@"%@/%@", self.pageId, self.widgetId];
        [self.client postJSON:[NSString stringWithFormat:@"/api/clipboard/%ld?widget=%@", (long)itemId, PBPercentEncodeQueryValue(wref)] body:nil completion:nil];
    }
}
- (void)layoutSubviews { [super layoutSubviews]; CGRect b = [self contentBounds]; self.tableView.frame = b; self.emptyLabel.frame = b; }
@end

@interface PBSteamWidgetView : PBWidgetCardView <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, copy) NSArray *rows;
@end

@implementation PBSteamWidgetView
- (instancetype)initWithSpec:(NSDictionary *)spec pageId:(NSString *)pageId theme:(PBTheme *)theme client:(PBAgentClient *)client {
    self = [super initWithSpec:spec pageId:pageId theme:theme client:client];
    if (self) {
        self.headerLabel.text = [self.widgetType isEqualToString:@"steam-library"] ? @"STEAM GAMES" : @"STEAM";
        self.headerLabel.textColor = theme.infoColor;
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
        _emptyLabel.font = [PBTheme regularFontOfSize:12.5f];
        _emptyLabel.textColor = theme.dimColor;
        _emptyLabel.text = @"Configure Steam in PC Settings";
        [self addSubview:_emptyLabel];
    }
    return self;
}
- (void)updateWithSnapshot:(PBPanelSnapshot *)snapshot {
    if ([self.widgetType isEqualToString:@"steam-library"]) {
        NSDictionary *lib = PBDict([snapshot feedForKey:@"steamLibrary"]);
        self.rows = PBArray(lib[@"games"]) ?: @[];
        self.subHeaderLabel.text = [NSString stringWithFormat:@"%lu games", (unsigned long)self.rows.count];
    } else {
        NSDictionary *st = PBDict([snapshot feedForKey:@"steam"]);
        NSDictionary *snap = PBDict(st[@"snapshot"]);
        if ([self.widgetType isEqualToString:@"steam-activity"]) {
            self.rows = PBArray(snap[@"activity"]) ?: @[];
        } else {
            self.rows = PBArray(snap[@"friends"]) ?: @[];
            self.subHeaderLabel.text = [NSString stringWithFormat:@"%ld online", (long)PBInt(snap[@"onlineCount"], 0)];
        }
    }
    self.emptyLabel.hidden = (self.rows.count > 0);
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return (NSInteger)self.rows.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"PBSteamCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.font = [PBTheme mediumFontOfSize:13.0f];
        cell.detailTextLabel.font = [PBTheme regularFontOfSize:11.0f];
    }
    NSDictionary *r = PBDict(self.rows[(NSUInteger)indexPath.row]);
    if ([self.widgetType isEqualToString:@"steam-library"]) {
        cell.textLabel.text = PBString(r[@"name"], @"Game");
        cell.textLabel.textColor = self.theme.textColor;
        cell.detailTextLabel.text = @"Tap to launch on PC";
        cell.detailTextLabel.textColor = self.theme.mutedColor;
    } else {
        NSString *game = PBString(r[@"game"], @"");
        cell.textLabel.text = PBString(r[@"name"], @"Friend");
        cell.textLabel.textColor = game.length > 0 ? self.theme.gpuColor : self.theme.infoColor;
        cell.detailTextLabel.text = game.length > 0 ? [@"Playing " stringByAppendingString:game] : PBString(r[@"kind"], @"Online");
        cell.detailTextLabel.textColor = self.theme.mutedColor;
    }
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (![self.widgetType isEqualToString:@"steam-library"]) return;
    NSDictionary *g = PBDict(self.rows[(NSUInteger)indexPath.row]);
    NSString *gid = PBString(g[@"id"], @"");
    if (gid.length == 0) return;
    NSString *wref = [NSString stringWithFormat:@"%@/%@", self.pageId, self.widgetId];
    NSString *path = [NSString stringWithFormat:@"/api/steam/launch?id=%@&widget=%@", PBPercentEncodeQueryValue(gid), PBPercentEncodeQueryValue(wref)];
    [self.client postJSON:path body:nil completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [PBWidgetCardView postToast:(status == 200 ? [@"Launching " stringByAppendingString:PBString(g[@"name"], @"game")] : @"Launch blocked in widget settings") isError:(status != 200)];
        });
    }];
}
- (void)layoutSubviews { [super layoutSubviews]; CGRect b = [self contentBounds]; self.tableView.frame = b; self.emptyLabel.frame = b; }
@end

#pragma mark - PBExtraWidgetFactory

@implementation PBExtraWidgetFactory

+ (PBWidgetCardView *)widgetViewForType:(NSString *)type
                                   spec:(NSDictionary *)spec
                                 pageId:(NSString *)pageId
                                  theme:(PBTheme *)theme
                                 client:(PBAgentClient *)client {
    if ([type isEqualToString:@"power-controls"]) {
        return [[PBPowerControlsWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"trackpad"]) {
        return [[PBTrackpadWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"obs"] || [type hasPrefix:@"obs-"]) {
        return [[PBObsWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"spectrum"]) {
        return [[PBSpectrumWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"lyrics"]) {
        return [[PBLyricsWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"media-seek"]) {
        return [[PBMediaSeekWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"docker"]) {
        return [[PBDockerWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"ha"] || [type isEqualToString:@"hadash"] || [type isEqualToString:@"ha-voice"]) {
        return [[PBHomeAssistantWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"mqtt"]) {
        return [[PBMqttWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"clipboard"]) {
        return [[PBClipboardWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    if ([type isEqualToString:@"steam"] || [type isEqualToString:@"steam-activity"] || [type isEqualToString:@"steam-library"]) {
        return [[PBSteamWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }

    static NSSet *deckTypes = nil;
    if (!deckTypes) {
        deckTypes = [NSSet setWithArray:@[
            @"audio-mixer", @"app-volume", @"device-volume", @"audio-outputs", @"audio-inputs",
            @"audio-profiles", @"audio-routing", @"audio-balance", @"audio-ducking", @"audio-meter",
            @"equalizer", @"external-mixer", @"microphone", @"mics-camera-off", @"panic-mute", @"push-to-talk",
            @"brightness", @"power-controls", @"power-plans", @"system-keys", @"desktops",
            @"window-layouts", @"display-profiles", @"hotkeys", @"macro-pad", @"script-pad",
            @"snippets", @"midi-pad", @"osc-pad", @"soundboard", @"presentation", @"focus-profile",
            @"meeting-controls", @"meeting-status", @"meeting-timer", @"meeting-profile",
            @"task-runner", @"dev-servers", @"services", @"project-launcher", @"workflow-runner",
            @"apps", @"app-console", @"radio", @"playlists", @"media-favorites", @"media-modes",
            @"media-queue", @"media-sources", @"media-sleep", @"spotify-library", @"plex-playlists", @"plex-queue"
        ]];
    }
    if ([deckTypes containsObject:type]) {
        return [[PBControlDeckWidgetView alloc] initWithSpec:spec pageId:pageId theme:theme client:client];
    }
    return nil;
}

@end
