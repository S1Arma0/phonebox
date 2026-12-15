#import "PBDashboardViewController.h"
#import "PBAgentClient.h"
#import "PBPairingStore.h"
#import "PBTheme.h"
#import "PBWidgetViews.h"
#import "PBApprovalOverlayView.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

@interface PBGridPageView : UIView
@property (nonatomic, copy) NSString *pageId;
@property (nonatomic, copy) NSString *pageTitle;
@property (nonatomic, strong) NSDictionary *pageSpec;
@property (nonatomic, strong) NSMutableArray *widgetViews; // PBWidgetCardView*
@property (nonatomic, strong) NSMutableArray *widgetSpecs; // NSDictionary*
@property (nonatomic, assign) BOOL tabletRows;
@end

@implementation PBGridPageView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _widgetViews = [NSMutableArray array];
        _widgetSpecs = [NSMutableArray array];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    if (w < 40.0f || h < 40.0f) return;

    CGFloat padL = 14.0f, padR = 14.0f, padT = 12.0f, padB = 26.0f;
    CGFloat gridW = w - padL - padR;
    CGFloat gridH = h - padT - padB;
    CGFloat gap = 8.0f;

    BOOL portrait = (h > w * 1.05f);
    NSInteger cols = 12;
    NSInteger rows = 6;

    if (!portrait && self.tabletRows && MIN(w, h) >= 600.0f) {
        double phoneAspect = 752.0 / 333.0;
        double aspect = (double)gridW / MAX(1.0, (double)gridH);
        if (aspect < phoneAspect * 0.92) {
            rows = (NSInteger)llround(6.0 * phoneAspect / aspect);
            if (rows < 6) rows = 6;
            if (rows > 18) rows = 18;
        }
    }

    if (portrait) {
        cols = self.tabletRows ? 12 : 6;
        // Pack widgets in reading order for upright orientation
        NSMutableArray *occ = [NSMutableArray array];
        NSMutableArray *placedRects = [NSMutableArray arrayWithCapacity:self.widgetSpecs.count];
        NSInteger maxRow = 12;

        for (NSUInteger i = 0; i < self.widgetSpecs.count; i++) {
            NSDictionary *spec = self.widgetSpecs[i];
            NSInteger ww = MAX(1, PBInt(spec[@"w"], 1));
            NSInteger hh = MAX(1, PBInt(spec[@"h"], 1));
            if (ww > cols) {
                hh = (NSInteger)ceil((double)(ww * hh) / (double)cols);
                ww = cols;
            }
            NSInteger placedX = 0, placedY = 0;
            BOOL found = NO;
            for (NSInteger r = 0; r < 60 && !found; r++) {
                for (NSInteger c = 0; c + ww <= cols && !found; c++) {
                    BOOL freeCell = YES;
                    for (NSInteger rr = r; rr < r + hh && freeCell; rr++) {
                        while ((NSInteger)occ.count <= rr) [occ addObject:[NSMutableSet set]];
                        NSSet *rowSet = occ[(NSUInteger)rr];
                        for (NSInteger cc = c; cc < c + ww; cc++) {
                            if ([rowSet containsObject:@(cc)]) { freeCell = NO; break; }
                        }
                    }
                    if (freeCell) {
                        for (NSInteger rr = r; rr < r + hh; rr++) {
                            while ((NSInteger)occ.count <= rr) [occ addObject:[NSMutableSet set]];
                            NSMutableSet *rowSet = occ[(NSUInteger)rr];
                            for (NSInteger cc = c; cc < c + ww; cc++) [rowSet addObject:@(cc)];
                        }
                        placedX = c; placedY = r;
                        if (r + hh > maxRow) maxRow = r + hh;
                        found = YES;
                    }
                }
            }
            [placedRects addObject:[NSValue valueWithCGRect:CGRectMake(placedX, placedY, ww, hh)]];
        }

        rows = MAX(12, maxRow);
        CGFloat cellW = (gridW - gap * (cols - 1)) / (CGFloat)cols;
        CGFloat cellH = (gridH - gap * (rows - 1)) / (CGFloat)rows;
        for (NSUInteger i = 0; i < self.widgetViews.count; i++) {
            PBWidgetCardView *card = self.widgetViews[i];
            CGRect r = [placedRects[i] CGRectValue];
            card.hidden = NO;
            card.frame = CGRectMake(padL + r.origin.x * (cellW + gap),
                                    padT + r.origin.y * (cellH + gap),
                                    r.size.width * cellW + (r.size.width - 1.0f) * gap,
                                    r.size.height * cellH + (r.size.height - 1.0f) * gap);
        }
        return;
    }

    // Standard Landscape Grid (12×6 or 12×tabletRows)
    CGFloat cellW = (gridW - gap * (cols - 1)) / (CGFloat)cols;
    CGFloat cellH = (gridH - gap * (rows - 1)) / (CGFloat)rows;

    for (NSUInteger i = 0; i < self.widgetViews.count; i++) {
        PBWidgetCardView *card = self.widgetViews[i];
        NSDictionary *spec = self.widgetSpecs[i];
        NSInteger x = PBInt(spec[@"x"], 0);
        NSInteger y = PBInt(spec[@"y"], 0);
        NSInteger ww = MAX(1, PBInt(spec[@"w"], 1));
        NSInteger hh = MAX(1, PBInt(spec[@"h"], 1));

        if (x < 0 || y < 0 || x >= cols || y >= rows) {
            card.hidden = YES;
            continue;
        }
        ww = MIN(ww, cols - x);
        hh = MIN(hh, rows - y);
        card.hidden = NO;
        card.frame = CGRectMake(padL + x * (cellW + gap),
                                padT + y * (cellH + gap),
                                ww * cellW + (ww - 1) * gap,
                                hh * cellH + (hh - 1) * gap);
    }
}

@end

@interface PBDashboardViewController () <UIScrollViewDelegate, PBUSBLinkDelegate, PBApprovalOverlayDelegate>
@property (nonatomic, strong) PBAgentClient *client;
@property (nonatomic, strong) PBTheme *theme;
@property (nonatomic, strong) PBPanelSnapshot *snapshot;

@property (nonatomic, strong) UIScrollView *pagerView;
@property (nonatomic, strong) UIPageControl *pageControl;
@property (nonatomic, strong) UILabel *pageTitleLabel;
@property (nonatomic, strong) UIButton *optionsButton;
@property (nonatomic, strong) UILabel *offlineBanner;
@property (nonatomic, strong) PBApprovalOverlayView *approvalOverlay;

// Night mode dim overlay
@property (nonatomic, strong) UIView *nightOverlay;
@property (nonatomic, strong) UILabel *nightClockLabel;
@property (nonatomic, strong) UILabel *nightDateLabel;
@property (nonatomic, assign) BOOL manualNightMode;
@property (nonatomic, assign) NSTimeInterval wakeUntilTs;

@property (nonatomic, strong) NSMutableArray *pageViews;   // PBGridPageView*
@property (nonatomic, strong) NSMutableArray *allWidgets;  // PBWidgetCardView*
@property (nonatomic, copy) NSString *loadedConfigVersion;
@property (nonatomic, copy) NSString *lastLayoutKey;

// Needed data flags (avoid polling unused endpoints -> saves CPU/RAM/battery)
@property (nonatomic, assign) BOOL needsMedia;
@property (nonatomic, assign) BOOL needsQuotas;
@property (nonatomic, assign) BOOL needsWork;
@property (nonatomic, assign) BOOL needsProcs;
@property (nonatomic, assign) BOOL needsPush;
@property (nonatomic, assign) BOOL needsDiscord;
@property (nonatomic, assign) BOOL needsDiscordChat;
@property (nonatomic, assign) BOOL needsWeather;

// Timers & in-flight guards
@property (nonatomic, strong) NSTimer *tickTimer;
@property (nonatomic, assign) NSInteger tickCounter;
@property (nonatomic, assign) NSInteger consecutiveStateFailures;
@property (nonatomic, assign) BOOL configInFlight;
@property (nonatomic, assign) BOOL stateInFlight;
@property (nonatomic, assign) BOOL mediaInFlight;
@property (nonatomic, assign) BOOL artInFlight;
@property (nonatomic, assign) BOOL quotasInFlight;
@property (nonatomic, assign) BOOL workInFlight;
@property (nonatomic, assign) BOOL procsInFlight;
@property (nonatomic, assign) BOOL pushInFlight;
@property (nonatomic, assign) BOOL discordInFlight;
@property (nonatomic, assign) BOOL discordChatInFlight;
@property (nonatomic, assign) BOOL approvalsInFlight;
@property (nonatomic, assign) BOOL weatherInFlight;
@property (nonatomic, assign) NSTimeInterval lastWeatherTs;
@end

@implementation PBDashboardViewController

- (instancetype)initWithComputer:(PBPairedComputer *)computer {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _theme = [PBTheme themeWithName:@"default" accentHex:nil];
        _snapshot = [[PBPanelSnapshot alloc] init];
        _pageViews = [NSMutableArray array];
        _allWidgets = [NSMutableArray array];
        if (computer) {
            _client = [[PBAgentClient alloc] initWithComputer:computer];
            _client.usbLink.delegate = self;
            _snapshot.hostName = computer.name;
        }
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_tickTimer invalidate];
    [_client invalidate];
}

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = self.theme.backgroundColor;

    _pagerView = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _pagerView.pagingEnabled = YES;
    _pagerView.showsHorizontalScrollIndicator = NO;
    _pagerView.showsVerticalScrollIndicator = NO;
    _pagerView.bounces = NO;
    _pagerView.delegate = self;
    [self.view addSubview:_pagerView];

    _pageControl = [[UIPageControl alloc] initWithFrame:CGRectZero];
    _pageControl.hidesForSinglePage = YES;
    _pageControl.pageIndicatorTintColor = [UIColor colorWithWhite:1.0f alpha:0.22f];
    _pageControl.currentPageIndicatorTintColor = self.theme.cpuColor;
    [_pageControl addTarget:self action:@selector(onPageControlChanged:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:_pageControl];

    _pageTitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _pageTitleLabel.font = [PBTheme mediumFontOfSize:11.0f];
    _pageTitleLabel.textColor = self.theme.dimColor;
    [self.view addSubview:_pageTitleLabel];

    _optionsButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_optionsButton setTitle:@"•••" forState:UIControlStateNormal];
    [_optionsButton setTitleColor:[UIColor colorWithWhite:1.0f alpha:0.60f] forState:UIControlStateNormal];
    _optionsButton.titleLabel.font = [PBTheme boldFontOfSize:14.0f];
    _optionsButton.backgroundColor = [UIColor colorWithWhite:0.0f alpha:0.35f];
    _optionsButton.layer.cornerRadius = 14.0f;
    [_optionsButton addTarget:self action:@selector(onOpenOptions:) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_optionsButton];

    _offlineBanner = [[UILabel alloc] initWithFrame:CGRectZero];
    _offlineBanner.text = @"PC nicht verbunden — warte auf Agent…";
    _offlineBanner.font = [PBTheme mediumFontOfSize:12.5f];
    _offlineBanner.textColor = [UIColor colorWithRed:254/255.0f green:202/255.0f blue:202/255.0f alpha:1.0f];
    _offlineBanner.backgroundColor = [UIColor colorWithRed:90/255.0f green:18/255.0f blue:18/255.0f alpha:0.92f];
    _offlineBanner.textAlignment = NSTextAlignmentCenter;
    _offlineBanner.layer.cornerRadius = 8.0f;
    _offlineBanner.clipsToBounds = YES;
    _offlineBanner.hidden = YES;
    [self.view addSubview:_offlineBanner];

    _approvalOverlay = [[PBApprovalOverlayView alloc] initWithFrame:CGRectZero];
    _approvalOverlay.delegate = self;
    [_approvalOverlay applyTheme:self.theme];
    [self.view addSubview:_approvalOverlay];

    // Night mode overlay
    _nightOverlay = [[UIView alloc] initWithFrame:CGRectZero];
    _nightOverlay.backgroundColor = [UIColor blackColor];
    _nightOverlay.hidden = YES;
    UITapGestureRecognizer *wakeTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onWakeFromNight)];
    [_nightOverlay addGestureRecognizer:wakeTap];

    _nightClockLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _nightClockLabel.font = [PBTheme monoBoldFontOfSize:96.0f];
    _nightClockLabel.textColor = [UIColor colorWithWhite:1.0f alpha:0.28f];
    _nightClockLabel.textAlignment = NSTextAlignmentCenter;
    [_nightOverlay addSubview:_nightClockLabel];

    _nightDateLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _nightDateLabel.font = [PBTheme regularFontOfSize:20.0f];
    _nightDateLabel.textColor = [UIColor colorWithWhite:1.0f alpha:0.18f];
    _nightDateLabel.textAlignment = NSTextAlignmentCenter;
    [_nightOverlay addSubview:_nightDateLabel];
    [self.view addSubview:_nightOverlay];

    [self buildFallbackLayout];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onDiscordActionCompleted)
                                                 name:@"PBDiscordDidActNotification"
                                               object:nil];
    [self.client startUSB];
    [self startPolling];
}

- (void)onDiscordActionCompleted {
    if (self.needsDiscord) {
        [self fetchDiscord];
    }
}

- (void)switchToComputer:(PBPairedComputer *)computer {
    [self stopPolling];
    [self.client invalidate];

    self.client = [[PBAgentClient alloc] initWithComputer:computer];
    self.client.usbLink.delegate = self;
    self.snapshot = [[PBPanelSnapshot alloc] init];
    self.snapshot.hostName = computer.name;
    self.loadedConfigVersion = nil;
    self.lastLayoutKey = nil;
    self.lastWeatherTs = 0;
    self.consecutiveStateFailures = 0;
    self.offlineBanner.hidden = YES;

    [self buildFallbackLayout];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onDiscordActionCompleted)
                                                 name:@"PBDiscordDidActNotification"
                                               object:nil];
    [self.client startUSB];
    [self startPolling];
}

- (void)onDiscordActionCompleted {
    if (self.needsDiscord) {
        [self fetchDiscord];
    }
}

- (void)applicationDidBecomeActive {
    self.consecutiveStateFailures = 0;
    [self.client startUSB];
    [self startPolling];
}

- (void)applicationWillResignActive {
    [self stopPolling];
    [self.client stopUSB];
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    // Free cached cover art & trim history on 512 MB RAM iPad mini 1
    self.snapshot.albumArt = nil;
    self.snapshot.albumArtId = -1;
    [self.snapshot.metricHistory removeAllObjects];
}

#pragma mark - Layout Construction

- (NSDictionary *)fallbackConfig {
    return @{
        @"display": @{ @"theme": @"default", @"showSeconds": @YES },
        @"pages": @[
            @{
                @"id": @"home",
                @"title": @"Home",
                @"enabled": @YES,
                @"widgets": @[
                    @{ @"id": @"clock", @"type": @"clock", @"x": @0, @"y": @0, @"w": @6, @"h": @4, @"options": @{ @"status": @YES, @"weather": @YES } },
                    @{ @"id": @"media", @"type": @"media", @"x": @6, @"y": @0, @"w": @6, @"h": @4 },
                    @{ @"id": @"cpu", @"type": @"stat", @"x": @0, @"y": @4, @"w": @3, @"h": @2, @"options": @{ @"metric": @"cpu" } },
                    @{ @"id": @"gpu", @"type": @"stat", @"x": @3, @"y": @4, @"w": @3, @"h": @2, @"options": @{ @"metric": @"gpu" } },
                    @{ @"id": @"ram", @"type": @"stat", @"x": @6, @"y": @4, @"w": @3, @"h": @2, @"options": @{ @"metric": @"ram" } },
                    @{ @"id": @"net", @"type": @"stat", @"x": @9, @"y": @4, @"w": @3, @"h": @2, @"options": @{ @"metric": @"net" } }
                ]
            }
        ]
    };
}

- (void)buildFallbackLayout {
    [self applyConfig:[self fallbackConfig] version:nil];
}

- (void)applyConfig:(NSDictionary *)cfg version:(NSString *)version {
    if (!cfg) return;
    self.snapshot.config = cfg;
    if (version) self.loadedConfigVersion = version;

    NSDictionary *display = PBDict(cfg[@"display"]);
    NSString *themeName = PBString(display[@"theme"], @"default");
    NSString *accent = PBString(display[@"accent"], nil);
    BOOL tabletRows = PBBool(display[@"tabletRows"], NO);

    self.theme = [PBTheme themeWithName:themeName accentHex:accent];
    self.view.backgroundColor = self.theme.backgroundColor;
    self.pageControl.currentPageIndicatorTintColor = self.theme.accentColor;
    [self.approvalOverlay applyTheme:self.theme];

    NSArray *rawPages = PBArray(cfg[@"pages"]) ?: @[];
    NSMutableArray *enabledPages = [NSMutableArray array];
    for (id item in rawPages) {
        NSDictionary *p = PBDict(item);
        if (!p) continue;
        if (!PBBool(p[@"enabled"], YES)) continue;
        if (PBArray(p[@"widgets"]).count == 0) continue;
        [enabledPages addObject:p];
    }
    if (enabledPages.count == 0) {
        enabledPages = [NSMutableArray arrayWithArray:PBArray([self fallbackConfig][@"pages"])];
    }

    NSData *keyData = [NSJSONSerialization dataWithJSONObject:@[ enabledPages, themeName, accent ?: @"", @(tabletRows) ] options:0 error:nil];
    NSString *newKey = keyData ? [[NSString alloc] initWithData:keyData encoding:NSUTF8StringEncoding] : @"";
    if ([newKey isEqualToString:self.lastLayoutKey]) {
        [self broadcastSnapshot];
        return;
    }
    self.lastLayoutKey = newKey;

    // Remember current page ID across config reloads
    NSString *prevPageId = nil;
    NSInteger curIdx = self.pageControl.currentPage;
    if (curIdx >= 0 && (NSUInteger)curIdx < self.pageViews.count) {
        prevPageId = ((PBGridPageView *)self.pageViews[(NSUInteger)curIdx]).pageId;
    }

    for (UIView *pv in self.pageViews) [pv removeFromSuperview];
    [self.pageViews removeAllObjects];
    [self.allWidgets removeAllObjects];

    self.needsMedia = NO;
    self.needsQuotas = NO;
    self.needsWork = NO;
    self.needsProcs = NO;
    self.needsPush = NO;
    self.needsDiscord = NO;
    self.needsDiscordChat = NO;
    self.needsWeather = NO;

    NSInteger targetIndex = 0;
    for (NSUInteger pi = 0; pi < enabledPages.count; pi++) {
        NSDictionary *p = enabledPages[pi];
        NSString *pId = PBString(p[@"id"], [NSString stringWithFormat:@"p%lu", (unsigned long)pi]);
        if (prevPageId && [pId isEqualToString:prevPageId]) targetIndex = (NSInteger)pi;

        PBGridPageView *pageView = [[PBGridPageView alloc] initWithFrame:CGRectZero];
        pageView.pageId = pId;
        pageView.pageTitle = PBString(p[@"title"], pId);
        pageView.pageSpec = p;
        pageView.tabletRows = tabletRows;

        for (id wObj in PBArray(p[@"widgets"])) {
            NSDictionary *w = PBDict(wObj);
            if (!w) continue;
            NSString *t = [PBString(w[@"type"], @"") lowercaseString];
            if ([t isEqualToString:@"media"] || [t isEqualToString:@"media-remote"]) self.needsMedia = YES;
            if ([t isEqualToString:@"quotas"] || [t isEqualToString:@"quotaring"]) self.needsQuotas = YES;
            if ([t isEqualToString:@"sessions"] || [t isEqualToString:@"github"]) self.needsWork = YES;
            if ([t isEqualToString:@"processes"] || [t isEqualToString:@"topprocs"]) self.needsProcs = YES;
            if ([t isEqualToString:@"push"] || [t isEqualToString:@"inbox"]) self.needsPush = YES;
            if ([t isEqualToString:@"discord"] || [t isEqualToString:@"discord-bar"] || [t isEqualToString:@"discord-controls"] || [t isEqualToString:@"discord-pings"] || [t isEqualToString:@"discord-chat"]) {
                self.needsDiscord = YES;
                if ([t isEqualToString:@"discord-chat"]) self.needsDiscordChat = YES;
            }
            if ([t isEqualToString:@"forecast"] || ([t isEqualToString:@"clock"] && PBBool(PBDict(w[@"options"])[@"weather"], YES))) {
                self.needsWeather = YES;
            }

            PBWidgetCardView *card = [PBWidgetCardView widgetViewForSpec:w pageId:pId theme:self.theme client:self.client];
            [pageView addSubview:card];
            [pageView.widgetViews addObject:card];
            [pageView.widgetSpecs addObject:w];
            [self.allWidgets addObject:card];
        }

        [self.pagerView addSubview:pageView];
        [self.pageViews addObject:pageView];
    }

    self.pageControl.numberOfPages = (NSInteger)self.pageViews.count;
    self.pageControl.currentPage = MIN(targetIndex, MAX(0, (NSInteger)self.pageViews.count - 1));
    [self updatePageTitle];
    [self viewDidLayoutSubviews];
    [self scrollToPage:self.pageControl.currentPage animated:NO];
    [self broadcastSnapshot];

    // Trigger immediate data fetches for newly needed feeds
    if (self.needsMedia) [self fetchMedia];
    if (self.needsQuotas) [self fetchQuotas];
    if (self.needsWork) [self fetchWork];
    if (self.needsProcs) [self fetchProcs];
    if (self.needsPush) [self fetchPush];
    if (self.needsDiscord) [self fetchDiscord];
    if (self.needsDiscordChat) [self fetchDiscordChat];
    if (self.needsWeather) [self fetchWeatherIfDue:YES];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;

    self.pagerView.frame = self.view.bounds;
    self.pagerView.contentSize = CGSizeMake(w * MAX(1, (NSInteger)self.pageViews.count), h);
    for (NSUInteger i = 0; i < self.pageViews.count; i++) {
        PBGridPageView *pv = self.pageViews[i];
        pv.frame = CGRectMake((CGFloat)i * w, 0, w, h);
    }

    [self scrollToPage:self.pageControl.currentPage animated:NO];

    self.pageControl.frame = CGRectMake(60.0f, h - 22.0f, w - 120.0f, 18.0f);
    self.pageTitleLabel.frame = CGRectMake(16.0f, h - 21.0f, 180.0f, 16.0f);
    self.optionsButton.frame = CGRectMake(w - 46.0f, 8.0f, 36.0f, 28.0f);
    self.offlineBanner.frame = CGRectMake((w - MIN(340.0f, w - 40.0f)) * 0.5f, 10.0f, MIN(340.0f, w - 40.0f), 28.0f);
    self.approvalOverlay.frame = self.view.bounds;

    self.nightOverlay.frame = self.view.bounds;
    self.nightClockLabel.frame = CGRectMake(20.0f, h * 0.34f, w - 40.0f, 110.0f);
    self.nightDateLabel.frame = CGRectMake(20.0f, h * 0.34f + 112.0f, w - 40.0f, 30.0f);
}

- (void)scrollToPage:(NSInteger)page animated:(BOOL)animated {
    if (page < 0 || (NSUInteger)page >= self.pageViews.count) return;
    CGFloat x = (CGFloat)page * self.pagerView.bounds.size.width;
    [self.pagerView setContentOffset:CGPointMake(x, 0) animated:animated];
}

- (void)onPageControlChanged:(UIPageControl *)sender {
    [self scrollToPage:sender.currentPage animated:YES];
    [self updatePageTitle];
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    [self syncCurrentPageFromScroll];
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if (!decelerate) [self syncCurrentPageFromScroll];
}

- (void)syncCurrentPageFromScroll {
    CGFloat w = self.pagerView.bounds.size.width;
    if (w <= 0) return;
    NSInteger page = (NSInteger)llround(self.pagerView.contentOffset.x / w);
    page = MAX(0, MIN((NSInteger)self.pageViews.count - 1, page));
    self.pageControl.currentPage = page;
    [self updatePageTitle];
}

- (void)updatePageTitle {
    NSInteger idx = self.pageControl.currentPage;
    if (idx >= 0 && (NSUInteger)idx < self.pageViews.count) {
        self.pageTitleLabel.text = ((PBGridPageView *)self.pageViews[(NSUInteger)idx]).pageTitle;
    } else {
        self.pageTitleLabel.text = @"";
    }
}

#pragma mark - Polling Engine (1-second heartbeat, adaptive endpoint rates)

- (void)startPolling {
    if (self.tickTimer) return;
    self.tickCounter = 0;
    self.tickTimer = [NSTimer scheduledTimerWithTimeInterval:1.0
                                                      target:self
                                                    selector:@selector(onTickSecond)
                                                    userInfo:nil
                                                     repeats:YES];
    [self fetchConfig];
    [self fetchState];
    [self fetchApprovals];
}

- (void)stopPolling {
    [self.tickTimer invalidate];
    self.tickTimer = nil;
}

- (void)onTickSecond {
    self.tickCounter += 1;

    for (PBWidgetCardView *w in self.allWidgets) {
        [w tickSecond];
    }
    [self.approvalOverlay tickSecond];
    [self updateNightOverlay];

    // 1 s: /api/state
    [self fetchState];

    // 2 s: /api/approvals & /api/discord
    if (self.tickCounter % 2 == 0) {
        [self fetchApprovals];
        if (self.needsDiscord) [self fetchDiscord];
    }
    // 4 s: /api/media
    if (self.needsMedia && (self.tickCounter % 4 == 0)) {
        [self fetchMedia];
    }
    // 5 s: /api/procs & /api/discord/chat
    if (self.tickCounter % 5 == 0) {
        if (self.needsProcs) [self fetchProcs];
        if (self.needsDiscordChat) [self fetchDiscordChat];
    }
    // 8 s: /api/work
    if (self.needsWork && (self.tickCounter % 8 == 0)) {
        [self fetchWork];
    }
    // 15 s: /api/push
    if (self.needsPush && (self.tickCounter % 15 == 0)) {
        [self fetchPush];
    }
    // 30 s: /api/quotas
    if (self.needsQuotas && (self.tickCounter % 30 == 0)) {
        [self fetchQuotas];
    }
    // 60 s: check weather refresh (every 10 min)
    if (self.needsWeather && (self.tickCounter % 60 == 0)) {
        [self fetchWeatherIfDue:NO];
    }
}

- (void)broadcastSnapshot {
    for (PBWidgetCardView *w in self.allWidgets) {
        [w updateWithSnapshot:self.snapshot];
    }
}

- (void)fetchConfig {
    if (self.configInFlight || !self.client) return;
    self.configInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [self.client getJSON:@"/api/config" completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDashboardViewController *s = weakSelf;
            if (!s) return;
            s.configInFlight = NO;
            NSDictionary *root = PBDict(json);
            NSDictionary *cfg = PBDict(root[@"config"]);
            if (status == 200 && cfg) {
                [s applyConfig:cfg version:PBString(root[@"version"], nil)];
            }
        });
    }];
}

- (void)fetchState {
    if (self.stateInFlight || !self.client) return;
    self.stateInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [self.client getJSON:@"/api/state" completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDashboardViewController *s = weakSelf;
            if (!s) return;
            s.stateInFlight = NO;
            NSDictionary *st = PBDict(json);
            if (status == 200 && st) {
                s.consecutiveStateFailures = 0;
                s.snapshot.online = YES;
                s.snapshot.viaUSB = s.client.isUsingUSB;
                s.snapshot.state = st;
                NSString *h = PBString(st[@"host"], nil);
                if (h.length > 0) s.snapshot.hostName = h;
                s.offlineBanner.hidden = YES;

                [s recordChartSamplesFromState:st];

                NSString *cfgVer = PBString(st[@"cfgVersion"], nil);
                if (cfgVer.length > 0 && ![cfgVer isEqualToString:s.loadedConfigVersion]) {
                    [s fetchConfig];
                }

                // Check album art change even from /api/state
                NSDictionary *m = PBDict(st[@"media"]);
                if (m) [s maybeFetchAlbumArtFromMedia:m];

                [s broadcastSnapshot];
            } else {
                s.consecutiveStateFailures += 1;
                if (s.consecutiveStateFailures >= 3) {
                    s.snapshot.online = NO;
                    s.offlineBanner.hidden = NO;
                    [s broadcastSnapshot];
                }
            }
        });
    }];
}

- (void)recordChartSamplesFromState:(NSDictionary *)st {
    NSDictionary *pc = PBDict(st[@"pc"]);
    NSDictionary *gpu = PBDict(pc[@"gpu"]);
    NSDictionary *ping = PBDict(st[@"ping"]);
    if (PBNumber(pc[@"cpu"])) [self.snapshot recordHistoryValue:PBDouble(pc[@"cpu"], 0) forKey:@"cpu"];
    if (PBNumber(pc[@"cpuTemp"])) [self.snapshot recordHistoryValue:PBDouble(pc[@"cpuTemp"], 0) forKey:@"cputemp"];
    if (PBNumber(gpu[@"util"])) [self.snapshot recordHistoryValue:PBDouble(gpu[@"util"], 0) forKey:@"gpu"];
    if (PBNumber(gpu[@"temp"])) [self.snapshot recordHistoryValue:PBDouble(gpu[@"temp"], 0) forKey:@"gputemp"];
    double ramU = PBDouble(pc[@"ramUsedGb"], -1), ramT = PBDouble(pc[@"ramTotalGb"], 0);
    if (ramU >= 0 && ramT > 0) [self.snapshot recordHistoryValue:(ramU / ramT) * 100.0 forKey:@"ram"];
    if (PBNumber(pc[@"netDownBps"])) [self.snapshot recordHistoryValue:PBDouble(pc[@"netDownBps"], 0) forKey:@"down"];
    if (PBNumber(pc[@"netUpBps"])) [self.snapshot recordHistoryValue:PBDouble(pc[@"netUpBps"], 0) forKey:@"up"];
    if (PBNumber(ping[@"ms"])) [self.snapshot recordHistoryValue:PBDouble(ping[@"ms"], 0) forKey:@"ping"];
}

- (void)fetchMedia {
    if (self.mediaInFlight || !self.client) return;
    self.mediaInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [self.client getJSON:@"/api/media" completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDashboardViewController *s = weakSelf;
            if (!s) return;
            s.mediaInFlight = NO;
            NSDictionary *root = PBDict(json);
            if (status == 200 && root) {
                NSDictionary *m = PBDict(root[@"media"]);
                s.snapshot.media = m;
                [s maybeFetchAlbumArtFromMedia:m];
                [s broadcastSnapshot];
            }
        });
    }];
}

- (void)maybeFetchAlbumArtFromMedia:(NSDictionary *)media {
    NSInteger artId = PBInt(media[@"artId"], 0);
    if (artId <= 0) {
        if (self.snapshot.albumArt != nil) {
            self.snapshot.albumArt = nil;
            self.snapshot.albumArtId = 0;
        }
        return;
    }
    if (artId == self.snapshot.albumArtId || self.artInFlight) return;
    self.artInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [self.client getData:@"/api/art" completion:^(NSInteger status, NSString *ct, NSData *data, NSError *err) {
        UIImage *scaled = nil;
        if (status == 200 && data.length > 0) {
            // Downscale album cover on background queue to max 256×256 px (crucial on 512 MB RAM!)
            UIImage *raw = [UIImage imageWithData:data];
            if (raw) {
                CGFloat maxDim = 256.0f;
                CGFloat rw = raw.size.width, rh = raw.size.height;
                if (rw > maxDim || rh > maxDim) {
                    CGFloat ratio = MIN(maxDim / MAX(1.0f, rw), maxDim / MAX(1.0f, rh));
                    CGSize sz = CGSizeMake(floorf(rw * ratio), floorf(rh * ratio));
                    UIGraphicsBeginImageContextWithOptions(sz, YES, 1.0f);
                    [raw drawInRect:CGRectMake(0, 0, sz.width, sz.height)];
                    scaled = UIGraphicsGetImageFromCurrentImageContext();
                    UIGraphicsEndImageContext();
                } else {
                    scaled = raw;
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDashboardViewController *s = weakSelf;
            if (!s) return;
            s.artInFlight = NO;
            if (scaled) {
                s.snapshot.albumArt = scaled;
                s.snapshot.albumArtId = artId;
                [s broadcastSnapshot];
            }
        });
    }];
}

- (void)fetchQuotas {
    if (self.quotasInFlight || !self.client) return;
    self.quotasInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [self.client getJSON:@"/api/quotas" completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDashboardViewController *s = weakSelf;
            if (!s) return;
            s.quotasInFlight = NO;
            if (status == 200 && PBDict(json)) {
                s.snapshot.quotas = PBDict(json);
                [s broadcastSnapshot];
            }
        });
    }];
}

- (void)fetchWork {
    if (self.workInFlight || !self.client) return;
    self.workInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [self.client getJSON:@"/api/work" completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDashboardViewController *s = weakSelf;
            if (!s) return;
            s.workInFlight = NO;
            if (status == 200 && PBDict(json)) {
                s.snapshot.work = PBDict(json);
                [s broadcastSnapshot];
            }
        });
    }];
}

- (void)fetchProcs {
    if (self.procsInFlight || !self.client) return;
    self.procsInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [self.client getJSON:@"/api/procs?top=25" completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDashboardViewController *s = weakSelf;
            if (!s) return;
            s.procsInFlight = NO;
            if (status == 200 && PBDict(json)) {
                s.snapshot.procs = PBDict(json);
                [s broadcastSnapshot];
            }
        });
    }];
}

- (void)fetchPush {
    if (self.pushInFlight || !self.client) return;
    self.pushInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [self.client getJSON:@"/api/push" completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDashboardViewController *s = weakSelf;
            if (!s) return;
            s.pushInFlight = NO;
            if (status == 200 && PBDict(json)) {
                s.snapshot.pushData = PBDict(json);
                [s broadcastSnapshot];
            }
        });
    }];
}

- (void)fetchDiscord {
    if (self.discordInFlight || !self.client) return;
    self.discordInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [self.client getJSON:@"/api/discord" completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDashboardViewController *s = weakSelf;
            if (!s) return;
            s.discordInFlight = NO;
            if (status == 200 && PBDict(json)) {
                s.snapshot.discord = PBDict(json);
                [s broadcastSnapshot];
            }
        });
    }];
}

- (void)fetchDiscordChat {
    if (self.discordChatInFlight || !self.client) return;
    self.discordChatInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [self.client getJSON:@"/api/discord/chat" completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDashboardViewController *s = weakSelf;
            if (!s) return;
            s.discordChatInFlight = NO;
            if (status == 200 && PBDict(json)) {
                s.snapshot.discordChat = PBDict(json);
                [s broadcastSnapshot];
            }
        });
    }];
}

- (void)fetchApprovals {
    if (self.approvalsInFlight || !self.client) return;
    self.approvalsInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [self.client getJSON:@"/api/approvals" completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDashboardViewController *s = weakSelf;
            if (!s) return;
            s.approvalsInFlight = NO;
            NSDictionary *root = PBDict(json);
            if (status == 200 && root) {
                [s.approvalOverlay updateWithItems:PBArray(root[@"items"]) ?: @[]
                                        agentNowMs:PBLongLong(root[@"now"], 0)];
            }
        });
    }];
}

/// Fetches Open-Meteo weather THROUGH the PhoneBox Desktop Agent's /api/proxy so iOS 8.4.1
/// never fails due to missing 2026 Root CAs (e.g. Let's Encrypt ISRG Root X1)!
- (void)fetchWeatherIfDue:(BOOL)force {
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (!force && (now - self.lastWeatherTs) < 600.0) return;
    if (self.weatherInFlight || !self.client) return;

    NSDictionary *wCfg = PBDict(self.snapshot.config[@"weather"]);
    double lat = PBDouble(wCfg[@"lat"], 52.52);
    double lon = PBDouble(wCfg[@"lon"], 13.405);
    NSString *unit = [PBString(wCfg[@"unit"], @"celsius") isEqualToString:@"fahrenheit"] ? @"fahrenheit" : @"celsius";

    NSString *target = [NSString stringWithFormat:
        @"https://api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f&current=temperature_2m,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min&temperature_unit=%@&timezone=auto&forecast_days=5",
        lat, lon, unit];
    NSString *proxyPath = [NSString stringWithFormat:@"/api/proxy?url=%@", PBPercentEncodeQueryValue(target)];

    self.weatherInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [self.client getJSON:proxyPath completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDashboardViewController *s = weakSelf;
            if (!s) return;
            s.weatherInFlight = NO;
            if (status == 200 && PBDict(json)) {
                s.lastWeatherTs = [NSDate timeIntervalSinceReferenceDate];
                s.snapshot.weather = PBDict(json);
                [s broadcastSnapshot];
            }
        });
    }];
}

#pragma mark - Approval Overlay & USB Delegate

- (void)approvalOverlay:(PBApprovalOverlayView *)overlay
          decidedItemID:(NSString *)itemID
               decision:(NSString *)decision
                  value:(NSString *)value {
    NSMutableString *path = [NSMutableString stringWithFormat:@"/api/approvals/%@?decision=%@",
                             PBPercentEncodeQueryValue(itemID),
                             PBPercentEncodeQueryValue(decision)];
    if (value.length > 0) {
        [path appendFormat:@"&value=%@", PBPercentEncodeQueryValue(value)];
    }
    [self.client postJSON:path body:nil completion:nil];
}

- (void)usbLink:(PBUSBLink *)link didChangeConnected:(BOOL)connected {
    self.snapshot.viaUSB = connected;
    [self broadcastSnapshot];
}

#pragma mark - Night Mode

- (BOOL)isWithinNightSchedule {
    NSDictionary *n = PBDict(self.snapshot.config[@"night"]);
    if (!PBBool(n[@"enabled"], NO)) return NO;
    NSString *startStr = PBString(n[@"start"], @"00:30");
    NSString *endStr = PBString(n[@"end"], @"07:30");
    NSArray *sp = [startStr componentsSeparatedByString:@":"];
    NSArray *ep = [endStr componentsSeparatedByString:@":"];
    if (sp.count != 2 || ep.count != 2) return NO;

    NSInteger startMin = [sp[0] integerValue] * 60 + [sp[1] integerValue];
    NSInteger endMin = [ep[0] integerValue] * 60 + [ep[1] integerValue];
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDateComponents *c = [cal components:(NSCalendarUnitHour | NSCalendarUnitMinute) fromDate:[NSDate date]];
    NSInteger nowMin = c.hour * 60 + c.minute;

    if (startMin < endMin) return (nowMin >= startMin && nowMin < endMin);
    return (nowMin >= startMin || nowMin < endMin);
}

- (void)updateNightOverlay {
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    BOOL shouldShow = (self.manualNightMode || [self isWithinNightSchedule]) && (now >= self.wakeUntilTs) && self.approvalOverlay.hidden;
    self.nightOverlay.hidden = !shouldShow;
    if (shouldShow) {
        static NSDateFormatter *tFmt = nil;
        static NSDateFormatter *dFmt = nil;
        if (!tFmt) {
            tFmt = [[NSDateFormatter alloc] init];
            tFmt.dateFormat = @"HH:mm";
            dFmt = [[NSDateFormatter alloc] init];
            dFmt.dateFormat = @"EEEE, d. MMMM";
        }
        NSDate *d = [NSDate date];
        self.nightClockLabel.text = [tFmt stringFromDate:d];
        self.nightDateLabel.text = [dFmt stringFromDate:d];
    }
}

- (void)onWakeFromNight {
    self.manualNightMode = NO;
    self.wakeUntilTs = [NSDate timeIntervalSinceReferenceDate] + 30.0;
    self.nightOverlay.hidden = YES;
}

#pragma mark - Options Menu (iPad-safe Popover!)

- (void)onOpenOptions:(UIButton *)sender {
    PBPairedComputer *cur = self.client.computer;
    NSString *transport = self.client.usbLink.isConnected ? @"USB-Kabel aktiv" : (self.snapshot.online ? @"WLAN / Tailscale aktiv" : @"Offline");
    NSString *msg = [NSString stringWithFormat:@"%@\nPrüfcode: %@ · %@",
                     cur.name ?: @"Unbekannt",
                     cur.checkCode ?: @"-",
                     transport];

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"PhoneBox Legacy"
                                                                   message:msg
                                                            preferredStyle:UIAlertControllerStyleActionSheet];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Layout & Daten neu laden" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        self.loadedConfigVersion = nil;
        self.lastLayoutKey = nil;
        [self fetchConfig];
        [self fetchState];
        [self fetchWeatherIfDue:YES];
    }]];

    NSString *nightTitle = self.manualNightMode ? @"Nachtmodus beenden" : @"Nachtmodus aktivieren";
    [sheet addAction:[UIAlertAction actionWithTitle:nightTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        self.manualNightMode = !self.manualNightMode;
        self.wakeUntilTs = 0;
        [self updateNightOverlay];
    }]];

    // Switch between other paired PCs
    NSArray *allPcs = [PBPairingStore sharedStore].computers;
    for (PBPairedComputer *pc in allPcs) {
        if ([pc.identifier isEqualToString:cur.identifier]) continue;
        NSString *label = [NSString stringWithFormat:@"Wechseln zu: %@", pc.name];
        [sheet addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [[PBPairingStore sharedStore] selectComputerWithID:pc.identifier];
            [self switchToComputer:pc];
            [self.delegate dashboardDidSwitchToComputer:pc];
        }]];
    }

    [sheet addAction:[UIAlertAction actionWithTitle:@"Weiteren PC koppeln…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self.delegate dashboardDidRequestPairing:self allowsCancel:YES];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Diesen PC vergessen" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [[PBPairingStore sharedStore] removeComputerWithID:cur.identifier];
        PBPairedComputer *next = [PBPairingStore sharedStore].activeComputer;
        if (next) {
            [self switchToComputer:next];
        } else {
            [self stopPolling];
            [self.client invalidate];
            [self.delegate dashboardDidForgetLastComputer:self];
        }
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Schließen" style:UIAlertActionStyleCancel handler:nil]];

    // CRITICAL on iPad (iOS 8+): Popover anchor prevents NSGenericException crash!
    UIPopoverPresentationController *pop = sheet.popoverPresentationController;
    if (pop) {
        pop.sourceView = sender;
        pop.sourceRect = sender.bounds;
        pop.permittedArrowDirections = UIPopoverArrowDirectionUp;
    }

    [self presentViewController:sheet animated:YES completion:nil];
}

@end
