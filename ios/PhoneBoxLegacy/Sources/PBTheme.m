#import "PBTheme.h"
#import <math.h>

static UIColor *PBRGB(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    return [UIColor colorWithRed:r / 255.0f green:g / 255.0f blue:b / 255.0f alpha:a];
}

static UIFont *PBTabularFontFromBase(UIFont *base) {
    if (!base) return nil;
    // kNumberSpacingType (6) + kMonospacedNumbersSelector (0) -> iOS 7/8 safe tabular numerals
    NSDictionary *feature = @{
        UIFontFeatureTypeIdentifierKey: @(6),
        UIFontFeatureSelectorIdentifierKey: @(0)
    };
    UIFontDescriptor *desc = [base.fontDescriptor fontDescriptorByAddingAttributes:@{
        UIFontDescriptorFeatureSettingsAttribute: @[ feature ]
    }];
    UIFont *tab = [UIFont fontWithDescriptor:desc size:base.pointSize];
    return tab ?: base;
}

@interface PBTheme ()
@property (nonatomic, copy, readwrite) NSString *name;
@property (nonatomic, strong, readwrite) UIColor *backgroundColor;
@property (nonatomic, strong, readwrite) UIColor *cardColor;
@property (nonatomic, strong, readwrite) UIColor *cardHighlightColor;
@property (nonatomic, strong, readwrite) UIColor *buttonBgColor;
@property (nonatomic, strong, readwrite) UIColor *trackColor;
@property (nonatomic, strong, readwrite) UIColor *borderColor;
@property (nonatomic, strong, readwrite) UIColor *activeBorderColor;
@property (nonatomic, strong, readwrite) UIColor *petrolColor;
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

    // OLED Bento Dark Mode Palette
    t.backgroundColor    = PBRGB(8, 8, 10, 1.0f);       // #08080A
    t.cardColor          = PBRGB(19, 19, 23, 1.0f);     // #131317
    t.cardHighlightColor = PBRGB(30, 30, 36, 1.0f);     // #1E1E24
    t.buttonBgColor      = PBRGB(34, 34, 40, 1.0f);     // #222228
    t.trackColor         = PBRGB(39, 39, 42, 1.0f);     // #27272A
    t.borderColor        = PBRGB(38, 38, 44, 1.0f);     // #26262C (~rgba 255,255,255,0.08)
    t.activeBorderColor  = PBRGB(79, 84, 128, 1.0f);    // #4F5480
    t.petrolColor        = PBRGB(22, 58, 74, 1.0f);     // #163A4A
    t.textColor          = PBRGB(244, 244, 246, 1.0f);  // #F4F4F6
    t.mutedColor         = PBRGB(142, 142, 152, 1.0f);  // #8E8E98
    t.dimColor           = PBRGB(96, 96, 108, 1.0f);    // #60606C

    if ([key isEqualToString:@"amoled"]) {
        t.backgroundColor = PBRGB(4, 4, 6, 1.0f);
        t.cardColor = PBRGB(15, 15, 19, 1.0f);
    } else if ([key isEqualToString:@"midnight"]) {
        t.backgroundColor = PBRGB(7, 10, 18, 1.0f);
        t.cardColor = PBRGB(16, 20, 30, 1.0f);
        t.borderColor = PBRGB(44, 52, 74, 1.0f);
    } else if ([key isEqualToString:@"warm"]) {
        t.backgroundColor = PBRGB(11, 9, 8, 1.0f);
        t.cardColor = PBRGB(22, 19, 18, 1.0f);
        t.borderColor = PBRGB(48, 42, 39, 1.0f);
    }

    // Precision OLED Accent Colors
    t.cpuColor      = PBRGB(46, 229, 157, 1.0f);   // #2EE59D Mintgrün
    t.gpuColor      = PBRGB(132, 204, 22, 1.0f);   // #84CC16 Limette
    t.ramColor      = PBRGB(167, 139, 250, 1.0f);  // #A78BFA Soft-Violett
    t.swapColor     = PBRGB(244, 114, 182, 1.0f);  // #F472B6
    t.netColor      = PBRGB(251, 146, 60, 1.0f);   // #FB923C Orange
    t.upColor       = PBRGB(56, 189, 248, 1.0f);   // #38BDF8 Cyan
    t.okColor       = PBRGB(46, 229, 157, 1.0f);   // #2EE59D Mintgrün
    t.errColor      = PBRGB(248, 113, 113, 1.0f);  // #F87171 Korallrot
    t.warnColor     = PBRGB(251, 146, 60, 1.0f);   // #FB923C Orange
    t.infoColor     = PBRGB(56, 189, 248, 1.0f);   // #38BDF8 Cyan
    t.pingColor     = PBRGB(56, 189, 248, 1.0f);   // #38BDF8 Cyan
    t.gpuTempColor  = PBRGB(251, 146, 60, 1.0f);   // #FB923C Orange
    t.cpuTempColor  = PBRGB(248, 113, 113, 1.0f);  // #F87171 Korallrot
    t.gpuPowerColor = PBRGB(234, 179, 8, 1.0f);    // #EAB308 Amber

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

+ (UIFont *)ultraLightFontOfSize:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"HelveticaNeue-UltraLight" size:size];
    if (!f) f = [UIFont fontWithName:@"HelveticaNeue-Thin" size:size];
    return f ?: [self lightFontOfSize:size];
}

+ (UIFont *)lightFontOfSize:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"HelveticaNeue-Light" size:size];
    return f ?: [UIFont systemFontOfSize:size];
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

+ (UIFont *)tabularLightFontOfSize:(CGFloat)size {
    return PBTabularFontFromBase([self lightFontOfSize:size]);
}

+ (UIFont *)tabularRegularFontOfSize:(CGFloat)size {
    return PBTabularFontFromBase([self regularFontOfSize:size]);
}

+ (UIFont *)tabularMediumFontOfSize:(CGFloat)size {
    return PBTabularFontFromBase([self mediumFontOfSize:size]);
}

+ (UIFont *)tabularBoldFontOfSize:(CGFloat)size {
    return PBTabularFontFromBase([self boldFontOfSize:size]);
}

// Keep mono methods returning crisp tabular Helvetica Neue for unified OLED Bento typography
+ (UIFont *)monoFontOfSize:(CGFloat)size {
    return [self tabularRegularFontOfSize:size];
}

+ (UIFont *)monoBoldFontOfSize:(CGFloat)size {
    return [self tabularMediumFontOfSize:size];
}

+ (NSAttributedString *)headerAttributedString:(NSString *)text color:(UIColor *)color {
    NSString *up = [(text ?: @"") uppercaseString];
    NSDictionary *attrs = @{
        NSFontAttributeName: [self mediumFontOfSize:10.5f],
        NSForegroundColorAttributeName: color ?: PBRGB(142, 142, 152, 1.0f),
        NSKernAttributeName: @(0.9f)
    };
    return [[NSAttributedString alloc] initWithString:up attributes:attrs];
}

+ (UIImage *)vectorIcon:(NSString *)name size:(CGFloat)size color:(UIColor *)color {
    CGFloat s = MAX(10.0f, size);
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(s, s), NO, 0.0f);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) {
        UIGraphicsEndImageContext();
        return nil;
    }

    UIColor *col = color ?: [UIColor whiteColor];
    CGContextSetFillColorWithColor(ctx, col.CGColor);
    CGContextSetStrokeColorWithColor(ctx, col.CGColor);
    CGContextSetLineWidth(ctx, MAX(1.4f, s * 0.10f));
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);

    if ([name isEqualToString:@"play"]) {
        CGContextMoveToPoint(ctx, s * 0.30f, s * 0.18f);
        CGContextAddLineToPoint(ctx, s * 0.82f, s * 0.50f);
        CGContextAddLineToPoint(ctx, s * 0.30f, s * 0.82f);
        CGContextClosePath(ctx);
        CGContextFillPath(ctx);
    } else if ([name isEqualToString:@"pause"]) {
        CGContextFillRect(ctx, CGRectMake(s * 0.25f, s * 0.20f, s * 0.18f, s * 0.60f));
        CGContextFillRect(ctx, CGRectMake(s * 0.57f, s * 0.20f, s * 0.18f, s * 0.60f));
    } else if ([name isEqualToString:@"prev"]) {
        CGContextFillRect(ctx, CGRectMake(s * 0.18f, s * 0.22f, s * 0.12f, s * 0.56f));
        CGContextMoveToPoint(ctx, s * 0.80f, s * 0.22f);
        CGContextAddLineToPoint(ctx, s * 0.34f, s * 0.50f);
        CGContextAddLineToPoint(ctx, s * 0.80f, s * 0.78f);
        CGContextClosePath(ctx);
        CGContextFillPath(ctx);
    } else if ([name isEqualToString:@"next"]) {
        CGContextFillRect(ctx, CGRectMake(s * 0.70f, s * 0.22f, s * 0.12f, s * 0.56f));
        CGContextMoveToPoint(ctx, s * 0.20f, s * 0.22f);
        CGContextAddLineToPoint(ctx, s * 0.66f, s * 0.50f);
        CGContextAddLineToPoint(ctx, s * 0.20f, s * 0.78f);
        CGContextClosePath(ctx);
        CGContextFillPath(ctx);
    } else if ([name isEqualToString:@"speaker"] || [name isEqualToString:@"mute"]) {
        CGContextMoveToPoint(ctx, s * 0.15f, s * 0.38f);
        CGContextAddLineToPoint(ctx, s * 0.34f, s * 0.38f);
        CGContextAddLineToPoint(ctx, s * 0.56f, s * 0.20f);
        CGContextAddLineToPoint(ctx, s * 0.56f, s * 0.80f);
        CGContextAddLineToPoint(ctx, s * 0.34f, s * 0.62f);
        CGContextAddLineToPoint(ctx, s * 0.15f, s * 0.62f);
        CGContextClosePath(ctx);
        CGContextFillPath(ctx);
        if ([name isEqualToString:@"mute"]) {
            CGContextMoveToPoint(ctx, s * 0.66f, s * 0.36f);
            CGContextAddLineToPoint(ctx, s * 0.88f, s * 0.64f);
            CGContextMoveToPoint(ctx, s * 0.88f, s * 0.36f);
            CGContextAddLineToPoint(ctx, s * 0.66f, s * 0.64f);
            CGContextStrokePath(ctx);
        } else {
            CGContextAddArc(ctx, s * 0.56f, s * 0.50f, s * 0.18f, -0.7f, 0.7f, 0);
            CGContextStrokePath(ctx);
            CGContextAddArc(ctx, s * 0.56f, s * 0.50f, s * 0.30f, -0.7f, 0.7f, 0);
            CGContextStrokePath(ctx);
        }
    } else if ([name isEqualToString:@"minus"]) {
        CGContextMoveToPoint(ctx, s * 0.24f, s * 0.50f);
        CGContextAddLineToPoint(ctx, s * 0.76f, s * 0.50f);
        CGContextStrokePath(ctx);
    } else if ([name isEqualToString:@"plus"]) {
        CGContextMoveToPoint(ctx, s * 0.24f, s * 0.50f);
        CGContextAddLineToPoint(ctx, s * 0.76f, s * 0.50f);
        CGContextMoveToPoint(ctx, s * 0.50f, s * 0.24f);
        CGContextAddLineToPoint(ctx, s * 0.50f, s * 0.76f);
        CGContextStrokePath(ctx);
    } else if ([name isEqualToString:@"mic"] || [name isEqualToString:@"micoff"]) {
        UIBezierPath *cap = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(s * 0.36f, s * 0.15f, s * 0.28f, s * 0.42f) cornerRadius:s * 0.14f];
        [col setStroke];
        cap.lineWidth = MAX(1.4f, s * 0.09f);
        [cap stroke];
        CGContextAddArc(ctx, s * 0.50f, s * 0.46f, s * 0.24f, 0.0f, (CGFloat)M_PI, 0);
        CGContextStrokePath(ctx);
        CGContextMoveToPoint(ctx, s * 0.50f, s * 0.70f);
        CGContextAddLineToPoint(ctx, s * 0.50f, s * 0.85f);
        CGContextMoveToPoint(ctx, s * 0.34f, s * 0.85f);
        CGContextAddLineToPoint(ctx, s * 0.66f, s * 0.85f);
        CGContextStrokePath(ctx);
        if ([name isEqualToString:@"micoff"]) {
            CGContextMoveToPoint(ctx, s * 0.18f, s * 0.18f);
            CGContextAddLineToPoint(ctx, s * 0.82f, s * 0.82f);
            CGContextStrokePath(ctx);
        }
    } else if ([name isEqualToString:@"headphones"]) {
        CGContextAddArc(ctx, s * 0.50f, s * 0.54f, s * 0.32f, (CGFloat)M_PI, 0.0f, 0);
        CGContextStrokePath(ctx);
        CGContextFillRect(ctx, CGRectMake(s * 0.15f, s * 0.52f, s * 0.15f, s * 0.28f));
        CGContextFillRect(ctx, CGRectMake(s * 0.70f, s * 0.52f, s * 0.15f, s * 0.28f));
    } else if ([name isEqualToString:@"chat"]) {
        UIBezierPath *box = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(s * 0.16f, s * 0.20f, s * 0.68f, s * 0.48f) cornerRadius:s * 0.12f];
        box.lineWidth = MAX(1.4f, s * 0.09f);
        [box stroke];
        CGContextMoveToPoint(ctx, s * 0.32f, s * 0.68f);
        CGContextAddLineToPoint(ctx, s * 0.24f, s * 0.84f);
        CGContextAddLineToPoint(ctx, s * 0.48f, s * 0.68f);
        CGContextStrokePath(ctx);
    } else if ([name isEqualToString:@"leave"]) {
        // Phone hangup arc
        CGContextSetLineWidth(ctx, MAX(2.0f, s * 0.14f));
        CGContextAddArc(ctx, s * 0.50f, s * 0.72f, s * 0.34f, (CGFloat)(M_PI * 1.18), (CGFloat)(M_PI * 1.82), 0);
        CGContextStrokePath(ctx);
    } else if ([name isEqualToString:@"screen"]) {
        UIBezierPath *mon = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(s * 0.15f, s * 0.20f, s * 0.70f, s * 0.48f) cornerRadius:s * 0.08f];
        mon.lineWidth = MAX(1.4f, s * 0.09f);
        [mon stroke];
        CGContextMoveToPoint(ctx, s * 0.34f, s * 0.80f);
        CGContextAddLineToPoint(ctx, s * 0.66f, s * 0.80f);
        CGContextMoveToPoint(ctx, s * 0.50f, s * 0.68f);
        CGContextAddLineToPoint(ctx, s * 0.50f, s * 0.80f);
        CGContextStrokePath(ctx);
    } else if ([name isEqualToString:@"grid"]) {
        CGFloat g = s * 0.14f, b = s * 0.30f;
        CGContextFillRect(ctx, CGRectMake(g, g, b, b));
        CGContextFillRect(ctx, CGRectMake(s - g - b, g, b, b));
        CGContextFillRect(ctx, CGRectMake(g, s - g - b, b, b));
        CGContextFillRect(ctx, CGRectMake(s - g - b, s - g - b, b, b));
    } else if ([name isEqualToString:@"music"]) {
        CGContextMoveToPoint(ctx, s * 0.40f, s * 0.72f);
        CGContextAddLineToPoint(ctx, s * 0.40f, s * 0.24f);
        CGContextAddLineToPoint(ctx, s * 0.78f, s * 0.16f);
        CGContextAddLineToPoint(ctx, s * 0.78f, s * 0.64f);
        CGContextStrokePath(ctx);
        CGContextFillEllipseInRect(ctx, CGRectMake(s * 0.22f, s * 0.62f, s * 0.22f, s * 0.20f));
        CGContextFillEllipseInRect(ctx, CGRectMake(s * 0.60f, s * 0.54f, s * 0.22f, s * 0.20f));
    } else {
        // more (3 dots)
        CGFloat r = s * 0.09f;
        CGContextFillEllipseInRect(ctx, CGRectMake(s * 0.22f - r, s * 0.5f - r, r * 2, r * 2));
        CGContextFillEllipseInRect(ctx, CGRectMake(s * 0.50f - r, s * 0.5f - r, r * 2, r * 2));
        CGContextFillEllipseInRect(ctx, CGRectMake(s * 0.78f - r, s * 0.5f - r, r * 2, r * 2));
    }

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

@end
