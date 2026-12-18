#import "PBPinnedSession.h"
#import <Security/Security.h>
#import <CommonCrypto/CommonDigest.h>

@interface PBPinnedSession () <NSURLSessionDelegate, NSURLSessionTaskDelegate>
@property (nonatomic, copy) NSString *pin;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSLock *lock;
@property (nonatomic, assign) BOOL mismatchFlag;
@end

@implementation PBPinnedSession

- (instancetype)initWithPin:(NSString *)sha256HexPin timeout:(NSTimeInterval)timeout {
    self = [super init];
    if (self) {
        _pin = [[sha256HexPin lowercaseString] copy] ?: @"";
        _lock = [[NSLock alloc] init];
        _mismatchFlag = NO;

        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForRequest = timeout > 0 ? timeout : 8.0;
        cfg.timeoutIntervalForResource = MAX(timeout, 30.0);
        cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        cfg.HTTPShouldSetCookies = NO;
        cfg.HTTPCookieStorage = nil;
        cfg.URLCache = nil;
        cfg.HTTPMaximumConnectionsPerHost = 4;

        NSOperationQueue *delegateQueue = [[NSOperationQueue alloc] init];
        delegateQueue.maxConcurrentOperationCount = 4;
        _session = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:delegateQueue];
    }
    return self;
}

- (void)dealloc {
    [_session invalidateAndCancel];
}

- (BOOL)sawCertificateMismatch {
    [self.lock lock];
    BOOL v = self.mismatchFlag;
    [self.lock unlock];
    return v;
}

- (void)resetMismatch {
    [self.lock lock];
    self.mismatchFlag = NO;
    [self.lock unlock];
}

- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request
                                   completion:(PBPinnedDataCompletion)completion {
    NSURLSessionDataTask *task = [self.session dataTaskWithRequest:request
                                                 completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        if (completion) {
            completion(http, data, error);
        }
    }];
    [task resume];
    return task;
}

- (void)cancelNonLoopbackTasks {
    [self.session getTasksWithCompletionHandler:^(NSArray *dataTasks, NSArray *uploadTasks, NSArray *downloadTasks) {
        for (NSURLSessionTask *task in dataTasks) {
            NSString *host = task.originalRequest.URL.host;
            if (![host isEqualToString:@"127.0.0.1"] && ![host isEqualToString:@"localhost"]) {
                [task cancel];
            }
        }
    }];
}

- (void)invalidate {
    [self.session invalidateAndCancel];
}

#pragma mark - TLS Pinning (iOS 8.4 compatible)

- (void)URLSession:(NSURLSession *)session
didReceiveChallenge:(NSURLAuthenticationChallenge *)challenge
 completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential *))completionHandler {
    if (![challenge.protectionSpace.authenticationMethod isEqualToString:NSURLAuthenticationMethodServerTrust]) {
        completionHandler(NSURLSessionAuthChallengeCancelAuthenticationChallenge, nil);
        return;
    }

    SecTrustRef trust = challenge.protectionSpace.serverTrust;
    if (!trust || SecTrustGetCertificateCount(trust) < 1) {
        completionHandler(NSURLSessionAuthChallengeCancelAuthenticationChallenge, nil);
        return;
    }

    // SecTrustGetCertificateAtIndex is the standard iOS 8 API (SecTrustCopyCertificateChain is iOS 15+)
    SecCertificateRef leaf = SecTrustGetCertificateAtIndex(trust, 0);
    if (!leaf) {
        completionHandler(NSURLSessionAuthChallengeCancelAuthenticationChallenge, nil);
        return;
    }

    NSData *der = (__bridge_transfer NSData *)SecCertificateCopyData(leaf);
    NSString *fp = [PBPinnedSession sha256HexOfData:der];
    if (!fp || ![PBPinnedSession constantTimeEqualString:fp toString:self.pin]) {
        [self.lock lock];
        self.mismatchFlag = YES;
        [self.lock unlock];
        completionHandler(NSURLSessionAuthChallengeCancelAuthenticationChallenge, nil);
        return;
    }

    NSURLCredential *cred = [NSURLCredential credentialForTrust:trust];
    completionHandler(NSURLSessionAuthChallengeUseCredential, cred);
}

// Refuse HTTP redirects (matches Android & iOS 15+ PhoneBox security policy)
- (void)URLSession:(NSURLSession *)session
              task:(NSURLSessionTask *)task
willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request
 completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(nil);
}

#pragma mark - Crypto Helpers

+ (NSString *)sha256HexOfData:(NSData *)data {
    if (!data || data.length == 0) return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", digest[i]];
    }
    return hex;
}

+ (BOOL)constantTimeEqualString:(NSString *)a toString:(NSString *)b {
    if (!a || !b) return NO;
    NSData *da = [a dataUsingEncoding:NSUTF8StringEncoding];
    NSData *db = [b dataUsingEncoding:NSUTF8StringEncoding];
    if (da.length != db.length || da.length == 0) return NO;
    const uint8_t *ba = (const uint8_t *)da.bytes;
    const uint8_t *bb = (const uint8_t *)db.bytes;
    uint8_t diff = 0;
    for (NSUInteger i = 0; i < da.length; i++) {
        diff |= (ba[i] ^ bb[i]);
    }
    return diff == 0;
}

@end
