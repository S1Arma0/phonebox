#import "PBTheme.h"

static UIColor *PBRGB(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    return [UIColor colorWithRed:r / 255.0f green:g / 255.0f blue:b / 255.0f alpha:a];
}

@interface PBTheme ()
@property (nonatomic, copy, readwrite) NSString *name;
@property (nonatomic, strong, readwrite) UIColor *backgroundColor;
@property (nonatomic, strong, readwrite) UIColor *cardColor;
@property (nonatomic, strong, readwrite) UIColor *cardHighlightColor;
@property (nonatomic, strong, readwrite) UIColor *borderColor;
@property (nonatomic, strong, readwrite) UIColor *textColor;
@property (nonatomic, strong, readwrite) UIColor *mutedColor;
@property (nonatomic, strong, readwrite) UIColor *dimColor;
@property (nonatomic, strong, readwrite) UIColor *accentColor;
@property (nonatomic, strong, readwrite) UIColor *cpuColor;
@property (nonatomic, strong, readwrite) UIColor *gpuColor;
@property (nonatomic, strong, readwrite) UIColor *ramColor;
@property (nonatomic, strong, readwrite) UIColor *swapColor;
@property (nonatomic, strong, readwrite) UIColor *netColor;
@property (nonatomic, strong, readwrite) UIColor *upColor;
@property (nonatomic, strong, readwrite) UIColor *okColor;
@property (nonatomic, strong, readwrite) UIColor *errColor;
@property (nonatomic, strong, readwrite) UIColor *warnColor;
@property (nonatomic, strong, readwrite) UIColor *infoColor;
@property (nonatomic, strong, readwrite) UIColor *pingColor;
@property (nonatomic, strong, readwrite) UIColor *gpuTempColor;
@property (nonatomic, strong, readwrite) UIColor *cpuTempColor;
@property (nonatomic, strong, readwrite) UIColor *gpuPowerColor;
@end

@implementation PBTheme

+ (instancetype)themeWithName:(NSString *)name accentHex:(NSString *)accentHex {
    PBTheme *t = [[PBTheme alloc] init];
    NSString *key = [name isKindOfClass:[NSString class]] ? [name lowercaseString] : @"default";
    t.name = key;

    // Defaults from style.css :root
    t.backgroundColor = PBRGB(6, 8, 11, 1.0f);
    t.cardColor = PBRGB(255, 255, 255, 0.055f);
    t.cardHighlightColor = PBRGB(255, 255, 255, 0.09f);
    t.borderColor = PBRGB(255, 255, 255, 0.10f);
    t.textColor = PBRGB(238, 242, 246, 1.0f);
    t.mutedColor = PBRGB(138, 148, 163, 1.0f);
    t.dimColor = PBRGB(91, 100, 114, 1.0f);

    if ([key isEqualToString:@"amoled"]) {
        t.backgroundColor = [UIColor blackColor];
        t.cardColor = PBRGB(255, 255, 255, 0.04f);
        t.cardHighlightColor = PBRGB(255, 255, 255, 0.07f);
        t.borderColor = PBRGB(255, 255, 255, 0.08f);
    } else if ([key isEqualToString:@"midnight"]) {
        t.backgroundColor = PBRGB(6, 10, 23, 1.0f);
        t.cardColor = PBRGB(120, 150, 255, 0.08f);
        t.cardHighlightColor = PBRGB(120, 150, 255, 0.13f);
        t.borderColor = PBRGB(140, 170, 255, 0.15f);
        t.mutedColor = PBRGB(141, 151, 184, 1.0f);
    } else if ([key isEqualToString:@"warm"]) {
        t.backgroundColor = PBRGB(14, 9, 7, 1.0f);
        t.cardColor = PBRGB(255, 196, 150, 0.07f);
        t.cardHighlightColor = PBRGB(255, 196, 150, 0.12f);
        t.borderColor = PBRGB(255, 196, 150, 0.12f);
        t.textColor = PBRGB(246, 237, 229, 1.0f);
        t.mutedColor = PBRGB(168, 150, 138, 1.0f);
        t.dimColor = PBRGB(111, 98, 89, 1.0f);
    } else if ([key isEqualToString:@"graphite"]) {
        t.backgroundColor = PBRGB(22, 24, 28, 1.0f);
        t.cardColor = PBRGB(255, 255, 255, 0.065f);
        t.cardHighlightColor = PBRGB(255, 255, 255, 0.10f);
        t.borderColor = PBRGB(255, 255, 255, 0.11f);
    }

    t.cpuColor = PBRGB(45, 212, 191, 1.0f);       // #2dd4bf
    t.gpuColor = PBRGB(132, 204, 22, 1.0f);       // #84cc16
    t.ramColor = PBRGB(167, 139, 250, 1.0f);      // #a78bfa
    t.swapColor = PBRGB(244, 114, 182, 1.0f);     // #f472b6
    t.netColor = PBRGB(245, 158, 11, 1.0f);       // #f59e0b
    t.upColor = PBRGB(96, 165, 250, 1.0f);        // #60a5fa
    t.okColor = PBRGB(34, 197, 94, 1.0f);         // #22c55e
    t.errColor = PBRGB(239, 68, 68, 1.0f);        // #ef4444
    t.warnColor = PBRGB(245, 158, 11, 1.0f);      // #f59e0b
    t.infoColor = PBRGB(96, 165, 250, 1.0f);      // #60a5fa
    t.pingColor = PBRGB(56, 189, 248, 1.0f);      // #38bdf8
    t.gpuTempColor = PBRGB(249, 115, 22, 1.0f);   // #f97316
    t.cpuTempColor = PBRGB(251, 113, 133, 1.0f);  // #fb7185
    t.gpuPowerColor = PBRGB(250, 204, 21, 1.0f);  // #facc15

    t.accentColor = [self colorFromHex:accentHex fallback:t.cpuColor];
    return t;
}

+ (UIColor *)colorFromHex:(NSString *)hex fallback:(UIColor *)fallback {
    if (![hex isKindOfClass:[NSString class]] || hex.length == 0) {
        return fallback;
    }
    NSString *clean = [[hex stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    if ([clean hasPrefix:@"#"]) {
        clean = [clean substringFromIndex:1];
    }
    if (clean.length == 3) {
        unichar c0 = [clean characterAtIndex:0];
        unichar c1 = [clean characterAtIndex:1];
        unichar c2 = [clean characterAtIndex:2];
        clean = [NSString stringWithFormat:@"%C%C%C%C%C%C", c0, c0, c1, c1, c2, c2];
    }
    if (clean.length != 6 && clean.length != 8) {
        return fallback;
    }
    unsigned int val = 0;
    NSScanner *scanner = [NSScanner scannerWithString:clean];
    if (![scanner scanHexInt:&val] || !scanner.isAtEnd) {
        return fallback;
    }
    if (clean.length == 6) {
        return [UIColor colorWithRed:((val >> 16) & 0xFF) / 255.0f
                               green:((val >> 8) & 0xFF) / 255.0f
                                blue:(val & 0xFF) / 255.0f
                               alpha:1.0f];
    }
    return [UIColor colorWithRed:((val >> 24) & 0xFF) / 255.0f
                           green:((val >> 16) & 0xFF) / 255.0f
                            blue:((val >> 8) & 0xFF) / 255.0f
                           alpha:(val & 0xFF) / 255.0f];
}

+ (UIFont *)regularFontOfSize:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"HelveticaNeue" size:size];
    return f ?: [UIFont systemFontOfSize:size];
}

+ (UIFont *)mediumFontOfSize:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"HelveticaNeue-Medium" size:size];
    return f ?: [UIFont boldSystemFontOfSize:size];
}

+ (UIFont *)boldFontOfSize:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"HelveticaNeue-Bold" size:size];
    return f ?: [UIFont boldSystemFontOfSize:size];
}

+ (UIFont *)lightFontOfSize:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"HelveticaNeue-Light" size:size];
    return f ?: [UIFont systemFontOfSize:size];
}

+ (UIFont *)monoFontOfSize:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"Menlo-Regular" size:size];
    return f ?: [UIFont fontWithName:@"Courier" size:size] ?: [UIFont systemFontOfSize:size];
}

+ (UIFont *)monoBoldFontOfSize:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"Menlo-Bold" size:size];
    return f ?: [UIFont fontWithName:@"Courier-Bold" size:size] ?: [UIFont boldSystemFontOfSize:size];
}

@end
