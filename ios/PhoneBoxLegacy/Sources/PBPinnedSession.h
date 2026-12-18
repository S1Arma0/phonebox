#import <Foundation/Foundation.h>

typedef void (^PBPinnedDataCompletion)(NSHTTPURLResponse *response, NSData *data, NSError *error);

/// Ephemeral NSURLSession that accepts ONLY a single TLS leaf certificate matching a SHA-256 DER pin.
/// 100% compatible with iOS 8.4.1 (uses SecTrustGetCertificateAtIndex + CommonCrypto CC_SHA256).
@interface PBPinnedSession : NSObject

@property (nonatomic, assign, readonly) BOOL sawCertificateMismatch;

- (instancetype)initWithPin:(NSString *)sha256HexPin timeout:(NSTimeInterval)timeout;
- (void)resetMismatch;
- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request
                                   completion:(PBPinnedDataCompletion)completion;
- (void)cancelNonLoopbackTasks;
- (void)invalidate;

+ (NSString *)sha256HexOfData:(NSData *)data;
+ (BOOL)constantTimeEqualString:(NSString *)a toString:(NSString *)b;

@end
