#import "PBAgentClient.h"
#import "PBPinnedSession.h"
#import "PBPairingStore.h"

@interface PBAgentClient ()
@property (nonatomic, strong, readwrite) PBPairedComputer *computer;
@property (nonatomic, strong) PBPinnedSession *pinnedSession;
@property (nonatomic, strong, readwrite) PBUSBLink *usbLink;
@property (nonatomic, assign, readwrite) BOOL isUsingUSB;
@end

@implementation PBAgentClient

- (instancetype)initWithComputer:(PBPairedComputer *)computer {
    self = [super init];
    if (self) {
        _computer = computer;
        _pinnedSession = [[PBPinnedSession alloc] initWithPin:computer.fingerprint timeout:8.0];
        _usbLink = [[PBUSBLink alloc] initWithToken:computer.token];
    }
    return self;
}

- (void)dealloc {
    [_usbLink stop];
    [_pinnedSession invalidate];
}

- (void)startUSB {
    [self.usbLink start];
}

- (void)stopUSB {
    [self.usbLink stop];
}

- (void)invalidate {
    [self.usbLink stop];
    [self.pinnedSession invalidate];
}

#pragma mark - Pairing Claim (POST /api/pair/claim)

+ (void)claimPairLink:(PBPairLink *)link completion:(PBPairClaimCompletion)completion {
    if (!link) {
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, @"Ungültiger Pairing-Link.");
            });
        }
        return;
    }

    PBPinnedSession *pinned = [[PBPinnedSession alloc] initWithPin:link.fingerprint timeout:8.0];
    [self claimPairLink:link
                session:pinned
              hostIndex:0
              lastError:nil
             completion:completion];
}

+ (void)claimPairLink:(PBPairLink *)link
              session:(PBPinnedSession *)pinned
            hostIndex:(NSUInteger)idx
            lastError:(NSString *)lastError
           completion:(PBPairClaimCompletion)completion {
    NSArray *hosts = link.hosts;
    if (idx >= hosts.count) {
        [pinned invalidate];
        NSString *msg = lastError ?: [NSString stringWithFormat:
            @"%@ konnte unter %@ nicht erreicht werden. Prüfe, ob beide Geräte im selben WLAN sind und Wi-Fi-Pairing im Agent aktiv ist.",
            link.computerName, [hosts componentsJoinedByString:@", "]];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(nil, msg);
        });
        return;
    }

    PBPairingStore *store = [PBPairingStore sharedStore];
    NSString *host = hosts[idx];
    NSString *urlStr = [NSString stringWithFormat:@"https://%@:%ld/api/pair/claim", host, (long)link.port];
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) {
        [self claimPairLink:link session:pinned hostIndex:idx + 1 lastError:lastError completion:completion];
        return;
    }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 8.0;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:store.deviceModel forHTTPHeaderField:@"X-PhoneBox-Model"];
    [req setValue:store.appVersion forHTTPHeaderField:@"X-PhoneBox-App"];
    [req setValue:@"ios" forHTTPHeaderField:@"X-PhoneBox-Platform"];
    [req setValue:store.deviceID forHTTPHeaderField:@"X-PhoneBox-Device"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{ @"code": link.code } options:0 error:nil];

    [pinned resetMismatch];
    [pinned dataTaskWithRequest:req completion:^(NSHTTPURLResponse *response, NSData *data, NSError *error) {
        if (error || !response) {
            NSString *err = pinned.sawCertificateMismatch
                ? [NSString stringWithFormat:@"Das Zertifikat von %@ stimmt nicht mit dem Fingerabdruck aus dem QR-Code überein.", link.computerName]
                : lastError;
            [self claimPairLink:link session:pinned hostIndex:idx + 1 lastError:err completion:completion];
            return;
        }

        if (response.statusCode == 403) {
            [pinned invalidate];
            NSString *msg = [NSString stringWithFormat:
                @"%@ hat den Einmal-Code abgelehnt (abgelaufen oder bereits verwendet). Bitte Pairing am PC neu starten.",
                link.computerName];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(nil, msg);
            });
            return;
        }

        if (response.statusCode != 200) {
            NSString *err = [NSString stringWithFormat:@"%@ antwortete mit HTTP %ld.", link.computerName, (long)response.statusCode];
            [self claimPairLink:link session:pinned hostIndex:idx + 1 lastError:err completion:completion];
            return;
        }

        NSDictionary *json = PBDict([NSJSONSerialization JSONObjectWithData:data options:0 error:nil]);
        NSString *fp = [PBString(json[@"fingerprint"], @"") lowercaseString];
        NSString *token = PBString(json[@"token"], @"");
        NSInteger port = PBInt(json[@"port"], link.port);

        if (![PBPinnedSession constantTimeEqualString:fp toString:link.fingerprint]) {
            [pinned invalidate];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(nil, @"Fingerabdruck in der Pairing-Antwort stimmt nicht überein. Abgebrochen.");
            });
            return;
        }

        if (token.length == 0 || port < 1 || port > 65535) {
            [pinned invalidate];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(nil, @"Unvollständige Pairing-Antwort vom PC.");
            });
            return;
        }

        NSMutableArray *acceptedHosts = [NSMutableArray array];
        for (id h in PBArray(json[@"hosts"])) {
            if ([h isKindOfClass:[NSString class]] && [PBPairLink isLocalAddress:(NSString *)h]) {
                [acceptedHosts addObject:h];
            }
        }
        NSArray *finalHosts = acceptedHosts.count > 0 ? acceptedHosts : link.hosts;

        PBPairedComputer *pc = [[PBPairedComputer alloc] initWithName:link.computerName
                                                                hosts:finalHosts
                                                                 port:port
                                                                token:token
                                                          fingerprint:fp];
        [pinned invalidate];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(pc, nil);
        });
    }];
}

#pragma mark - Authenticated Requests (USB first, then Wi-Fi/Tailscale)

- (NSArray *)candidateEndpoints {
    NSMutableArray *list = [NSMutableArray arrayWithCapacity:self.computer.hosts.count + 1];
    if (self.usbLink.isConnected) {
        [list addObject:@{ @"host": @"127.0.0.1", @"port": @(PBUSBProxyPort), @"usb": @YES }];
    }
    for (NSString *host in self.computer.hosts) {
        [list addObject:@{ @"host": host, @"port": @(self.computer.port), @"usb": @NO }];
    }
    return list;
}

- (void)applyHeadersToRequest:(NSMutableURLRequest *)req {
    PBPairingStore *store = [PBPairingStore sharedStore];
    [req setValue:[NSString stringWithFormat:@"Bearer %@", self.computer.token] forHTTPHeaderField:@"Authorization"];
    [req setValue:@"1" forHTTPHeaderField:@"X-PhoneBox-Panel"];
    [req setValue:@"ios" forHTTPHeaderField:@"X-PhoneBox-Platform"];
    [req setValue:store.appVersion forHTTPHeaderField:@"X-PhoneBox-App"];
    [req setValue:store.deviceID forHTTPHeaderField:@"X-PhoneBox-Device"];
    [req setValue:store.deviceModel forHTTPHeaderField:@"X-PhoneBox-Model"];
}

- (void)sendMethod:(NSString *)method
      pathAndQuery:(NSString *)pathAndQuery
              body:(NSData *)body
       contentType:(NSString *)contentType
        completion:(PBDataCompletion)completion {
    NSString *upper = [method uppercaseString];
    if ((![upper isEqualToString:@"GET"] && ![upper isEqualToString:@"POST"]) || ![pathAndQuery hasPrefix:@"/"]) {
        if (completion) completion(0, nil, nil, [NSError errorWithDomain:@"PBClient" code:400 userInfo:nil]);
        return;
    }

    [self tryEndpoints:[self candidateEndpoints]
                 index:0
                method:upper
          pathAndQuery:pathAndQuery
                  body:body
           contentType:contentType
             lastError:nil
            completion:completion];
}

- (void)tryEndpoints:(NSArray *)endpoints
               index:(NSUInteger)idx
              method:(NSString *)upper
        pathAndQuery:(NSString *)pathAndQuery
                body:(NSData *)body
         contentType:(NSString *)contentType
           lastError:(NSError *)lastErr
          completion:(PBDataCompletion)completion {
    if (idx >= endpoints.count) {
        if (completion) completion(0, nil, nil, lastErr);
        return;
    }

    NSDictionary *ep = endpoints[idx];
    NSString *host = ep[@"host"];
    NSInteger port = [ep[@"port"] integerValue];
    BOOL viaUSB = [ep[@"usb"] boolValue];

    NSString *urlStr = [NSString stringWithFormat:@"https://%@:%ld%@", host, (long)port, pathAndQuery];
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) {
        [self tryEndpoints:endpoints index:idx + 1 method:upper pathAndQuery:pathAndQuery body:body contentType:contentType lastError:lastErr completion:completion];
        return;
    }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = upper;
    req.timeoutInterval = [upper isEqualToString:@"POST"] ? 25.0 : 8.0;
    [self applyHeadersToRequest:req];
    if (contentType) [req setValue:contentType forHTTPHeaderField:@"Content-Type"];
    if (body) req.HTTPBody = body;

    __weak typeof(self) weakSelf = self;
    [self.pinnedSession dataTaskWithRequest:req completion:^(NSHTTPURLResponse *response, NSData *data, NSError *error) {
        PBAgentClient *strongSelf = weakSelf;
        if (!strongSelf) {
            if (completion) completion(0, nil, nil, error);
            return;
        }

        if (!error && response) {
            strongSelf.isUsingUSB = viaUSB;
            if (completion) {
                completion(response.statusCode, response.allHeaderFields[@"Content-Type"], data, nil);
            }
            return;
        }

        // Never retry POST commands on another host unless TCP connection could not even be opened
        if ([upper isEqualToString:@"POST"]) {
            BOOL canRetry = (error.code == NSURLErrorCannotConnectToHost || error.code == NSURLErrorCannotFindHost);
            if (!canRetry) {
                if (completion) completion(0, nil, nil, error);
                return;
            }
        }

        [strongSelf tryEndpoints:endpoints
                           index:idx + 1
                          method:upper
                    pathAndQuery:pathAndQuery
                            body:body
                     contentType:contentType
                       lastError:error
                      completion:completion];
    }];
}

- (void)getData:(NSString *)pathAndQuery completion:(PBDataCompletion)completion {
    [self sendMethod:@"GET" pathAndQuery:pathAndQuery body:nil contentType:nil completion:completion];
}

- (void)getJSON:(NSString *)pathAndQuery completion:(PBJSONCompletion)completion {
    [self sendMethod:@"GET" pathAndQuery:pathAndQuery body:nil contentType:nil completion:^(NSInteger status, NSString *ct, NSData *data, NSError *error) {
        if (error || status == 0) {
            if (completion) completion(status, nil, error);
            return;
        }
        id parsed = (data.length > 0) ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (completion) completion(status, parsed, nil);
    }];
}

- (void)postJSON:(NSString *)pathAndQuery body:(NSDictionary *)body completion:(PBJSONCompletion)completion {
    NSData *payload = body ? [NSJSONSerialization dataWithJSONObject:body options:0 error:nil] : nil;
    NSString *ct = payload ? @"application/json" : nil;
    [self sendMethod:@"POST" pathAndQuery:pathAndQuery body:payload contentType:ct completion:^(NSInteger status, NSString *respCt, NSData *data, NSError *error) {
        if (error || status == 0) {
            if (completion) completion(status, nil, error);
            return;
        }
        id parsed = (data.length > 0) ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (completion) completion(status, parsed, nil);
    }];
}

@end
