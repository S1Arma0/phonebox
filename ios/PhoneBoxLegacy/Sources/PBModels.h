#import <Foundation/Foundation.h>

@interface PBPairLink : NSObject

@property (nonatomic, copy, readonly) NSString *computerName;
@property (nonatomic, copy, readonly) NSString *fingerprint; // 64 lowercase hex chars
@property (nonatomic, assign, readonly) NSInteger port;
@property (nonatomic, copy, readonly) NSArray *hosts;        // NSString* IPv4 private/Tailscale
@property (nonatomic, copy, readonly) NSString *code;
@property (nonatomic, copy, readonly) NSString *checkCode;   // "A1B2 C3D4"

+ (instancetype)pairLinkWithURLString:(NSString *)urlString;
+ (instancetype)pairLinkWithURL:(NSURL *)url;
+ (NSString *)checkCodeForFingerprint:(NSString *)fingerprint;
+ (BOOL)isLocalAddress:(NSString *)host;
+ (BOOL)isValidFingerprint:(NSString *)fingerprint;
+ (NSString *)cleanFingerprint:(NSString *)raw;
+ (BOOL)isValidPairingCode:(NSString *)code;

@end

@interface PBPairedComputer : NSObject

@property (nonatomic, copy, readonly) NSString *identifier;  // fingerprint (lowercase hex)
@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, copy, readonly) NSArray *hosts;
@property (nonatomic, assign, readonly) NSInteger port;
@property (nonatomic, copy, readonly) NSString *token;
@property (nonatomic, copy, readonly) NSString *fingerprint;
@property (nonatomic, copy, readonly) NSString *checkCode;

- (instancetype)initWithName:(NSString *)name
                       hosts:(NSArray *)hosts
                        port:(NSInteger)port
                       token:(NSString *)token
                 fingerprint:(NSString *)fingerprint;

- (NSDictionary *)toDictionary;
+ (instancetype)fromDictionary:(NSDictionary *)dict;

/// Parses an offline USB pairing URI (phonebox-usb://pair?..., phonebox://usb?...) or raw JSON without Wi-Fi.
+ (instancetype)usbComputerFromImportString:(NSString *)raw errorMessage:(NSString **)errorOut;

@end

// Safe JSON accessors (never crash on NSNull or unexpected types)
FOUNDATION_EXPORT NSDictionary *PBDict(id obj);
FOUNDATION_EXPORT NSArray *PBArray(id obj);
FOUNDATION_EXPORT NSString *PBString(id obj, NSString *fallback);
FOUNDATION_EXPORT NSNumber *PBNumber(id obj);
FOUNDATION_EXPORT double PBDouble(id obj, double fallback);
FOUNDATION_EXPORT NSInteger PBInt(id obj, NSInteger fallback);
FOUNDATION_EXPORT long long PBLongLong(id obj, long long fallback);
FOUNDATION_EXPORT BOOL PBBool(id obj, BOOL fallback);

// Formatting helpers
FOUNDATION_EXPORT NSString *PBFormatBytesPerSec(double bytesPerSec, BOOL useBits);
FOUNDATION_EXPORT NSString *PBFormatDurationMs(long long ms);
FOUNDATION_EXPORT NSString *PBFormatUptime(long long seconds);
FOUNDATION_EXPORT NSString *PBFormatShortTokens(long long tokens);
FOUNDATION_EXPORT NSString *PBFormatTimeRemaining(long long resetsAtEpochSec);
FOUNDATION_EXPORT NSString *PBPercentEncodeQueryValue(NSString *str);
