#import "PBApprovalOverlayView.h"
#import "PBModels.h"
#import <QuartzCore/QuartzCore.h>

@interface PBApprovalOverlayView ()
@property (nonatomic, strong) PBTheme *theme;
@property (nonatomic, strong) UIView *cardView;
@property (nonatomic, strong) UILabel *sourceLabel;
@property (nonatomic, strong) UILabel *projectLabel;
@property (nonatomic, strong) UILabel *toolLabel;
@property (nonatomic, strong) UILabel *riskLabel;
@property (nonatomic, strong) UITextView *detailView;
@property (nonatomic, strong) UILabel *timerLabel;
@property (nonatomic, strong) UIButton *denyButton;
@property (nonatomic, strong) UIButton *alwaysButton;
@property (nonatomic, strong) UIButton *allowButton;

@property (nonatomic, strong) NSDictionary *currentItem;
@property (nonatomic, copy, readwrite) NSString *currentApprovalID;
@property (nonatomic, assign) long long clockOffsetMs;
@property (nonatomic, assign) BOOL armedHighRisk;
@end

@implementation PBApprovalOverlayView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.hidden = YES;
        self.backgroundColor = [UIColor colorWithWhite:0.0f alpha:0.78f];

        _cardView = [[UIView alloc] initWithFrame:CGRectZero];
        _cardView.backgroundColor = [UIColor colorWithRed:18/255.0f green:22/255.0f blue:30/255.0f alpha:1.0f];
        _cardView.layer.cornerRadius = 16.0f;
        _cardView.layer.borderWidth = 1.0f;
        _cardView.layer.borderColor = [UIColor colorWithWhite:1.0f alpha:0.16f].CGColor;
        [self addSubview:_cardView];

        _sourceLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _sourceLabel.font = [PBTheme boldFontOfSize:13.0f];
        [_cardView addSubview:_sourceLabel];

        _projectLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _projectLabel.font = [PBTheme mediumFontOfSize:14.0f];
        [_cardView addSubview:_projectLabel];

        _toolLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _toolLabel.font = [PBTheme boldFontOfSize:20.0f];
        [_cardView addSubview:_toolLabel];

        _riskLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _riskLabel.font = [PBTheme boldFontOfSize:12.0f];
        _riskLabel.text = @"HIGH RISK — Tap Allow twice to confirm";
        _riskLabel.hidden = YES;
        [_cardView addSubview:_riskLabel];

        _detailView = [[UITextView alloc] initWithFrame:CGRectZero];
        _detailView.editable = NO;
        _detailView.selectable = NO;
        _detailView.backgroundColor = [UIColor colorWithWhite:0.0f alpha:0.35f];
        _detailView.layer.cornerRadius = 8.0f;
        _detailView.font = [PBTheme monoFontOfSize:13.0f];
        [_cardView addSubview:_detailView];

        _timerLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _timerLabel.font = [PBTheme monoFontOfSize:13.0f];
        [_cardView addSubview:_timerLabel];

        _denyButton = [self makeButton:@"Deny" color:[UIColor colorWithRed:220/255.0f green:53/255.0f blue:69/255.0f alpha:1.0f] action:@selector(onDeny)];
        _alwaysButton = [self makeButton:@"Always" color:[UIColor colorWithRed:59/255.0f green:130/255.0f blue:246/255.0f alpha:1.0f] action:@selector(onAlways)];
        _allowButton = [self makeButton:@"Allow" color:[UIColor colorWithRed:34/255.0f green:197/255.0f blue:94/255.0f alpha:1.0f] action:@selector(onAllow)];

        [_cardView addSubview:_denyButton];
        [_cardView addSubview:_alwaysButton];
        [_cardView addSubview:_allowButton];
    }
    return self;
}

- (UIButton *)makeButton:(NSString *)title color:(UIColor *)bg action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [PBTheme boldFontOfSize:16.0f];
    b.backgroundColor = bg;
    b.layer.cornerRadius = 10.0f;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)applyTheme:(PBTheme *)theme {
    self.theme = theme;
    self.sourceLabel.textColor = theme.accentColor;
    self.projectLabel.textColor = theme.mutedColor;
    self.toolLabel.textColor = theme.textColor;
    self.riskLabel.textColor = theme.errColor;
    self.detailView.textColor = theme.textColor;
    self.timerLabel.textColor = theme.mutedColor;
}

- (void)updateWithItems:(NSArray *)items agentNowMs:(long long)agentNowMs {
    if (agentNowMs > 0) {
        long long localMs = (long long)([[NSDate date] timeIntervalSince1970] * 1000.0);
        self.clockOffsetMs = agentNowMs - localMs;
    }

    NSDictionary *first = (items.count > 0) ? PBDict(items[0]) : nil;
    if (!first) {
        self.currentItem = nil;
        self.currentApprovalID = nil;
        self.armedHighRisk = NO;
        self.hidden = YES;
        return;
    }

    NSString *newID = PBString(first[@"id"], @"");
    if (![newID isEqualToString:self.currentApprovalID]) {
        self.armedHighRisk = NO;
    }
    self.currentItem = first;
    self.currentApprovalID = newID;
    self.hidden = NO;

    NSString *source = PBString(first[@"source"], @"AI agent");
    self.sourceLabel.text = items.count > 1
        ? [NSString stringWithFormat:@"◆ %@  (1 of %lu)", [source uppercaseString], (unsigned long)items.count]
        : [NSString stringWithFormat:@"◆ %@", [source uppercaseString]];

    NSString *proj = PBString(first[@"project"], @"");
    NSString *cwd = PBString(first[@"cwd"], @"");
    self.projectLabel.text = cwd.length > 0 ? [NSString stringWithFormat:@"%@ · %@", proj, cwd] : proj;
    self.toolLabel.text = PBString(first[@"tool"], @"Permission Request");

    NSString *desc = PBString(first[@"description"], @"");
    NSString *detail = PBString(first[@"detail"], @"");
    self.detailView.text = desc.length > 0 && detail.length > 0
        ? [NSString stringWithFormat:@"%@\n\n%@", desc, detail]
        : (detail.length > 0 ? detail : desc);

    BOOL highRisk = PBBool(first[@"highRisk"], NO);
    self.riskLabel.hidden = !highRisk;

    BOOL showAlways = PBBool(first[@"always"], NO);
    self.alwaysButton.hidden = !showAlways;

    BOOL isReply = PBBool(first[@"reply"], NO);
    [self.allowButton setTitle:(isReply ? @"Got it" : (self.armedHighRisk ? @"Confirm Allow" : @"Allow"))
                      forState:UIControlStateNormal];

    [self tickSecond];
    [self setNeedsLayout];
}

- (void)tickSecond {
    if (self.hidden || !self.currentItem) return;
    long long nowAgent = (long long)([[NSDate date] timeIntervalSince1970] * 1000.0) + self.clockOffsetMs;
    long long expires = PBLongLong(self.currentItem[@"expiresAt"], 0);
    long long remSec = MAX(0LL, (expires - nowAgent) / 1000LL);
    self.timerLabel.text = [NSString stringWithFormat:@"%llds left", remSec];

    if (!self.alwaysButton.hidden) {
        long long notBefore = PBLongLong(self.currentItem[@"alwaysNotBefore"], 0);
        if (notBefore > nowAgent) {
            long long wait = ((notBefore - nowAgent) + 999) / 1000;
            self.alwaysButton.enabled = NO;
            self.alwaysButton.alpha = 0.45f;
            [self.alwaysButton setTitle:[NSString stringWithFormat:@"Always (%llds)", wait] forState:UIControlStateNormal];
        } else {
            self.alwaysButton.enabled = YES;
            self.alwaysButton.alpha = 1.0f;
            [self.alwaysButton setTitle:@"Always allow" forState:UIControlStateNormal];
        }
    }
}

- (void)onDeny {
    if (!self.currentApprovalID.length) return;
    [self.delegate approvalOverlay:self decidedItemID:self.currentApprovalID decision:@"deny" value:nil];
    self.hidden = YES;
}

- (void)onAlways {
    if (!self.currentApprovalID.length) return;
    [self.delegate approvalOverlay:self decidedItemID:self.currentApprovalID decision:@"always" value:nil];
    self.hidden = YES;
}

- (void)onAllow {
    if (!self.currentApprovalID.length) return;
    BOOL highRisk = PBBool(self.currentItem[@"highRisk"], NO);
    if (highRisk && !self.armedHighRisk) {
        self.armedHighRisk = YES;
        [self.allowButton setTitle:@"Confirm Allow" forState:UIControlStateNormal];
        self.allowButton.backgroundColor = [UIColor colorWithRed:245/255.0f green:158/255.0f blue:11/255.0f alpha:1.0f];
        return;
    }
    BOOL isReply = PBBool(self.currentItem[@"reply"], NO);
    [self.delegate approvalOverlay:self decidedItemID:self.currentApprovalID decision:(isReply ? @"skip" : @"allow") value:nil];
    self.allowButton.backgroundColor = [UIColor colorWithRed:34/255.0f green:197/255.0f blue:94/255.0f alpha:1.0f];
    self.hidden = YES;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    CGFloat cw = MIN(640.0f, w - 48.0f);
    CGFloat ch = MIN(460.0f, h - 64.0f);
    self.cardView.frame = CGRectMake((w - cw) * 0.5f, (h - ch) * 0.5f, cw, ch);

    CGFloat pad = 20.0f;
    CGFloat innerW = cw - pad * 2.0f;
    CGFloat y = pad;

    self.sourceLabel.frame = CGRectMake(pad, y, innerW, 18.0f); y += 22.0f;
    self.projectLabel.frame = CGRectMake(pad, y, innerW, 18.0f); y += 24.0f;
    self.toolLabel.frame = CGRectMake(pad, y, innerW, 26.0f); y += 30.0f;
    if (!self.riskLabel.hidden) {
        self.riskLabel.frame = CGRectMake(pad, y, innerW, 18.0f); y += 22.0f;
    }

    CGFloat footH = 44.0f;
    CGFloat detailH = MAX(80.0f, ch - y - footH - pad - 16.0f);
    self.detailView.frame = CGRectMake(pad, y, innerW, detailH);

    CGFloat fy = ch - pad - footH;
    self.timerLabel.frame = CGRectMake(pad, fy, 90.0f, footH);

    CGFloat btnGap = 10.0f;
    CGFloat rightX = cw - pad;
    CGFloat bw = 132.0f;
    self.allowButton.frame = CGRectMake(rightX - bw, fy, bw, footH);
    rightX -= (bw + btnGap);
    if (!self.alwaysButton.hidden) {
        self.alwaysButton.frame = CGRectMake(rightX - bw, fy, bw, footH);
        rightX -= (bw + btnGap);
    }
    self.denyButton.frame = CGRectMake(rightX - 110.0f, fy, 110.0f, footH);
}

@end
