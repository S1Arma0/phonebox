#import <UIKit/UIKit.h>

@interface PBTheme : NSObject

@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, strong, readonly) UIColor *backgroundColor;
@property (nonatomic, strong, readonly) UIColor *cardColor;
@property (nonatomic, strong, readonly) UIColor *cardHighlightColor;
@property (nonatomic, strong, readonly) UIColor *borderColor;
@property (nonatomic, strong, readonly) UIColor *textColor;
@property (nonatomic, strong, readonly) UIColor *mutedColor;
@property (nonatomic, strong, readonly) UIColor *dimColor;
@property (nonatomic, strong, readonly) UIColor *accentColor;

// Metric palette matching android/app/src/main/assets/www/style.css
@property (nonatomic, strong, readonly) UIColor *cpuColor;
@property (nonatomic, strong, readonly) UIColor *gpuColor;
@property (nonatomic, strong, readonly) UIColor *ramColor;
@property (nonatomic, strong, readonly) UIColor *swapColor;
@property (nonatomic, strong, readonly) UIColor *netColor;
@property (nonatomic, strong, readonly) UIColor *upColor;
@property (nonatomic, strong, readonly) UIColor *okColor;
@property (nonatomic, strong, readonly) UIColor *errColor;
@property (nonatomic, strong, readonly) UIColor *warnColor;
@property (nonatomic, strong, readonly) UIColor *infoColor;
@property (nonatomic, strong, readonly) UIColor *pingColor;
@property (nonatomic, strong, readonly) UIColor *gpuTempColor;
@property (nonatomic, strong, readonly) UIColor *cpuTempColor;
@property (nonatomic, strong, readonly) UIColor *gpuPowerColor;

+ (instancetype)themeWithName:(NSString *)name accentHex:(NSString *)accentHex;
+ (UIColor *)colorFromHex:(NSString *)hex fallback:(UIColor *)fallback;

// iOS 8.4-safe font helpers (no iOS 9+ monospacedDigitSystemFontOfSize / systemFontOfSize:weight:)
+ (UIFont *)regularFontOfSize:(CGFloat)size;
+ (UIFont *)mediumFontOfSize:(CGFloat)size;
+ (UIFont *)boldFontOfSize:(CGFloat)size;
+ (UIFont *)lightFontOfSize:(CGFloat)size;
+ (UIFont *)monoFontOfSize:(CGFloat)size;
+ (UIFont *)monoBoldFontOfSize:(CGFloat)size;

@end
