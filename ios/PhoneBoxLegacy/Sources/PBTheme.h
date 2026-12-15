#import <UIKit/UIKit.h>

@interface PBTheme : NSObject

@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, strong, readonly) UIColor *backgroundColor;     // #08080A OLED black
@property (nonatomic, strong, readonly) UIColor *cardColor;           // #131317 matte dark card
@property (nonatomic, strong, readonly) UIColor *cardHighlightColor;  // #1E1E24 nested pill/surface
@property (nonatomic, strong, readonly) UIColor *buttonBgColor;       // #222228 circular icon buttons
@property (nonatomic, strong, readonly) UIColor *trackColor;          // #27272A progress/slider track
@property (nonatomic, strong, readonly) UIColor *borderColor;         // #26262C rgba(255,255,255,0.08)
@property (nonatomic, strong, readonly) UIColor *activeBorderColor;   // #4F5480 active tile highlight
@property (nonatomic, strong, readonly) UIColor *petrolColor;         // #163A4A highlighted action tile
@property (nonatomic, strong, readonly) UIColor *textColor;           // #F4F4F6 primary white
@property (nonatomic, strong, readonly) UIColor *mutedColor;          // #8E8E98 cool mid-gray
@property (nonatomic, strong, readonly) UIColor *dimColor;            // #5E5E6A subtle muted

// OLED Bento accent palette
@property (nonatomic, strong, readonly) UIColor *accentColor;         // #2EE59D mint default
@property (nonatomic, strong, readonly) UIColor *cpuColor;            // #2EE59D mint green
@property (nonatomic, strong, readonly) UIColor *gpuColor;            // #84CC16 lime
@property (nonatomic, strong, readonly) UIColor *ramColor;            // #A78BFA soft violet
@property (nonatomic, strong, readonly) UIColor *swapColor;           // #F472B6 pink
@property (nonatomic, strong, readonly) UIColor *netColor;            // #FB923C orange
@property (nonatomic, strong, readonly) UIColor *upColor;             // #38BDF8 cyan
@property (nonatomic, strong, readonly) UIColor *okColor;             // #2EE59D mint green
@property (nonatomic, strong, readonly) UIColor *errColor;            // #F87171 coral red
@property (nonatomic, strong, readonly) UIColor *warnColor;           // #FB923C orange
@property (nonatomic, strong, readonly) UIColor *infoColor;           // #38BDF8 cyan
@property (nonatomic, strong, readonly) UIColor *pingColor;           // #38BDF8 cyan
@property (nonatomic, strong, readonly) UIColor *gpuTempColor;        // #FB923C orange
@property (nonatomic, strong, readonly) UIColor *cpuTempColor;        // #F87171 coral red
@property (nonatomic, strong, readonly) UIColor *gpuPowerColor;       // #EAB308 amber

+ (instancetype)themeWithName:(NSString *)name accentHex:(NSString *)accentHex;
+ (UIColor *)colorFromHex:(NSString *)hex fallback:(UIColor *)fallback;

// iOS 8.4-safe typography with CoreText tabular numerals (no iOS 9+ font APIs)
+ (UIFont *)ultraLightFontOfSize:(CGFloat)size;
+ (UIFont *)lightFontOfSize:(CGFloat)size;
+ (UIFont *)regularFontOfSize:(CGFloat)size;
+ (UIFont *)mediumFontOfSize:(CGFloat)size;
+ (UIFont *)boldFontOfSize:(CGFloat)size;
+ (UIFont *)monoFontOfSize:(CGFloat)size;
+ (UIFont *)monoBoldFontOfSize:(CGFloat)size;
+ (UIFont *)tabularLightFontOfSize:(CGFloat)size;
+ (UIFont *)tabularRegularFontOfSize:(CGFloat)size;
+ (UIFont *)tabularMediumFontOfSize:(CGFloat)size;
+ (UIFont *)tabularBoldFontOfSize:(CGFloat)size;

/// Tracked uppercase header attributed string (10.5pt, +0.9pt kerning)
+ (NSAttributedString *)headerAttributedString:(NSString *)text color:(UIColor *)color;

/// Crisp CoreGraphics vector icon rendered to UIImage (play, pause, prev, next, speaker, mute, minus, plus, mic, micoff, headphones, chat, leave, screen, grid, more, music)
+ (UIImage *)vectorIcon:(NSString *)name size:(CGFloat)size color:(UIColor *)color;

@end
