#import "PBDashboardViewController.h"
#import "PBAgentClient.h"
#import "PBPairingStore.h"
#import "PBTheme.h"
#import "PBWidgetViews.h"
#import "PBApprovalOverlayView.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

/// Subtle OLED atmospheric radial sheen drawn once behind the Bento grid (#08080A + faint soft glows).
@interface PBOledGlowView : UIView
@property (nonatomic, strong) UIColor *baseColor;
@end

@implementation PBOledGlowView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.opaque = YES;
        self.userInteractionEnabled = NO;
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}
- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;
    UIColor *bg = self.baseColor ?: [UIColor colorWithRed:8/255.0f green:8/255.0f blue:10/255.0f alpha:1.0f];
    CGContextSetFillColorWithColor(ctx, bg.CGColor);
    CGContextFillRect(ctx, rect);

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat locs[2] = { 0.0f, 1.0f };

    // Very subtle warm/rose-indigo atmospheric glow upper-right (matching OLED screenshots)
    CGFloat comps1[8] = { 0.45f, 0.25f, 0.36f, 0.09f,  0.03f, 0.03f, 0.04f, 0.0f };
    CGGradientRef g1 = CGGradientCreateWithColorComponents(cs, comps1, locs, 2);
    CGPoint c1 = CGPointMake(rect.size.width * 0.72f, rect.size.height * 0.22f);
    CGContextDrawRadialGradient(ctx, g1, c1, 0, c1, MAX(rect.size.width, rect.size.height) * 0.58f, 0);
    CGGradientRelease(g1);

    // Subtle cool cyan/indigo sheen lower-left
    CGFloat comps2[8] = { 0.14f, 0.36f, 0.52f, 0.06f,  0.03f, 0.03f, 0.04f, 0.0f };
    CGGradientRef g2 = CGGradientCreateWithColorComponents(cs, comps2, locs, 2);
    CGPoint c2 = CGPointMake(rect.size.width * 0.16f, rect.size.height * 0.84f);
    CGContextDrawRadialGradient(ctx, g2, c2, 0, c2, MAX(rect.size.width, rect.size.height) * 0.45f, 0);
    CGGradientRelease(g2);

    CGColorSpaceRelease(cs);
}
@end

/// Minimalist OLED Bento pagination bar: dim dots, active white pill with soft #2EE59D mint glow, grid & menu buttons.
@interface PBOledPaginationBar : UIView
@property (nonatomic, assign) NSInteger numberOfPages;
@property (nonatomic, assign) NSInteger currentPage;
@property (nonatomic, strong) UIColor *currentPageIndicatorTintColor;
@property (nonatomic, copy) void (^onSelectPage)(NSInteger index);
@property (nonatomic, copy) void (^onTapGrid)(void);
@property (nonatomic, copy) void (^onTapMenu)(UIButton *sender);
@property (nonatomic, strong) UIButton *gridButton;
@property (nonatomic, strong) UIButton *menuButton;
@end

@implementation PBOledPaginationBar

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        _currentPageIndicatorTintColor = [UIColor colorWithRed:46/255.0f green:229/255.0f blue:157/255.0f alpha:1.0f];

        _gridButton = [UIButton buttonWithType:UIButtonTypeCustom];
        [_gridButton setImage:[PBTheme vectorIcon:@"grid" size:12.0f color:[UIColor colorWithRed:142/255.0f green:142/255.0f blue:152/255.0f alpha:1.0f]] forState:UIControlStateNormal];
        [_gridButton addTarget:self action:@selector(handleGridTap) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_gridButton];

        _menuButton = [UIButton buttonWithType:UIButtonTypeCustom];
        [_menuButton setImage:[PBTheme vectorIcon:@"more" size:13.0f color:[UIColor colorWithRed:142/255.0f green:142/255.0f blue:152/255.0f alpha:1.0f]] forState:UIControlStateNormal];
        [_menuButton addTarget:self action:@selector(handleMenuTap:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_menuButton];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleBarTap:)];
        [self addGestureRecognizer:tap];
    }
    return self;
}

- (void)setNumberOfPages:(NSInteger)numberOfPages {
    if (_numberOfPages != numberOfPages) {
        _numberOfPages = numberOfPages;
        [self setNeedsLayout];
        [self setNeedsDisplay];
    }
}

- (void)setCurrentPage:(NSInteger)currentPage {
    if (_currentPage != currentPage) {
        _currentPage = currentPage;
        [self setNeedsDisplay];
    }
}

- (void)setCurrentPageIndicatorTintColor:(UIColor *)color {
    _currentPageIndicatorTintColor = color;
    [self setNeedsDisplay];
}

- (void)handleGridTap { if (self.onTapGrid) self.onTapGrid(); }
- (void)handleMenuTap:(UIButton *)sender { if (self.onTapMenu) self.onTapMenu(sender); }

- (CGFloat)dotsTotalWidth {
    NSInteger n = MAX(1, self.numberOfPages);
    CGFloat dotW = 5.0f, pillW = 16.0f, gap = 10.0f;
    return (n - 1) * dotW + pillW + MAX(0, n - 1) * gap;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    CGFloat dotsW = [self dotsTotalWidth];
    CGFloat rightEdge = (w + dotsW) * 0.5f + 10.0f;
    self.gridButton.frame = CGRectMake(rightEdge, (h - 24.0f) * 0.5f, 24.0f, 24.0f);
    self.menuButton.frame = CGRectMake(rightEdge + 22.0f, (h - 24.0f) * 0.5f, 24.0f, 24.0f);
}

- (void)handleBarTap:(UITapGestureRecognizer *)gr {
    if (self.numberOfPages <= 1) return;
    CGPoint pt = [gr locationInView:self];
    if (CGRectContainsPoint(self.gridButton.frame, pt) || CGRectContainsPoint(self.menuButton.frame, pt)) return;
    CGFloat dotsW = [self dotsTotalWidth];
    CGFloat x = (self.bounds.size.width - dotsW) * 0.5f;
    CGFloat gap = 10.0f;
    for (NSInteger i = 0; i < self.numberOfPages; i++) {
        CGFloat itemW = (i == self.currentPage) ? 16.0f : 5.0f;
        if (pt.x >= x - 6.0f && pt.x <= x + itemW + 6.0f) {
            if (self.onSelectPage) self.onSelectPage(i);
            return;
        }
        x += itemW + gap;
    }
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;
    NSInteger n = MAX(1, self.numberOfPages);
    CGFloat dotsW = [self dotsTotalWidth];
    CGFloat x = (rect.size.width - dotsW) * 0.5f;
    CGFloat cy = rect.size.height * 0.5f;
    CGFloat gap = 10.0f;
    UIColor *glow = self.currentPageIndicatorTintColor ?: [UIColor colorWithRed:46/255.0f green:229/255.0f blue:157/255.0f alpha:1.0f];

    for (NSInteger i = 0; i < n; i++) {
        if (i == self.currentPage) {
            CGFloat pillW = 16.0f, pillH = 5.0f;
            CGPoint center = CGPointMake(x + pillW * 0.5f, cy);
            // Soft Mint #2EE59D glowing halo around active pill (matching OLED screenshots!)
            CGContextSetFillColorWithColor(ctx, [glow colorWithAlphaComponent:0.14f].CGColor);
            CGContextFillEllipseInRect(ctx, CGRectMake(center.x - 13.0f, center.y - 10.5f, 26.0f, 21.0f));
            CGContextSetStrokeColorWithColor(ctx, [glow colorWithAlphaComponent:0.42f].CGColor);
            CGContextSetLineWidth(ctx, 1.2f);
            CGContextStrokeEllipseInRect(ctx, CGRectMake(center.x - 12.0f, center.y - 9.5f, 24.0f, 19.0f));

            UIBezierPath *pill = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(x, cy - pillH * 0.5f, pillW, pillH) cornerRadius:pillH * 0.5f];
            [[UIColor colorWithRed:244/255.0f green:244/255.0f blue:246/255.0f alpha:1.0f] setFill];
            [pill fill];
            x += pillW + gap;
        } else {
            CGFloat d = 5.0f;
            CGContextSetFillColorWithColor(ctx, [UIColor colorWithRed:82/255.0f green:82/255.0f blue:94/255.0f alpha:0.95f].CGColor);
            CGContextFillEllipseInRect(ctx, CGRectMake(x, cy - d * 0.5f, d, d));
            x += d + gap;
        }
    }
}

@end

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
        self.backgroundColor = [UIColor clearColor];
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

    CGFloat padL = 14.0f, padR = 14.0f, padT = 14.0f, padB = 34.0f;
    CGFloat gridW = w - padL - padR;
    CGFloat gridH = h - padT - padB;
    CGFloat gap = 12.0f;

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

@interface PBDashboardViewController () <UIScrollViewDelegate, UIGestureRecognizerDelegate, PBUSBLinkDelegate, PBApprovalOverlayDelegate>
@property (nonatomic, strong) PBAgentClient *client;
@property (nonatomic, strong) PBTheme *theme;
@property (nonatomic, strong) PBPanelSnapshot *snapshot;

@property (nonatomic, strong) PBOledGlowView *glowBackground;
@property (nonatomic, strong) UIImageView *wallpaperView;
@property (nonatomic, strong) UIView *wallpaperShade;
@property (nonatomic, strong) UIScrollView *pagerView;
@property (nonatomic, strong) PBOledPaginationBar *pageControl;
@property (nonatomic, strong) UIButton *pageBadgeButton;
@property (nonatomic, strong) UILabel *offlineBanner;
@property (nonatomic, strong) UILabel *toastBanner;
@property (nonatomic, assign) NSInteger toastToken;
@property (nonatomic, strong) PBApprovalOverlayView *approvalOverlay;

// Page overview overlay
@property (nonatomic, strong) UIView *overviewOverlay;
@property (nonatomic, strong) UIScrollView *overviewScroll;
@property (nonatomic, strong) UILabel *overviewTitleLabel;
@property (nonatomic, strong) UIButton *overviewCloseBtn;

// Night mode dim overlay + brightness dimming
@property (nonatomic, strong) UIView *nightOverlay;
@property (nonatomic, strong) UILabel *nightClockLabel;
@property (nonatomic, strong) UILabel *nightDateLabel;
@property (nonatomic, assign) BOOL manualNightMode;
@property (nonatomic, assign) NSTimeInterval wakeUntilTs;
@property (nonatomic, assign) BOOL nightBrightnessDimmed;
@property (nonatomic, assign) CGFloat savedBrightness;

@property (nonatomic, strong) NSMutableArray *pageViews;   // PBGridPageView*
@property (nonatomic, strong) NSMutableArray *allWidgets;  // PBWidgetCardView*
@property (nonatomic, copy) NSString *loadedConfigVersion;
@property (nonatomic, copy) NSString *lastLayoutKey;
@property (nonatomic, copy) NSString *loadedWallpaperRev;
@property (nonatomic, copy) NSString *lastPushVersion;
@property (nonatomic, assign) long long lastEventSeq;
@property (nonatomic, assign) BOOL hasEventSeq;

// Core + dynamic on-demand feeds (only polls endpoints actually mounted on pages!)
@property (nonatomic, assign) BOOL needsMedia;
@property (nonatomic, assign) BOOL needsQuotas;
@property (nonatomic, assign) BOOL needsWork;
@property (nonatomic, assign) BOOL needsProcs;
@property (nonatomic, assign) BOOL needsPush;
@property (nonatomic, assign) BOOL needsDiscord;
@property (nonatomic, assign) BOOL needsDiscordChat;
@property (nonatomic, assign) BOOL needsWeather;
@property (nonatomic, strong) NSMutableSet *neededFeeds;
@property (nonatomic, strong) NSMutableSet *inFlightFeeds;
@property (nonatomic, strong) NSDictionary *feedPaths;

// Timers, UX automation, and in-flight guards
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
@property (nonatomic, assign) BOOL wallpaperInFlight;
@property (nonatomic, assign) BOOL publicFeedsInFlight;
@property (nonatomic, assign) BOOL failoverProbing;
@property (nonatomic, assign) NSTimeInterval lastWeatherTs;
@property (nonatomic, assign) NSTimeInterval lastPublicFeedsTs;
@property (nonatomic, assign) NSTimeInterval lastUserTouchTs;
@property (nonatomic, assign) NSTimeInterval lastAutoRotateTs;
@property (nonatomic, assign) NSTimeInterval lastFailoverTs;
@property (nonatomic, assign) NSTimeInterval lastUSBSeenTs;
@property (nonatomic, assign) BOOL usbTimeoutSleepActive;
@property (nonatomic, assign) NSInteger connectionGeneration;
@end

@implementation PBDashboardViewController

- (instancetype)initWithComputer:(PBPairedComputer *)computer {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _theme = [PBTheme themeWithName:@"default" accentHex:nil];
        _snapshot = [[PBPanelSnapshot alloc] init];
        _pageViews = [NSMutableArray array];
        _allWidgets = [NSMutableArray array];
        _neededFeeds = [NSMutableSet set];
        _inFlightFeeds = [NSMutableSet set];
        _feedPaths = @{
            @"obs": @"/api/obs",
            @"obsDeck": @"/api/controls/obs",
            @"controls": @"/api/controls/state",
            @"spotify": @"/api/controls/spotify/state",
            @"spotifyLibrary": @"/api/controls/spotify/library",
            @"spectrum": @"/api/spectrum",
            @"lyrics": @"/api/lyrics",
            @"docker": @"/api/docker",
            @"ha": @"/api/ha/states",
            @"mqtt": @"/api/mqtt/status",
            @"clipboard": @"/api/clipboard",
            @"steam": @"/api/steam",
            @"steamLibrary": @"/api/steam/library",
            @"calendar": @"/api/calendar",
            @"slack": @"/api/slack",
            @"mail": @"/api/mail",
            @"trello": @"/api/trello",
            @"gitea": @"/api/gitea",
            @"githubStars": @"/api/github-stars",
            @"websites": @"/api/websites",
            @"feeds": @"/api/feeds",
            @"stocks": @"/api/stocks",
            @"guba": @"/api/guba",
            @"jellyfin": @"/api/jellyfin",
            @"bambu": @"/api/bambu",
            @"klipper": @"/api/klipper",
            @"octoprint": @"/api/octoprint",
            @"batteries": @"/api/batteries",
            @"computerTime": @"/api/computer-time",
            @"llamaswap": @"/api/llamaswap"
        };
        _lastUserTouchTs = [NSDate timeIntervalSinceReferenceDate];
        _lastAutoRotateTs = _lastUserTouchTs;
        _lastUSBSeenTs = _lastUserTouchTs;
        if (computer) {
            _client = [[PBAgentClient alloc] initWithComputer:computer];
            _client.usbLink.delegate = self;
            _snapshot.hostName = computer.name;
        }
    }
    return self;
}

- (void)dealloc {
    [self restoreScreenBrightness];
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

    _glowBackground = [[PBOledGlowView alloc] initWithFrame:CGRectZero];
    _glowBackground.baseColor = self.theme.backgroundColor;
    [self.view addSubview:_glowBackground];

    _wallpaperView = [[UIImageView alloc] initWithFrame:CGRectZero];
    _wallpaperView.contentMode = UIViewContentModeScaleAspectFill;
    _wallpaperView.clipsToBounds = YES;
    _wallpaperView.hidden = YES;
    [self.view addSubview:_wallpaperView];

    _wallpaperShade = [[UIView alloc] initWithFrame:CGRectZero];
    _wallpaperShade.backgroundColor = [UIColor colorWithWhite:0.0f alpha:0.55f];
    _wallpaperShade.hidden = YES;
    [self.view addSubview:_wallpaperShade];

    _pagerView = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _pagerView.backgroundColor = [UIColor clearColor];
    _pagerView.pagingEnabled = YES;
    _pagerView.showsHorizontalScrollIndicator = NO;
    _pagerView.showsVerticalScrollIndicator = NO;
    _pagerView.bounces = NO;
    _pagerView.delegate = self;
    [self.view addSubview:_pagerView];

    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onLongPressOverview:)];
    lp.minimumPressDuration = 0.75;
    lp.cancelsTouchesInView = NO;
    lp.delegate = self;
    [_pagerView addGestureRecognizer:lp];

    __weak typeof(self) weakSelf = self;
    _pageControl = [[PBOledPaginationBar alloc] initWithFrame:CGRectZero];
    _pageControl.currentPageIndicatorTintColor = self.theme.cpuColor;
    _pageControl.onSelectPage = ^(NSInteger idx) {
        [weakSelf navigateToPageIndex:idx animated:YES];
    };
    _pageControl.onTapGrid = ^{
        [weakSelf openPageOverview];
    };
    _pageControl.onTapMenu = ^(UIButton *sender) {
        [weakSelf onOpenOptions:sender];
    };
    [self.view addSubview:_pageControl];

    _pageBadgeButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _pageBadgeButton.backgroundColor = self.theme.cardColor;
    _pageBadgeButton.layer.cornerRadius = 13.0f;
    _pageBadgeButton.layer.borderWidth = 1.0f;
    _pageBadgeButton.layer.borderColor = self.theme.borderColor.CGColor;
    _pageBadgeButton.titleLabel.font = [PBTheme mediumFontOfSize:11.5f];
    [_pageBadgeButton setTitleColor:self.theme.textColor forState:UIControlStateNormal];
    _pageBadgeButton.contentEdgeInsets = UIEdgeInsetsMake(0, 12.0f, 0, 12.0f);
    [_pageBadgeButton addTarget:self action:@selector(openPageOverview) forControlEvents:UIControlEventTouchUpInside];
    _pageBadgeButton.hidden = YES;
    [self.view addSubview:_pageBadgeButton];

    _offlineBanner = [[UILabel alloc] initWithFrame:CGRectZero];
    _offlineBanner.text = @"Offline · USB startet… (Tippen für Details)";
    _offlineBanner.font = [PBTheme mediumFontOfSize:11.5f];
    _offlineBanner.textColor = [UIColor colorWithRed:254/255.0f green:202/255.0f blue:202/255.0f alpha:1.0f];
    _offlineBanner.backgroundColor = [UIColor colorWithRed:90/255.0f green:18/255.0f blue:18/255.0f alpha:0.94f];
    _offlineBanner.textAlignment = NSTextAlignmentCenter;
    _offlineBanner.numberOfLines = 2;
    _offlineBanner.layer.cornerRadius = 10.0f;
    _offlineBanner.layer.borderWidth = 1.0f;
    _offlineBanner.layer.borderColor = [UIColor colorWithRed:248/255.0f green:113/255.0f blue:113/255.0f alpha:0.45f].CGColor;
    _offlineBanner.clipsToBounds = YES;
    _offlineBanner.userInteractionEnabled = YES;
    _offlineBanner.hidden = YES;
    UITapGestureRecognizer *offlineTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTapOfflineBanner:)];
    [_offlineBanner addGestureRecognizer:offlineTap];
    [self.view addSubview:_offlineBanner];

    _toastBanner = [[UILabel alloc] initWithFrame:CGRectZero];
    _toastBanner.font = [PBTheme mediumFontOfSize:13.0f];
    _toastBanner.textColor = [UIColor whiteColor];
    _toastBanner.backgroundColor = [UIColor colorWithRed:18/255.0f green:26/255.0f blue:42/255.0f alpha:0.95f];
    _toastBanner.textAlignment = NSTextAlignmentCenter;
    _toastBanner.numberOfLines = 2;
    _toastBanner.layer.cornerRadius = 10.0f;
    _toastBanner.layer.borderWidth = 1.0f;
    _toastBanner.layer.borderColor = [UIColor colorWithWhite:1.0f alpha:0.18f].CGColor;
    _toastBanner.clipsToBounds = YES;
    _toastBanner.hidden = YES;
    [self.view addSubview:_toastBanner];

    _approvalOverlay = [[PBApprovalOverlayView alloc] initWithFrame:CGRectZero];
    _approvalOverlay.delegate = self;
    [_approvalOverlay applyTheme:self.theme];
    [self.view addSubview:_approvalOverlay];

    // Page overview overlay
    _overviewOverlay = [[UIView alloc] initWithFrame:CGRectZero];
    _overviewOverlay.backgroundColor = [UIColor colorWithWhite:0.02f alpha:0.90f];
    _overviewOverlay.hidden = YES;
    _overviewTitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _overviewTitleLabel.text = @"Alle Seiten";
    _overviewTitleLabel.font = [PBTheme boldFontOfSize:20.0f];
    _overviewTitleLabel.textColor = [UIColor whiteColor];
    [_overviewOverlay addSubview:_overviewTitleLabel];

    _overviewCloseBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [_overviewCloseBtn setTitle:@"Schließen" forState:UIControlStateNormal];
    [_overviewCloseBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _overviewCloseBtn.titleLabel.font = [PBTheme boldFontOfSize:14.0f];
    _overviewCloseBtn.backgroundColor = [UIColor colorWithWhite:1.0f alpha:0.12f];
    _overviewCloseBtn.layer.cornerRadius = 8.0f;
    [_overviewCloseBtn addTarget:self action:@selector(closePageOverview) forControlEvents:UIControlEventTouchUpInside];
    [_overviewOverlay addSubview:_overviewCloseBtn];

    _overviewScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    [_overviewOverlay addSubview:_overviewScroll];
    [self.view addSubview:_overviewOverlay];

    // Night mode overlay
    _nightOverlay = [[UIView alloc] initWithFrame:CGRectZero];
    _nightOverlay.backgroundColor = [UIColor blackColor];
    _nightOverlay.hidden = YES;
    UITapGestureRecognizer *wakeTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onWakeFromNight)];
    [_nightOverlay addGestureRecognizer:wakeTap];

    _nightClockLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _nightClockLabel.font = [PBTheme ultraLightFontOfSize:104.0f];
    _nightClockLabel.textColor = [UIColor colorWithWhite:1.0f alpha:0.28f];
    _nightClockLabel.textAlignment = NSTextAlignmentCenter;
    [_nightOverlay addSubview:_nightClockLabel];

    _nightDateLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _nightDateLabel.font = [PBTheme regularFontOfSize:20.0f];
    _nightDateLabel.textColor = [UIColor colorWithWhite:1.0f alpha:0.18f];
    _nightDateLabel.textAlignment = NSTextAlignmentCenter;
    [_nightOverlay addSubview:_nightDateLabel];
    [self.view addSubview:_nightOverlay];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(onDiscordActionCompleted) name:PBDiscordDidActNotification object:nil];
    [nc addObserver:self selector:@selector(onRefreshFeedRequested:) name:PBRefreshFeedNotification object:nil];
    [nc addObserver:self selector:@selector(onToastRequested:) name:PBWidgetToastNotification object:nil];
    [nc addObserver:self selector:@selector(onNavigatePageRequested:) name:PBNavigateToPageNotification object:nil];
    [nc addObserver:self selector:@selector(onSwitchPCRequested:) name:PBSwitchPCNotification object:nil];
    [nc addObserver:self selector:@selector(onProcessKillRequested:) name:PBRequestProcessKillNotification object:nil];

    [self buildFallbackLayout];
    [self.client startUSB];
    [self startPolling];
}

#pragma mark - Widget Notifications & Actions

- (void)onDiscordActionCompleted {
    if (self.needsDiscord) [self fetchDiscord];
}

- (void)onRefreshFeedRequested:(NSNotification *)note {
    NSString *feed = PBString(note.userInfo[@"feed"], @"");
    if (feed.length == 0) return;
    if ([feed isEqualToString:@"media"]) {
        [self fetchMedia];
    } else if ([feed isEqualToString:@"procs"]) {
        [self fetchProcs];
    } else if ([feed isEqualToString:@"discordChat"]) {
        [self fetchDiscordChat];
    } else if ([feed isEqualToString:@"obs"]) {
        [self fetchFeedForKey:@"obs"];
        [self fetchFeedForKey:@"obsDeck"];
    } else if ([feed isEqualToString:@"spotify"]) {
        [self fetchFeedForKey:@"spotify"];
        if ([self.neededFeeds containsObject:@"spotifyLibrary"]) [self fetchFeedForKey:@"spotifyLibrary"];
    } else {
        [self fetchFeedForKey:feed];
    }
}

- (void)onToastRequested:(NSNotification *)note {
    NSString *text = PBString(note.userInfo[@"text"], @"");
    BOOL isErr = PBBool(note.userInfo[@"error"], NO);
    [self showToast:text isError:isErr];
}

- (void)showToast:(NSString *)text isError:(BOOL)isError {
    if (text.length == 0) return;
    self.toastToken += 1;
    NSInteger tok = self.toastToken;
    self.toastBanner.text = text;
    self.toastBanner.backgroundColor = isError
        ? [UIColor colorWithRed:125/255.0f green:24/255.0f blue:24/255.0f alpha:0.95f]
        : [UIColor colorWithRed:18/255.0f green:28/255.0f blue:46/255.0f alpha:0.95f];
    self.toastBanner.layer.borderColor = (isError ? self.theme.errColor : self.theme.accentColor).CGColor;
    self.toastBanner.hidden = NO;
    self.toastBanner.alpha = 1.0f;
    [self.view bringSubviewToFront:self.toastBanner];

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        PBDashboardViewController *s = weakSelf;
        if (!s || s.toastToken != tok) return;
        [UIView animateWithDuration:0.25 animations:^{
            s.toastBanner.alpha = 0.0f;
        } completion:^(BOOL finished) {
            if (s.toastToken == tok) s.toastBanner.hidden = YES;
        }];
    });
}

- (void)onNavigatePageRequested:(NSNotification *)note {
    self.lastUserTouchTs = [NSDate timeIntervalSinceReferenceDate];
    NSNumber *idxNum = PBNumber(note.userInfo[@"index"]);
    if (idxNum) {
        [self navigateToPageIndex:idxNum.integerValue animated:YES];
        return;
    }
    NSString *pid = PBString(note.userInfo[@"pageId"], @"");
    if (pid.length > 0) {
        [self navigateToPageIdentifier:pid animated:YES];
    }
}

- (void)navigateToPageIndex:(NSInteger)index animated:(BOOL)animated {
    if (self.pageViews.count == 0) return;
    NSInteger clamped = MAX(0, MIN((NSInteger)self.pageViews.count - 1, index));
    self.pageControl.currentPage = clamped;
    self.snapshot.currentPageIndex = clamped;
    [self scrollToPage:clamped animated:animated];
    [self updatePageTitle];
    [self broadcastSnapshot];
}

- (void)navigateToPageIdentifier:(NSString *)pageRef animated:(BOOL)animated {
    if (pageRef.length == 0 || self.pageViews.count == 0) return;
    for (NSUInteger i = 0; i < self.pageViews.count; i++) {
        PBGridPageView *pv = self.pageViews[i];
        if ([pv.pageId isEqualToString:pageRef] || [[pv.pageTitle lowercaseString] isEqualToString:[pageRef lowercaseString]]) {
            [self navigateToPageIndex:(NSInteger)i animated:animated];
            return;
        }
    }
    // 1-based numeric index fallback (used by /api/goto/2)
    NSInteger num = [pageRef integerValue];
    if (num >= 1 && (NSUInteger)num <= self.pageViews.count) {
        [self navigateToPageIndex:(num - 1) animated:animated];
    }
}

- (void)onSwitchPCRequested:(NSNotification *)note {
    NSString *cid = PBString(note.userInfo[@"id"], @"");
    if (cid.length == 0) return;
    for (PBPairedComputer *pc in [PBPairingStore sharedStore].computers) {
        if ([pc.identifier isEqualToString:cid]) {
            [[PBPairingStore sharedStore] selectComputerWithID:pc.identifier];
            [self switchToComputer:pc];
            [self.delegate dashboardDidSwitchToComputer:pc];
            [self showToast:[NSString stringWithFormat:@"Gewechselt zu %@", pc.name] isError:NO];
            return;
        }
    }
}

- (void)onProcessKillRequested:(NSNotification *)note {
    NSString *procName = PBString(note.userInfo[@"name"], @"");
    NSString *title = PBString(note.userInfo[@"title"], procName);
    if (procName.length == 0) return;

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Prozess beenden?"
                                                                   message:[NSString stringWithFormat:@"\"%@\" (%@) auf dem PC wirklich beenden?", title, procName]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Beenden" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        PBDashboardViewController *s = weakSelf;
        if (!s) return;
        NSString *path = [NSString stringWithFormat:@"/api/procs/kill?name=%@", PBPercentEncodeQueryValue(procName)];
        [s.client postJSON:path body:nil completion:^(NSInteger status, id json, NSError *err) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (status == 200) {
                    [s showToast:[NSString stringWithFormat:@"%@ beendet", title] isError:NO];
                    [s fetchProcs];
                } else {
                    NSString *msg = PBString(PBDict(json)[@"error"], @"Prozess konnte nicht beendet werden");
                    [s showToast:msg isError:YES];
                }
            });
        }];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Page Overview Modal

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    UIView *v = touch.view;
    while (v && v != self.pagerView) {
        if ([v isKindOfClass:[UIControl class]] || [v isKindOfClass:[UITableView class]]) return NO;
        NSString *cls = NSStringFromClass([v class]);
        if ([cls isEqualToString:@"PBTrackpadWidgetView"] || [cls isEqualToString:@"PBHoldButton"]) return NO;
        v = v.superview;
    }
    return YES;
}

- (void)onLongPressOverview:(UILongPressGestureRecognizer *)gr {
    if (gr.state == UIGestureRecognizerStateBegan) {
        [self openPageOverview];
    }
}

- (void)openPageOverview {
    if (self.pageViews.count == 0) return;
    for (UIView *v in self.overviewScroll.subviews) [v removeFromSuperview];

    CGRect bounds = self.view.bounds;
    CGFloat w = bounds.size.width;
    CGFloat pad = 20.0f;
    CGFloat gap = 14.0f;
    NSInteger cols = (w >= 700.0f) ? 3 : 2;
    CGFloat cardW = (w - pad * 2.0f - gap * (cols - 1)) / (CGFloat)cols;
    CGFloat cardH = 92.0f;

    NSInteger cur = self.pageControl.currentPage;
    for (NSUInteger i = 0; i < self.pageViews.count; i++) {
        PBGridPageView *pv = self.pageViews[i];
        NSInteger col = (NSInteger)(i % (NSUInteger)cols);
        NSInteger row = (NSInteger)(i / (NSUInteger)cols);
        BOOL isActive = ((NSInteger)i == cur);

        UIButton *card = [UIButton buttonWithType:UIButtonTypeCustom];
        card.tag = (NSInteger)i;
        card.frame = CGRectMake(pad + col * (cardW + gap), pad + row * (cardH + gap), cardW, cardH);
        card.backgroundColor = isActive ? [self.theme.accentColor colorWithAlphaComponent:0.25f] : self.theme.cardColor;
        card.layer.cornerRadius = 12.0f;
        card.layer.borderWidth = isActive ? 2.0f : 1.0f;
        card.layer.borderColor = (isActive ? self.theme.accentColor : self.theme.borderColor).CGColor;
        card.titleLabel.numberOfLines = 2;
        card.titleLabel.textAlignment = NSTextAlignmentCenter;
        card.titleLabel.font = [PBTheme boldFontOfSize:15.0f];
        NSString *label = [NSString stringWithFormat:@"%lu. %@\n(%lu Widgets)",
                           (unsigned long)(i + 1),
                           pv.pageTitle ?: pv.pageId,
                           (unsigned long)pv.widgetViews.count];
        [card setTitle:label forState:UIControlStateNormal];
        [card setTitleColor:self.theme.textColor forState:UIControlStateNormal];
        [card addTarget:self action:@selector(onPickOverviewPage:) forControlEvents:UIControlEventTouchUpInside];
        [self.overviewScroll addSubview:card];
    }

    NSInteger totalRows = (NSInteger)((self.pageViews.count + (NSUInteger)cols - 1) / (NSUInteger)cols);
    self.overviewScroll.contentSize = CGSizeMake(w, pad * 2.0f + totalRows * (cardH + gap));
    self.overviewOverlay.hidden = NO;
    [self.view bringSubviewToFront:self.overviewOverlay];
}

- (void)onPickOverviewPage:(UIButton *)sender {
    self.lastUserTouchTs = [NSDate timeIntervalSinceReferenceDate];
    [self navigateToPageIndex:sender.tag animated:YES];
    [self closePageOverview];
}

- (void)closePageOverview {
    self.overviewOverlay.hidden = YES;
}

#pragma mark - Lifecycle & Switching

- (void)switchToComputer:(PBPairedComputer *)computer {
    [self stopPolling];
    [self.client invalidate];

    self.client = [[PBAgentClient alloc] initWithComputer:computer];
    self.client.usbLink.delegate = self;
    self.snapshot = [[PBPanelSnapshot alloc] init];
    self.snapshot.hostName = computer.name;
    self.loadedConfigVersion = nil;
    self.lastLayoutKey = nil;
    self.loadedWallpaperRev = nil;
    self.lastPushVersion = nil;
    self.hasEventSeq = NO;
    self.lastEventSeq = 0;
    self.lastWeatherTs = 0;
    self.lastPublicFeedsTs = 0;
    self.consecutiveStateFailures = 0;
    self.connectionGeneration += 1;
    self.configInFlight = NO;
    self.stateInFlight = NO;
    self.approvalsInFlight = NO;
    self.offlineBanner.hidden = YES;
    self.wallpaperView.image = nil;
    self.wallpaperView.hidden = YES;
    self.wallpaperShade.hidden = YES;
    [self.inFlightFeeds removeAllObjects];

    [self buildFallbackLayout];
    [self.client startUSB];
    [self updateOfflineBannerText];
    [self startPolling];
}

- (void)applicationDidBecomeActive {
    self.consecutiveStateFailures = 0;
    self.connectionGeneration += 1;
    self.configInFlight = NO;
    self.stateInFlight = NO;
    self.approvalsInFlight = NO;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    self.lastUserTouchTs = now;
    self.lastUSBSeenTs = now;
    self.usbTimeoutSleepActive = NO;
    [UIApplication sharedApplication].idleTimerDisabled = YES;
    [self.client startUSB];
    [self updateOfflineBannerText];
    [self startPolling];
}

- (void)applicationWillResignActive {
    [self restoreScreenBrightness];
    [self stopPolling];
    [self.client stopUSB];
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    // Aggressively free cached images & metric history on 512 MB RAM iPad mini 1
    self.snapshot.albumArt = nil;
    self.snapshot.albumArtId = -1;
    self.wallpaperView.image = nil;
    self.wallpaperView.hidden = YES;
    self.wallpaperShade.hidden = YES;
    self.loadedWallpaperRev = nil;
    [self.snapshot.metricHistory removeAllObjects];
}

#pragma mark - Layout Construction & Recursive Feed Discovery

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
    [self applyConfig:[self fallbackConfig] version:nil wallpaperRev:nil];
}

- (void)registerFeedsForWidgetSpec:(NSDictionary *)w {
    if (!w) return;
    NSString *t = [PBString(w[@"type"], @"") lowercaseString];
    NSDictionary *opts = PBDict(w[@"options"]);

    if ([t isEqualToString:@"stack"]) {
        NSArray *children = PBArray(opts[@"items"]) ?: PBArray(opts[@"widgets"]) ?: @[];
        for (id child in children) {
            NSDictionary *cd = PBDict(child);
            if (cd && ![[PBString(cd[@"type"], @"") lowercaseString] isEqualToString:@"stack"]) {
                [self registerFeedsForWidgetSpec:cd];
            }
        }
        return;
    }

    if ([t isEqualToString:@"media"] || [t isEqualToString:@"media-remote"] || [t isEqualToString:@"media-seek"]) self.needsMedia = YES;
    if ([t isEqualToString:@"quotas"] || [t isEqualToString:@"quotaring"] || [t isEqualToString:@"codexbar"]) self.needsQuotas = YES;
    if ([t isEqualToString:@"sessions"] || [t isEqualToString:@"github"] || [t isEqualToString:@"hermes-office"]) self.needsWork = YES;
    if ([t isEqualToString:@"processes"] || [t isEqualToString:@"topprocs"]) self.needsProcs = YES;
    if ([t isEqualToString:@"push"] || [t isEqualToString:@"inbox"]) self.needsPush = YES;
    if ([t isEqualToString:@"discord"] || [t isEqualToString:@"discord-bar"] || [t isEqualToString:@"discord-controls"] || [t isEqualToString:@"discord-pings"] || [t isEqualToString:@"discord-chat"]) {
        self.needsDiscord = YES;
        if ([t isEqualToString:@"discord-chat"]) self.needsDiscordChat = YES;
    }
    if ([t isEqualToString:@"forecast"] || [t isEqualToString:@"weather"] || [t isEqualToString:@"air"] || [t isEqualToString:@"sun"]
        || ([t isEqualToString:@"clock"] && PBBool(opts[@"weather"], YES))) {
        self.needsWeather = YES;
    }

    if ([t isEqualToString:@"obs"] || [t hasPrefix:@"obs-"]) {
        [self.neededFeeds addObject:@"obs"];
        [self.neededFeeds addObject:@"obsDeck"];
    } else if ([t isEqualToString:@"spectrum"]) {
        [self.neededFeeds addObject:@"spectrum"];
    } else if ([t isEqualToString:@"lyrics"]) {
        [self.neededFeeds addObject:@"lyrics"];
        self.needsMedia = YES;
    } else if ([t isEqualToString:@"docker"]) {
        [self.neededFeeds addObject:@"docker"];
    } else if ([t isEqualToString:@"ha"] || [t isEqualToString:@"hadash"] || [t isEqualToString:@"ha-voice"]) {
        [self.neededFeeds addObject:@"ha"];
    } else if ([t isEqualToString:@"mqtt"]) {
        [self.neededFeeds addObject:@"mqtt"];
    } else if ([t isEqualToString:@"clipboard"]) {
        [self.neededFeeds addObject:@"clipboard"];
    } else if ([t isEqualToString:@"steam"] || [t isEqualToString:@"steam-activity"]) {
        [self.neededFeeds addObject:@"steam"];
    } else if ([t isEqualToString:@"steam-library"]) {
        [self.neededFeeds addObject:@"steamLibrary"];
    } else if ([t isEqualToString:@"agenda"] || [t isEqualToString:@"nextup"] || [t isEqualToString:@"calendar"]) {
        [self.neededFeeds addObject:@"calendar"];
    } else if ([t isEqualToString:@"slack"]) {
        [self.neededFeeds addObject:@"slack"];
    } else if ([t isEqualToString:@"mail"]) {
        [self.neededFeeds addObject:@"mail"];
    } else if ([t isEqualToString:@"trello"]) {
        [self.neededFeeds addObject:@"trello"];
    } else if ([t isEqualToString:@"gitea"]) {
        [self.neededFeeds addObject:@"gitea"];
    } else if ([t isEqualToString:@"github-stars"]) {
        [self.neededFeeds addObject:@"githubStars"];
    } else if ([t isEqualToString:@"websites"]) {
        [self.neededFeeds addObject:@"websites"];
    } else if ([t isEqualToString:@"feeds"]) {
        [self.neededFeeds addObject:@"feeds"];
    } else if ([t isEqualToString:@"stocks"]) {
        [self.neededFeeds addObject:@"stocks"];
    } else if ([t isEqualToString:@"guba"]) {
        [self.neededFeeds addObject:@"guba"];
    } else if ([t isEqualToString:@"jellyfin"]) {
        [self.neededFeeds addObject:@"jellyfin"];
    } else if ([t isEqualToString:@"bambu"]) {
        [self.neededFeeds addObject:@"bambu"];
    } else if ([t isEqualToString:@"klipper"]) {
        [self.neededFeeds addObject:@"klipper"];
    } else if ([t isEqualToString:@"octoprint"]) {
        [self.neededFeeds addObject:@"octoprint"];
    } else if ([t isEqualToString:@"batteries"]) {
        [self.neededFeeds addObject:@"batteries"];
    } else if ([t isEqualToString:@"computer-time"] || [t isEqualToString:@"focushistory"]) {
        [self.neededFeeds addObject:@"computerTime"];
    } else if ([t isEqualToString:@"llama-swap"]) {
        [self.neededFeeds addObject:@"llamaswap"];
    } else if ([t isEqualToString:@"crypto"] || [t isEqualToString:@"exchange"] || [t isEqualToString:@"hackernews"]) {
        [self.neededFeeds addObject:t];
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
    if ([deckTypes containsObject:t]) {
        [self.neededFeeds addObject:@"controls"];
        if ([t isEqualToString:@"media-modes"] || [t isEqualToString:@"media-queue"] || [t isEqualToString:@"media-favorites"]
            || [t isEqualToString:@"spotify-library"] || [t isEqualToString:@"playlists"]) {
            [self.neededFeeds addObject:@"spotify"];
            if ([t isEqualToString:@"spotify-library"] || [t isEqualToString:@"playlists"]) {
                [self.neededFeeds addObject:@"spotifyLibrary"];
            }
        }
    }
}

- (void)applyConfig:(NSDictionary *)cfg version:(NSString *)version wallpaperRev:(NSString *)wallRev {
    if (!cfg) return;
    self.snapshot.config = cfg;
    if (version) self.loadedConfigVersion = version;

    NSDictionary *display = PBDict(cfg[@"display"]);
    NSString *themeName = PBString(display[@"theme"], @"default");
    NSString *accent = PBString(display[@"accent"], nil);
    BOOL tabletRows = PBBool(display[@"tabletRows"], NO);

    self.theme = [PBTheme themeWithName:themeName accentHex:accent];
    self.view.backgroundColor = self.theme.backgroundColor;
    self.glowBackground.baseColor = self.theme.backgroundColor;
    [self.glowBackground setNeedsDisplay];
    self.pageControl.currentPageIndicatorTintColor = self.theme.cpuColor;
    self.pageBadgeButton.backgroundColor = self.theme.cardColor;
    self.pageBadgeButton.layer.borderColor = self.theme.borderColor.CGColor;
    [self.approvalOverlay applyTheme:self.theme];

    // Update wallpaper dim shade & trigger fetch if revision changed
    NSDictionary *wpCfg = PBDict(display[@"wallpaper"]);
    double dim = PBDouble(wpCfg[@"dim"], 0.55);
    if (dim > 1.0) dim = dim / 100.0;
    dim = MAX(0.0, MIN(0.92, dim));
    self.wallpaperShade.backgroundColor = [UIColor colorWithWhite:0.0f alpha:(CGFloat)dim];
    [self maybeFetchWallpaperWithRevision:wallRev];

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
    self.snapshot.pages = enabledPages;

    NSData *keyData = [NSJSONSerialization dataWithJSONObject:@[ enabledPages, themeName, accent ?: @"", @(tabletRows) ] options:0 error:nil];
    NSString *newKey = keyData ? [[NSString alloc] initWithData:keyData encoding:NSUTF8StringEncoding] : @"";
    if ([newKey isEqualToString:self.lastLayoutKey]) {
        [self broadcastSnapshot];
        return;
    }
    self.lastLayoutKey = newKey;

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
    [self.neededFeeds removeAllObjects];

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
            [self registerFeedsForWidgetSpec:w];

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
    self.snapshot.currentPageIndex = self.pageControl.currentPage;
    [self updatePageTitle];
    [self viewDidLayoutSubviews];
    [self scrollToPage:self.pageControl.currentPage animated:NO];
    [self broadcastSnapshot];

    // Kick off immediate fetch for all mounted feeds
    if (self.needsMedia) [self fetchMedia];
    if (self.needsQuotas) [self fetchQuotas];
    if (self.needsWork) [self fetchWork];
    if (self.needsProcs) [self fetchProcs];
    if (self.needsPush) [self fetchPush];
    if (self.needsDiscord) [self fetchDiscord];
    if (self.needsDiscordChat) [self fetchDiscordChat];
    if (self.needsWeather) [self fetchWeatherIfDue:YES];
    for (NSString *fk in self.neededFeeds) {
        if (self.feedPaths[fk]) [self fetchFeedForKey:fk];
    }
    [self fetchPublicFeedsIfDue:YES];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;

    self.glowBackground.frame = self.view.bounds;
    self.wallpaperView.frame = self.view.bounds;
    self.wallpaperShade.frame = self.view.bounds;

    self.pagerView.frame = self.view.bounds;
    self.pagerView.contentSize = CGSizeMake(w * MAX(1, (NSInteger)self.pageViews.count), h);
    for (NSUInteger i = 0; i < self.pageViews.count; i++) {
        PBGridPageView *pv = self.pageViews[i];
        pv.frame = CGRectMake((CGFloat)i * w, 0, w, h);
    }

    [self scrollToPage:self.pageControl.currentPage animated:NO];

    self.pageControl.frame = CGRectMake(20.0f, h - 28.0f, w - 40.0f, 26.0f);
    [self layoutPageBadge];

    CGFloat bannerW = MIN(520.0f, w - 32.0f);
    self.offlineBanner.frame = CGRectMake((w - bannerW) * 0.5f, 10.0f, bannerW, 38.0f);
    self.toastBanner.frame = CGRectMake((w - MIN(440.0f, w - 48.0f)) * 0.5f, 52.0f, MIN(440.0f, w - 48.0f), 38.0f);
    self.approvalOverlay.frame = self.view.bounds;

    self.overviewOverlay.frame = self.view.bounds;
    self.overviewTitleLabel.frame = CGRectMake(24.0f, 18.0f, w - 140.0f, 32.0f);
    self.overviewCloseBtn.frame = CGRectMake(w - 114.0f, 18.0f, 94.0f, 32.0f);
    self.overviewScroll.frame = CGRectMake(0, 62.0f, w, MAX(40.0f, h - 62.0f));

    self.nightOverlay.frame = self.view.bounds;
    self.nightClockLabel.frame = CGRectMake(20.0f, h * 0.34f, w - 40.0f, 110.0f);
    self.nightDateLabel.frame = CGRectMake(20.0f, h * 0.34f + 112.0f, w - 40.0f, 30.0f);
}

- (void)scrollToPage:(NSInteger)page animated:(BOOL)animated {
    if (page < 0 || (NSUInteger)page >= self.pageViews.count) return;
    CGFloat x = (CGFloat)page * self.pagerView.bounds.size.width;
    [self.pagerView setContentOffset:CGPointMake(x, 0) animated:animated];
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    self.lastUserTouchTs = [NSDate timeIntervalSinceReferenceDate];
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
    self.snapshot.currentPageIndex = page;
    self.lastUserTouchTs = [NSDate timeIntervalSinceReferenceDate];
    [self updatePageTitle];
    [self broadcastSnapshot];
}

- (void)layoutPageBadge {
    if (self.pageBadgeButton.hidden) return;
    [self.pageBadgeButton sizeToFit];
    CGFloat bw = MAX(72.0f, MIN(180.0f, self.pageBadgeButton.bounds.size.width + 8.0f));
    self.pageBadgeButton.frame = CGRectMake((self.view.bounds.size.width - bw) * 0.5f, 8.0f, bw, 26.0f);
}

- (void)updatePageTitle {
    NSInteger idx = self.pageControl.currentPage;
    if (idx >= 0 && (NSUInteger)idx < self.pageViews.count) {
        PBGridPageView *pv = self.pageViews[(NSUInteger)idx];
        NSString *title = pv.pageTitle;
        // Show top-center floating pill when the page has a hero clock (like Screenshot 1's "♪ Music" pill) or multiple pages without clutter
        BOOL hasTopHeroClock = NO;
        for (NSDictionary *sp in pv.widgetSpecs) {
            if ([[PBString(sp[@"type"], @"") lowercaseString] isEqualToString:@"clock"] && PBInt(sp[@"y"], 0) == 0) {
                hasTopHeroClock = YES;
                break;
            }
        }
        if (hasTopHeroClock && title.length > 0) {
            self.pageBadgeButton.hidden = NO;
            [self.pageBadgeButton setImage:[PBTheme vectorIcon:@"music" size:12.0f color:self.theme.mutedColor] forState:UIControlStateNormal];
            [self.pageBadgeButton setTitle:[@" " stringByAppendingString:title] forState:UIControlStateNormal];
            [self layoutPageBadge];
        } else {
            self.pageBadgeButton.hidden = YES;
        }
    } else {
        self.pageBadgeButton.hidden = YES;
    }
}

#pragma mark - Polling Engine (1-second heartbeat, lazy per-widget intervals)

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
    [self reportBatteryTelemetry];
}

- (void)stopPolling {
    [self.tickTimer invalidate];
    self.tickTimer = nil;
}

- (BOOL)isCurrentPageShowingWidgetType:(NSString *)widgetType {
    NSInteger idx = self.pageControl.currentPage;
    if (idx < 0 || (NSUInteger)idx >= self.pageViews.count) return NO;
    PBGridPageView *pv = self.pageViews[(NSUInteger)idx];
    for (NSDictionary *sp in pv.widgetSpecs) {
        if ([[PBString(sp[@"type"], @"") lowercaseString] isEqualToString:widgetType]) return YES;
    }
    return NO;
}

- (void)onTickSecond {
    self.tickCounter += 1;

    // 60-minute No-USB Auto-Sleep watchdog: releases iOS idleTimerDisabled + dims OLED screen
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (self.client.usbLink.isConnected || self.snapshot.viaUSB) {
        self.lastUSBSeenTs = now;
        if (self.usbTimeoutSleepActive) {
            self.usbTimeoutSleepActive = NO;
            [UIApplication sharedApplication].idleTimerDisabled = YES;
        }
    } else if (!self.usbTimeoutSleepActive && (now - self.lastUSBSeenTs) >= 3600.0) {
        self.usbTimeoutSleepActive = YES;
        [UIApplication sharedApplication].idleTimerDisabled = NO;
    }

    for (PBWidgetCardView *w in self.allWidgets) {
        [w tickSecond];
    }
    [self.approvalOverlay tickSecond];
    [self updateNightOverlay];
    [self handlePageAutomation];

    // While in USB-timeout sleep mode, avoid heavy background polling to save battery
    if (self.usbTimeoutSleepActive) return;

    // 1 s: /api/state (and spectrum if visible on current page!)
    [self fetchState];
    if ([self.neededFeeds containsObject:@"spectrum"] && [self isCurrentPageShowingWidgetType:@"spectrum"]) {
        [self fetchFeedForKey:@"spectrum"];
    }

    // 2 s: /api/approvals & /api/discord
    if (self.tickCounter % 2 == 0) {
        [self fetchApprovals];
        if (self.needsDiscord) [self fetchDiscord];
    }
    // 3 s: interactive real-time controls (OBS, Control Deck, Spotify, Lyrics, Discord Chat) + USB pipe check
    if (self.tickCounter % 3 == 0) {
        [self.client.usbLink checkPipes];
        if (!self.snapshot.online) [self updateOfflineBannerText];
        if (self.needsDiscordChat) [self fetchDiscordChat];
        NSArray *fast = @[ @"obs", @"obsDeck", @"controls", @"spotify", @"lyrics" ];
        for (NSString *k in fast) {
            if ([self.neededFeeds containsObject:k]) [self fetchFeedForKey:k];
        }
    }
    // 4 s: /api/media
    if (self.needsMedia && (self.tickCounter % 4 == 0)) {
        [self fetchMedia];
    }
    // 5 s: /api/procs, Docker, Home Assistant, MQTT, Clipboard
    if (self.tickCounter % 5 == 0) {
        if (self.needsProcs) [self fetchProcs];
        NSArray *med = @[ @"docker", @"ha", @"mqtt", @"clipboard" ];
        for (NSString *k in med) {
            if ([self.neededFeeds containsObject:k]) [self fetchFeedForKey:k];
        }
    }
    // 8 s: /api/work
    if (self.needsWork && (self.tickCounter % 8 == 0)) {
        [self fetchWork];
    }
    // 15 s: /api/push + homelab, 3D printers, Jellyfin, Steam, llama-swap, Spotify library
    if (self.tickCounter % 15 == 0) {
        if (self.needsPush) [self fetchPush];
        NSArray *slow15 = @[ @"steam", @"steamLibrary", @"jellyfin", @"bambu", @"klipper", @"octoprint", @"llamaswap", @"batteries", @"spotifyLibrary" ];
        for (NSString *k in slow15) {
            if ([self.neededFeeds containsObject:k]) [self fetchFeedForKey:k];
        }
    }
    // 30 s: /api/quotas + Calendar, Slack, Mail, Trello, Gitea, GitHub Stars, Websites, Feeds, Stocks, Guba, Computer Time
    if (self.tickCounter % 30 == 0) {
        if (self.needsQuotas) [self fetchQuotas];
        NSArray *slow30 = @[ @"calendar", @"slack", @"mail", @"trello", @"gitea", @"githubStars", @"websites", @"feeds", @"stocks", @"guba", @"computerTime" ];
        for (NSString *k in slow30) {
            if ([self.neededFeeds containsObject:k]) [self fetchFeedForKey:k];
        }
    }
    // 60 s: Weather, Public feeds (Crypto/FX/HN), iPad battery report to PC
    if (self.tickCounter % 60 == 0) {
        if (self.needsWeather) [self fetchWeatherIfDue:NO];
        [self fetchPublicFeedsIfDue:NO];
        [self reportBatteryTelemetry];
    }
}

- (void)handlePageAutomation {
    if (!self.nightOverlay.hidden || !self.overviewOverlay.hidden || !self.approvalOverlay.hidden) return;
    NSDictionary *disp = PBDict(self.snapshot.config[@"display"]);
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    NSTimeInterval idle = now - self.lastUserTouchTs;

    double idleReturn = PBDouble(disp[@"idleReturnSec"], 0.0);
    if (idleReturn >= 10.0 && idle >= idleReturn && self.pageControl.currentPage != 0) {
        self.lastUserTouchTs = now;
        [self navigateToPageIndex:0 animated:YES];
        return;
    }

    BOOL rotOn = PBBool(disp[@"rotationEnabled"], NO);
    double rotSec = MAX(5.0, PBDouble(disp[@"rotationSec"], 30.0));
    if (rotOn && self.pageViews.count > 1 && idle >= rotSec && (now - self.lastAutoRotateTs) >= rotSec) {
        self.lastAutoRotateTs = now;
        NSInteger next = (self.pageControl.currentPage + 1) % (NSInteger)self.pageViews.count;
        [self navigateToPageIndex:next animated:YES];
    }
}

- (void)broadcastSnapshot {
    for (PBWidgetCardView *w in self.allWidgets) {
        [w updateWithSnapshot:self.snapshot];
    }
}

#pragma mark - Generic & Core Agent Endpoints

- (void)fetchFeedForKey:(NSString *)key {
    NSString *path = self.feedPaths[key];
    if (path.length == 0 || !self.client) return;
    if ([self.inFlightFeeds containsObject:key]) return;
    [self.inFlightFeeds addObject:key];

    __weak typeof(self) weakSelf = self;
    [self.client getJSON:path completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDashboardViewController *s = weakSelf;
            if (!s) return;
            [s.inFlightFeeds removeObject:key];
            if (status == 200 && json) {
                if ([key isEqualToString:@"spotifyLibrary"]) {
                    NSMutableDictionary *merged = [NSMutableDictionary dictionaryWithDictionary:PBDict(s.snapshot.feeds[@"spotify"]) ?: @{}];
                    NSDictionary *lib = PBDict(json);
                    if (lib[@"playlists"]) merged[@"playlists"] = lib[@"playlists"];
                    else if (lib[@"items"]) merged[@"playlists"] = lib[@"items"];
                    s.snapshot.feeds[@"spotify"] = merged;
                } else if ([key isEqualToString:@"spotify"]) {
                    NSMutableDictionary *merged = [NSMutableDictionary dictionaryWithDictionary:PBDict(s.snapshot.feeds[@"spotify"]) ?: @{}];
                    NSDictionary *st = PBDict(json);
                    if (st) [merged addEntriesFromDictionary:st];
                    s.snapshot.feeds[@"spotify"] = merged;
                } else {
                    s.snapshot.feeds[key] = json;
                }
                [s broadcastSnapshot];
            }
        });
    }];
}

- (void)fetchConfig {
    if (self.configInFlight || !self.client) return;
    self.configInFlight = YES;
    NSInteger gen = self.connectionGeneration;
    __weak typeof(self) weakSelf = self;
    [self.client getJSON:@"/api/config" completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDashboardViewController *s = weakSelf;
            if (!s || gen != s.connectionGeneration) return;
            s.configInFlight = NO;
            NSDictionary *root = PBDict(json);
            NSDictionary *cfg = PBDict(root[@"config"]);
            if (status == 200 && cfg) {
                NSString *wallRev = PBString(root[@"wallpaper"], nil);
                [s applyConfig:cfg version:PBString(root[@"version"], nil) wallpaperRev:wallRev];
            }
        });
    }];
}

- (void)maybeFetchWallpaperWithRevision:(NSString *)rev {
    if (!self.client || self.wallpaperInFlight) return;
    if (rev.length == 0 || [rev isEqualToString:@"0"]) {
        self.wallpaperView.image = nil;
        self.wallpaperView.hidden = YES;
        self.wallpaperShade.hidden = YES;
        self.loadedWallpaperRev = nil;
        return;
    }
    if ([rev isEqualToString:self.loadedWallpaperRev] && self.wallpaperView.image) return;
    self.wallpaperInFlight = YES;
    NSString *path = [NSString stringWithFormat:@"/api/wallpaper?v=%@", PBPercentEncodeQueryValue(rev)];
    __weak typeof(self) weakSelf = self;
    [self.client getData:path completion:^(NSInteger status, NSString *ct, NSData *data, NSError *err) {
        UIImage *img = (status == 200) ? [PBWidgetCardView downscaledImageFromData:data maxDimension:1024.0f] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDashboardViewController *s = weakSelf;
            if (!s) return;
            s.wallpaperInFlight = NO;
            if (img) {
                s.loadedWallpaperRev = rev;
                s.wallpaperView.image = img;
                s.wallpaperView.hidden = NO;
                s.wallpaperShade.hidden = NO;
            } else if (status == 404) {
                s.loadedWallpaperRev = nil;
                s.wallpaperView.image = nil;
                s.wallpaperView.hidden = YES;
                s.wallpaperShade.hidden = YES;
            }
        });
    }];
}

- (void)fetchState {
    if (self.stateInFlight || !self.client) return;
    self.stateInFlight = YES;
    NSInteger gen = self.connectionGeneration;
    NSString *path = self.hasEventSeq
        ? [NSString stringWithFormat:@"/api/state?ev=%lld", self.lastEventSeq]
        : @"/api/state";
    __weak typeof(self) weakSelf = self;
    [self.client getJSON:path completion:^(NSInteger status, id json, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDashboardViewController *s = weakSelf;
            if (!s || gen != s.connectionGeneration) return;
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

                // Instant push refresh when pushVersion changes
                NSString *pushVer = PBString(st[@"pushVersion"], nil);
                if (pushVer.length > 0 && ![pushVer isEqualToString:s.lastPushVersion]) {
                    s.lastPushVersion = pushVer;
                    if (s.needsPush) [s fetchPush];
                }

                // Remote webhook events (/api/goto, /api/notify, /api/refresh)
                if (PBNumber(st[@"evSeq"])) {
                    long long seq = PBLongLong(st[@"evSeq"], 0);
                    if (s.hasEventSeq) {
                        [s processRemoteEvents:PBArray(st[@"events"])];
                    }
                    s.lastEventSeq = seq;
                    s.hasEventSeq = YES;
                }

                NSDictionary *m = PBDict(st[@"media"]);
                if (m) [s maybeFetchAlbumArtFromMedia:m];

                [s broadcastSnapshot];
            } else {
                s.consecutiveStateFailures += 1;
                NSInteger threshold = (s.client.computer.hosts.count == 0) ? 2 : 3;
                if (s.consecutiveStateFailures >= threshold || s.client.usbLink.rejectedHandshakes > 0) {
                    s.snapshot.online = NO;
                    [s updateOfflineBannerText];
                    s.offlineBanner.hidden = NO;
                    [s broadcastSnapshot];
                }
                if (s.consecutiveStateFailures >= 20) {
                    [s tryMultiPCFailover];
                }
            }
        });
    }];
}

- (void)processRemoteEvents:(NSArray *)events {
    for (id evObj in events) {
        NSDictionary *ev = PBDict(evObj);
        if (!ev) continue;
        NSString *type = [PBString(ev[@"type"], @"") lowercaseString];
        NSDictionary *data = PBDict(ev[@"data"]);
        if ([type isEqualToString:@"goto"]) {
            NSString *step = [PBString(data[@"step"], @"") lowercaseString];
            if ([step isEqualToString:@"next"] && self.pageViews.count > 1) {
                [self navigateToPageIndex:(self.pageControl.currentPage + 1) % (NSInteger)self.pageViews.count animated:YES];
            } else if ([step isEqualToString:@"prev"] && self.pageViews.count > 1) {
                NSInteger prev = (self.pageControl.currentPage - 1 + (NSInteger)self.pageViews.count) % (NSInteger)self.pageViews.count;
                [self navigateToPageIndex:prev animated:YES];
            } else {
                NSString *page = PBString(data[@"page"], PBString(ev[@"page"], @""));
                if (page.length > 0) [self navigateToPageIdentifier:page animated:YES];
            }
        } else if ([type isEqualToString:@"notify"]) {
            NSString *title = PBString(data[@"title"], @"");
            NSString *body = PBString(data[@"body"], PBString(data[@"text"], @""));
            NSString *msg = (title.length > 0 && body.length > 0) ? [NSString stringWithFormat:@"%@: %@", title, body]
                          : (title.length > 0 ? title : body);
            [self showToast:msg isError:NO];
        } else if ([type isEqualToString:@"refresh"]) {
            self.loadedConfigVersion = nil;
            [self fetchConfig];
        }
    }
}

- (void)tryMultiPCFailover {
    NSArray *allPcs = [PBPairingStore sharedStore].computers;
    if (allPcs.count <= 1 || self.failoverProbing) return;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if ((now - self.lastFailoverTs) < 25.0) return;

    self.lastFailoverTs = now;
    self.failoverProbing = YES;
    NSString *curId = self.client.computer.identifier;

    __weak typeof(self) weakSelf = self;
    __block NSInteger remaining = 0;
    for (PBPairedComputer *pc in allPcs) {
        if ([pc.identifier isEqualToString:curId]) continue;
        remaining += 1;
        PBAgentClient *probe = [[PBAgentClient alloc] initWithComputer:pc];
        [probe getJSON:@"/api/state" completion:^(NSInteger status, id json, NSError *err) {
            [probe invalidate];
            dispatch_async(dispatch_get_main_queue(), ^{
                PBDashboardViewController *s = weakSelf;
                if (!s) return;
                remaining -= 1;
                if (remaining <= 0) s.failoverProbing = NO;
                if (status == 200 && PBDict(json) && !s.snapshot.online) {
                    s.failoverProbing = NO;
                    [[PBPairingStore sharedStore] selectComputerWithID:pc.identifier];
                    [s switchToComputer:pc];
                    [s.delegate dashboardDidSwitchToComputer:pc];
                    [s showToast:[NSString stringWithFormat:@"Auto-Failover: %@", pc.name] isError:NO];
                }
            });
        }];
    }
    if (remaining == 0) self.failoverProbing = NO;
}

- (void)reportBatteryTelemetry {
    if (!self.client || !self.snapshot.online) return;
    UIDevice *dev = [UIDevice currentDevice];
    dev.batteryMonitoringEnabled = YES;
    float lvl = dev.batteryLevel;
    if (lvl < 0.0f) return;
    NSInteger pct = (NSInteger)llround(lvl * 100.0);
    BOOL plugged = (dev.batteryState == UIDeviceBatteryStateCharging || dev.batteryState == UIDeviceBatteryStateFull);
    NSInteger vw = (NSInteger)llround(self.view.bounds.size.width);
    NSInteger vh = (NSInteger)llround(self.view.bounds.size.height);
    NSString *path = [NSString stringWithFormat:@"/api/phone/battery?level=%ld&plugged=%@&source=ios&viewWidth=%ld&viewHeight=%ld",
                      (long)pct, plugged ? @"true" : @"false", (long)vw, (long)vh];
    [self.client postJSON:path body:nil completion:nil];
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
        UIImage *scaled = (status == 200) ? [PBWidgetCardView downscaledImageFromData:data maxDimension:256.0f] : nil;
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

#pragma mark - Direct Public Feeds (Weather with HTTP fallback, Crypto, Exchange, HN)

- (void)fetchPublicJSON:(NSString *)httpsURL fallbackHTTP:(NSString *)httpURL completion:(void (^)(id json))completion {
    NSURL *url = [NSURL URLWithString:httpsURL];
    if (!url) { if (completion) completion(nil); return; }
    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    cfg.timeoutIntervalForRequest = 8.0;
    NSURLSession *sess = [NSURLSession sessionWithConfiguration:cfg];
    __weak typeof(self) weakSelf = self;
    [[sess dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        [sess finishTasksAndInvalidate];
        id parsed = (!err && data.length > 0) ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (parsed) {
            if (completion) completion(parsed);
            return;
        }
        if (httpURL.length > 0 && weakSelf) {
            [weakSelf fetchPublicJSON:httpURL fallbackHTTP:nil completion:completion];
        } else if (completion) {
            completion(nil);
        }
    }] resume];
}

- (void)fetchWeatherIfDue:(BOOL)force {
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (!force && (now - self.lastWeatherTs) < 600.0) return;
    if (self.weatherInFlight) return;

    NSDictionary *wCfg = PBDict(self.snapshot.config[@"weather"]);
    double lat = PBDouble(wCfg[@"lat"], 52.52);
    double lon = PBDouble(wCfg[@"lon"], 13.405);
    NSString *unit = [PBString(wCfg[@"unit"], @"celsius") isEqualToString:@"fahrenheit"] ? @"fahrenheit" : @"celsius";

    NSString *query = [NSString stringWithFormat:
        @"api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f&current=temperature_2m,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset&temperature_unit=%@&timezone=auto&forecast_days=5",
        lat, lon, unit];
    NSString *httpsURL = [@"https://" stringByAppendingString:query];
    NSString *httpURL = [@"http://" stringByAppendingString:query];

    self.weatherInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [self fetchPublicJSON:httpsURL fallbackHTTP:httpURL completion:^(id json) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PBDashboardViewController *s = weakSelf;
            if (!s) return;
            s.weatherInFlight = NO;
            if (PBDict(json)) {
                s.lastWeatherTs = [NSDate timeIntervalSinceReferenceDate];
                s.snapshot.weather = PBDict(json);
                [s broadcastSnapshot];
            }
        });
    }];
}

- (void)fetchPublicFeedsIfDue:(BOOL)force {
    BOOL wantCrypto = [self.neededFeeds containsObject:@"crypto"];
    BOOL wantExch = [self.neededFeeds containsObject:@"exchange"];
    BOOL wantHN = [self.neededFeeds containsObject:@"hackernews"];
    if (!wantCrypto && !wantExch && !wantHN) return;

    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (!force && (now - self.lastPublicFeedsTs) < 300.0) return;
    if (self.publicFeedsInFlight) return;

    self.publicFeedsInFlight = YES;
    self.lastPublicFeedsTs = now;
    __weak typeof(self) weakSelf = self;

    if (wantCrypto) {
        NSString *u = @"https://api.coingecko.com/api/v3/simple/price?ids=bitcoin,ethereum,solana,dogecoin&vs_currencies=usd,eur&include_24hr_change=true";
        [self fetchPublicJSON:u fallbackHTTP:nil completion:^(id json) {
            dispatch_async(dispatch_get_main_queue(), ^{
                PBDashboardViewController *s = weakSelf;
                if (!s) return;
                s.publicFeedsInFlight = NO;
                NSDictionary *d = PBDict(json);
                if (!d) return;
                NSMutableArray *rows = [NSMutableArray array];
                NSArray *coins = @[ @[ @"bitcoin", @"BTC" ], @[ @"ethereum", @"ETH" ], @[ @"solana", @"SOL" ], @[ @"dogecoin", @"DOGE" ] ];
                for (NSArray *pair in coins) {
                    NSDictionary *c = PBDict(d[pair[0]]);
                    if (!c) continue;
                    double usd = PBDouble(c[@"usd"], 0.0);
                    double chg = PBDouble(c[@"usd_24h_change"], 0.0);
                    [rows addObject:@{
                        @"title": [NSString stringWithFormat:@"%@  $%.2f", pair[1], usd],
                        @"detail": [NSString stringWithFormat:@"24h: %+.2f%% · €%.2f", chg, PBDouble(c[@"eur"], 0.0)],
                        @"color": (chg >= 0.0 ? s.theme.okColor : s.theme.errColor)
                    }];
                }
                if (rows.count > 0) {
                    s.snapshot.feeds[@"crypto"] = rows;
                    [s broadcastSnapshot];
                }
            });
        }];
    }

    if (wantExch) {
        [self fetchPublicJSON:@"https://api.frankfurter.app/latest?from=EUR&to=USD,GBP,CHF,JPY"
                 fallbackHTTP:@"http://api.frankfurter.app/latest?from=EUR&to=USD,GBP,CHF,JPY"
                   completion:^(id json) {
            dispatch_async(dispatch_get_main_queue(), ^{
                PBDashboardViewController *s = weakSelf;
                if (!s) return;
                s.publicFeedsInFlight = NO;
                NSDictionary *rates = PBDict(PBDict(json)[@"rates"]);
                if (!rates) return;
                NSMutableArray *rows = [NSMutableArray array];
                for (NSString *code in @[ @"USD", @"GBP", @"CHF", @"JPY" ]) {
                    NSNumber *v = PBNumber(rates[code]);
                    if (!v) continue;
                    [rows addObject:@{
                        @"title": [NSString stringWithFormat:@"EUR → %@", code],
                        @"detail": [NSString stringWithFormat:@"%.4f", v.doubleValue],
                        @"color": s.theme.infoColor
                    }];
                }
                if (rows.count > 0) {
                    s.snapshot.feeds[@"exchange"] = rows;
                    [s broadcastSnapshot];
                }
            });
        }];
    }

    if (wantHN) {
        [self fetchPublicJSON:@"https://hn.algolia.com/api/v1/search?tags=front_page&hitsPerPage=12"
                 fallbackHTTP:@"http://hn.algolia.com/api/v1/search?tags=front_page&hitsPerPage=12"
                   completion:^(id json) {
            dispatch_async(dispatch_get_main_queue(), ^{
                PBDashboardViewController *s = weakSelf;
                if (!s) return;
                s.publicFeedsInFlight = NO;
                NSArray *hits = PBArray(PBDict(json)[@"hits"]);
                if (!hits) return;
                NSMutableArray *rows = [NSMutableArray array];
                for (id hObj in hits) {
                    NSDictionary *h = PBDict(hObj);
                    if (!h) continue;
                    [rows addObject:@{
                        @"title": PBString(h[@"title"], @"Story"),
                        @"detail": [NSString stringWithFormat:@"▲ %ld · %ld comments · %@",
                                    (long)PBInt(h[@"points"], 0),
                                    (long)PBInt(h[@"num_comments"], 0),
                                    PBString(h[@"author"], @"")],
                        @"color": s.theme.textColor
                    }];
                }
                if (rows.count > 0) {
                    s.snapshot.feeds[@"hackernews"] = rows;
                    [s broadcastSnapshot];
                }
            });
        }];
    }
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

- (void)updateOfflineBannerText {
    NSString *usbMsg = self.client.usbLink.lastStatusMessage ?: @"USB wartet";
    NSString *errMsg = self.client.lastErrorSummary;
    if (self.client.usbLink.rejectedHandshakes > 0) {
        self.offlineBanner.text = @"USB-Token stimmt nicht überein — hier tippen zum Neu-Koppeln (ohne WLAN)";
        if (!self.snapshot.online) self.offlineBanner.hidden = NO;
    } else if (errMsg.length > 0 && ![errMsg isEqualToString:usbMsg]) {
        self.offlineBanner.text = [NSString stringWithFormat:@"%@ · %@  (Tippen)", usbMsg, errMsg];
    } else {
        self.offlineBanner.text = [NSString stringWithFormat:@"%@  (Tippen für Optionen)", usbMsg];
    }
}

- (void)onTapOfflineBanner:(UITapGestureRecognizer *)gr {
    [self onOpenOptions:self.offlineBanner];
}

- (void)usbLink:(PBUSBLink *)link didChangeConnected:(BOOL)connected {
    self.snapshot.viaUSB = connected;
    if (connected) {
        self.lastUSBSeenTs = [NSDate timeIntervalSinceReferenceDate];
        self.consecutiveStateFailures = 0;
        if (self.usbTimeoutSleepActive) {
            self.usbTimeoutSleepActive = NO;
            [UIApplication sharedApplication].idleTimerDisabled = YES;
            [self updateNightOverlay];
        }
        // Immediately abort any stalled cross-router Wi-Fi probes and pull live data over USB!
        [self.client cancelNonUSBRequests];
        self.connectionGeneration += 1;
        self.configInFlight = NO;
        self.stateInFlight = NO;
        self.approvalsInFlight = NO;
        [self showToast:@"USB-Verbindung aktiv" isError:NO];
        [self fetchConfig];
        [self fetchState];
        [self fetchApprovals];
    }
    [self updateOfflineBannerText];
    [self broadcastSnapshot];
}

- (void)usbLinkDidUpdateStatus:(PBUSBLink *)link {
    [self updateOfflineBannerText];
}

#pragma mark - Night Mode & Screen Brightness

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

- (void)restoreScreenBrightness {
    if (self.nightBrightnessDimmed) {
        self.nightBrightnessDimmed = NO;
        [UIScreen mainScreen].brightness = self.savedBrightness;
    }
}

- (void)updateNightOverlay {
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    NSDictionary *nCfg = PBDict(self.snapshot.config[@"night"]);
    BOOL followLock = PBBool(nCfg[@"followLock"], NO) && PBBool(self.snapshot.state[@"sessionLocked"], NO);
    BOOL shouldShow = self.usbTimeoutSleepActive
                      || ((self.manualNightMode || [self isWithinNightSchedule] || followLock)
                          && (now >= self.wakeUntilTs)
                          && self.approvalOverlay.hidden
                          && self.overviewOverlay.hidden);

    self.nightOverlay.hidden = !shouldShow;
    if (shouldShow) {
        if (!self.nightBrightnessDimmed) {
            self.savedBrightness = [UIScreen mainScreen].brightness;
            self.nightBrightnessDimmed = YES;
        }
        CGFloat targetBri = self.usbTimeoutSleepActive ? 0.0f : 0.06f;
        if ([UIScreen mainScreen].brightness > targetBri + 0.02f) {
            [UIScreen mainScreen].brightness = targetBri;
        }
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
        self.nightDateLabel.text = self.usbTimeoutSleepActive
            ? @"Kein USB seit 60 Min. — Ruhemodus (Tippen zum Aufwecken)"
            : [dFmt stringFromDate:d];
    } else {
        [self restoreScreenBrightness];
    }
}

- (void)onWakeFromNight {
    self.manualNightMode = NO;
    self.usbTimeoutSleepActive = NO;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    self.lastUSBSeenTs = now;
    self.wakeUntilTs = now + 30.0;
    [UIApplication sharedApplication].idleTimerDisabled = YES;
    self.nightOverlay.hidden = YES;
    [self restoreScreenBrightness];
}

#pragma mark - Options Menu (iPad-safe Popover!)

- (void)onOpenOptions:(UIView *)sender {
    PBPairedComputer *cur = self.client.computer;
    NSString *usbStatus = self.client.usbLink.lastStatusMessage ?: @"USB inaktiv";
    NSString *errLine = self.client.lastErrorSummary.length > 0
        ? [NSString stringWithFormat:@"\nStatus: %@", self.client.lastErrorSummary]
        : @"";
    NSString *sleepNote = @"";
    if (!self.client.usbLink.isConnected) {
        NSTimeInterval noUsbSec = MAX(0.0, [NSDate timeIntervalSinceReferenceDate] - self.lastUSBSeenTs);
        NSInteger remMin = MAX(0, (NSInteger)ceil((3600.0 - noUsbSec) / 60.0));
        sleepNote = [NSString stringWithFormat:@" · Ruhemodus in %ld Min.", (long)remMin];
    }
    NSString *msg = [NSString stringWithFormat:@"%@ (Prüfcode: %@)\n%@%@%@",
                     cur.name ?: @"Unbekannt",
                     cur.checkCode ?: @"-",
                     usbStatus,
                     sleepNote,
                     errLine];

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"PhoneBox Legacy"
                                                                   message:msg
                                                            preferredStyle:UIAlertControllerStyleActionSheet];

    if (self.pageViews.count > 1) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"Alle Seiten (Übersicht)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self openPageOverview];
        }]];
    }

    [sheet addAction:[UIAlertAction actionWithTitle:@"USB-Verbindung neu starten" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self.client stopUSB];
        [self.client cancelNonUSBRequests];
        self.connectionGeneration += 1;
        self.configInFlight = NO;
        self.stateInFlight = NO;
        [self showToast:@"Starte USB-Relay neu…" isError:NO];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self.client startUSB];
            [self updateOfflineBannerText];
        });
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Layout & Daten neu laden" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        self.loadedConfigVersion = nil;
        self.lastLayoutKey = nil;
        self.loadedWallpaperRev = nil;
        self.configInFlight = NO;
        self.stateInFlight = NO;
        [self fetchConfig];
        [self fetchState];
        [self fetchWeatherIfDue:YES];
        [self fetchPublicFeedsIfDue:YES];
        [self showToast:@"Aktualisiere Dashboard…" isError:NO];
    }]];

    NSString *nightTitle = self.manualNightMode ? @"Nachtmodus beenden" : @"Nachtmodus aktivieren";
    [sheet addAction:[UIAlertAction actionWithTitle:nightTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        self.manualNightMode = !self.manualNightMode;
        self.wakeUntilTs = 0;
        [self updateNightOverlay];
    }]];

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

    [sheet addAction:[UIAlertAction actionWithTitle:@"PC koppeln (QR / Ohne WLAN per USB)…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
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
        UIView *anchor = sender ?: self.pageControl.menuButton ?: self.view;
        pop.sourceView = anchor;
        pop.sourceRect = anchor.bounds;
        pop.permittedArrowDirections = (anchor == self.offlineBanner) ? UIPopoverArrowDirectionUp : UIPopoverArrowDirectionDown;
    }

    [self presentViewController:sheet animated:YES completion:nil];
}

@end
