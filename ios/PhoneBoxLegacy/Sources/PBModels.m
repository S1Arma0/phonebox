#import "PBModels.h"
#import <math.h>

#pragma mark - Safe JSON helpers

NSDictionary *PBDict(id obj) {
    return [obj isKindOfClass:[NSDictionary class]] ? (NSDictionary *)obj : nil;
}

NSArray *PBArray(id obj) {
    return [obj isKindOfClass:[NSArray class]] ? (NSArray *)obj : nil;
}

NSString *PBString(id obj, NSString *fallback) {
    if ([obj isKindOfClass:[NSString class]]) {
        return (NSString *)obj;
    }
    if ([obj isKindOfClass:[NSNumber class]]) {
        return [(NSNumber *)obj stringValue];
    }
    return fallback;
}

NSNumber *PBNumber(id obj) {
    if ([obj isKindOfClass:[NSNumber class]]) {
        return (NSNumber *)obj;
    }
    if ([obj isKindOfClass:[NSString class]]) {
        double v = 0;
        NSScanner *sc = [NSScanner scannerWithString:(NSString *)obj];
        if ([sc scanDouble:&v] && sc.isAtEnd) {
            return @(v);
        }
    }
    return nil;
}

double PBDouble(id obj, double fallback) {
    NSNumber *n = PBNumber(obj);
    if (!n) return fallback;
    double v = [n doubleValue];
    return isfinite(v) ? v : fallback;
}

NSInteger PBInt(id obj, NSInteger fallback) {
    NSNumber *n = PBNumber(obj);
    return n ? [n integerValue] : fallback;
}

long long PBLongLong(id obj, long long fallback) {
    NSNumber *n = PBNumber(obj);
    return n ? [n longLongValue] : fallback;
}

BOOL PBBool(id obj, BOOL fallback) {
    if ([obj isKindOfClass:[NSNumber class]]) {
        return [(NSNumber *)obj boolValue];
    }
    if ([obj isKindOfClass:[NSString class]]) {
        NSString *s = [(NSString *)obj lowercaseString];
        if ([s isEqualToString:@"true"] || [s isEqualToString:@"1"]) return YES;
        if ([s isEqualToString:@"false"] || [s isEqualToString:@"0"]) return NO;
    }
    return fallback;
}

#pragma mark - Formatting helpers

NSString *PBFormatBytesPerSec(double bytesPerSec, BOOL useBits) {
    if (!isfinite(bytesPerSec) || bytesPerSec < 0) bytesPerSec = 0;
    if (useBits) {
        double bps = bytesPerSec * 8.0;
        if (bps >= 1e9) return [NSString stringWithFormat:@"%.1f Gb/s", bps / 1e9];
        if (bps >= 1e6) return [NSString stringWithFormat:@"%.1f Mb/s", bps / 1e6];
        if (bps >= 1e3) return [NSString stringWithFormat:@"%.0f kb/s", bps / 1e3];
        return [NSString stringWithFormat:@"%.0f b/s", bps];
    }
    if (bytesPerSec >= 1024.0 * 1024.0 * 1024.0) return [NSString stringWithFormat:@"%.1f GB/s", bytesPerSec / (1024.0 * 1024.0 * 1024.0)];
    if (bytesPerSec >= 1024.0 * 1024.0) return [NSString stringWithFormat:@"%.1f MB/s", bytesPerSec / (1024.0 * 1024.0)];
    if (bytesPerSec >= 1024.0) return [NSString stringWithFormat:@"%.0f KB/s", bytesPerSec / 1024.0];
    return [NSString stringWithFormat:@"%.0f B/s", bytesPerSec];
}

NSString *PBFormatDurationMs(long long ms) {
    if (ms < 0) ms = 0;
    long long sec = ms / 1000;
    long long h = sec / 3600;
    long long m = (sec % 3600) / 60;
    long long s = sec % 60;
    if (h > 0) {
        return [NSString stringWithFormat:@"%lld:%02lld:%02lld", h, m, s];
    }
    return [NSString stringWithFormat:@"%lld:%02lld", m, s];
}

NSString *PBFormatUptime(long long seconds) {
    if (seconds < 0) seconds = 0;
    long long d = seconds / 86400;
    long long h = (seconds % 86400) / 3600;
    long long m = (seconds % 3600) / 60;
    if (d > 0) return [NSString stringWithFormat:@"%lldd %lldh", d, h];
    if (h > 0) return [NSString stringWithFormat:@"%lldh %lldm", h, m];
    return [NSString stringWithFormat:@"%lldm", m];
}

NSString *PBFormatShortTokens(long long tokens) {
    if (tokens >= 1000000) return [NSString stringWithFormat:@"%.1fM", tokens / 1000000.0];
    if (tokens >= 1000) return [NSString stringWithFormat:@"%.1fk", tokens / 1000.0];
    return [NSString stringWithFormat:@"%lld", tokens];
}

NSString *PBFormatTimeRemaining(long long resetsAtEpochSec) {
    if (resetsAtEpochSec <= 0) return @"";
    // Handle milliseconds if agent sends ms (> 1e12)
    double ts = (resetsAtEpochSec > 100000000000LL) ? (resetsAtEpochSec / 1000.0) : (double)resetsAtEpochSec;
    long long rem = (long long)(ts - [[NSDate date] timeIntervalSince1970]);
    if (rem <= 0) return @"now";
    long long d = rem / 86400;
    long long h = (rem % 86400) / 3600;
    long long m = (rem % 3600) / 60;
    if (d > 0) return [NSString stringWithFormat:@"%lldd %lldh", d, h];
    if (h > 0) return [NSString stringWithFormat:@"%lldh %lldm", h, m];
    return [NSString stringWithFormat:@"%lldm", MAX(1LL, m)];
}

NSString *PBPercentEncodeQueryValue(NSString *str) {
    if (!str) return @"";
    NSMutableCharacterSet *allowed = [NSMutableCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    return [str stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
}

#pragma mark - Query parser (matches PairLink.swift)

static NSString *PBDecodeFormComponent(NSString *raw) {
    NSString *withSpaces = [raw stringByReplacingOccurrencesOfString:@"+" withString:@" "];
    return [withSpaces stringByRemovingPercentEncoding];
}

static NSDictionary *PBParseQueryPairs(NSString *raw) {
    if (!raw || raw.length == 0) return nil;
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    NSArray *parts = [raw componentsSeparatedByString:@"&"];
    for (NSString *part in parts) {
        if (part.length == 0) continue;
        NSRange eq = [part rangeOfString:@"="];
        if (eq.location == NSNotFound) continue;
        NSString *keyRaw = [part substringToIndex:eq.location];
        NSString *valRaw = [part substringFromIndex:eq.location + 1];
        NSString *key = PBDecodeFormComponent(keyRaw);
        NSString *val = PBDecodeFormComponent(valRaw);
        if (!key || !val) return nil;
        result[key] = val;
    }
    return result;
}

#pragma mark - PBPairLink

@interface PBPairLink ()
@property (nonatomic, copy, readwrite) NSString *computerName;
@property (nonatomic, copy, readwrite) NSString *fingerprint;
@property (nonatomic, assign, readwrite) NSInteger port;
@property (nonatomic, copy, readwrite) NSArray *hosts;
@property (nonatomic, copy, readwrite) NSString *code;
@end

@implementation PBPairLink

+ (NSString *)checkCodeForFingerprint:(NSString *)fingerprint {
    if (!fingerprint || fingerprint.length < 8) {
        return [fingerprint uppercaseString] ?: @"";
    }
    NSString *prefix = [[fingerprint substringToIndex:8] uppercaseString];
    return [NSString stringWithFormat:@"%@ %@", [prefix substringToIndex:4], [prefix substringFromIndex:4]];
}

- (NSString *)checkCode {
    return [PBPairLink checkCodeForFingerprint:self.fingerprint];
}

+ (BOOL)isLocalAddress:(NSString *)host {
    if (![host isKindOfClass:[NSString class]]) return NO;
    NSArray *parts = [host componentsSeparatedByString:@"."];
    if (parts.count != 4) return NO;
    int octets[4] = {0, 0, 0, 0};
    for (int i = 0; i < 4; i++) {
        NSString *p = parts[i];
        if (p.length < 1 || p.length > 3) return NO;
        for (NSUInteger j = 0; j < p.length; j++) {
            unichar c = [p characterAtIndex:j];
            if (c < '0' || c > '9') return NO;
        }
        int val = [p intValue];
        if (val < 0 || val > 255) return NO;
        octets[i] = val;
    }
    return octets[0] == 10
        || (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31)
        || (octets[0] == 192 && octets[1] == 168)
        || (octets[0] == 100 && octets[1] >= 64 && octets[1] <= 127);
}

+ (NSString *)cleanFingerprint:(NSString *)raw {
    if (![raw isKindOfClass:[NSString class]]) return @"";
    NSMutableString *out = [NSMutableString stringWithCapacity:64];
    for (NSUInteger i = 0; i < raw.length; i++) {
        unichar c = [raw characterAtIndex:i];
        if (c == ' ' || c == ':' || c == '-' || c == '\t' || c == '\r' || c == '\n') continue;
        [out appendFormat:@"%C", c];
    }
    return [out lowercaseString];
}

+ (BOOL)isValidFingerprint:(NSString *)value {
    if (![value isKindOfClass:[NSString class]] || value.length != 64) return NO;
    for (NSUInteger i = 0; i < value.length; i++) {
        unichar c = [value characterAtIndex:i];
        BOOL hex = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
        if (!hex) return NO;
    }
    return YES;
}

+ (BOOL)isValidPairingCode:(NSString *)value {
    if (![value isKindOfClass:[NSString class]]) return NO;
    if (value.length < 16 || value.length > 64) return NO;
    for (NSUInteger i = 0; i < value.length; i++) {
        unichar c = [value characterAtIndex:i];
        BOOL ok = (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '-' || c == '_';
        if (!ok) return NO;
    }
    return YES;
}

+ (NSString *)cleanName:(NSString *)raw {
    if (!raw) return @"";
    NSMutableString *out = [NSMutableString stringWithCapacity:MIN(raw.length, (NSUInteger)64)];
    for (NSUInteger i = 0; i < raw.length && out.length < 64; i++) {
        unichar c = [raw characterAtIndex:i];
        if (c >= 0x20 && c != 0x7F) {
            [out appendFormat:@"%C", c];
        }
    }
    return [out stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

+ (instancetype)pairLinkWithURLString:(NSString *)urlString {
    if (![urlString isKindOfClass:[NSString class]]) return nil;
    NSString *trimmed = [urlString stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) return nil;
    NSURL *url = [NSURL URLWithString:trimmed];
    if (!url) return nil;
    return [self pairLinkWithURL:url];
}

+ (instancetype)pairLinkWithURL:(NSURL *)url {
    if (!url) return nil;
    NSURLComponents *comp = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    if (!comp) return nil;
    NSString *scheme = [comp.scheme lowercaseString] ?: @"";
    NSString *host = [comp.host lowercaseString] ?: @"";

    NSString *raw = nil;
    if ([scheme isEqualToString:@"https"] && [host isEqualToString:@"ersinkoc.github.io"] && [comp.path hasPrefix:@"/phonebox/pair"]) {
        raw = comp.percentEncodedFragment;
    } else if ([scheme isEqualToString:@"phonebox"] && [host isEqualToString:@"pair"]) {
        raw = comp.percentEncodedQuery;
    } else {
        return nil;
    }

    NSDictionary *fields = PBParseQueryPairs(raw);
    if (!fields) return nil;
    if (![fields[@"v"] isEqualToString:@"1"]) return nil;

    NSString *fp = fields[@"fp"];
    if (![self isValidFingerprint:fp]) return nil;

    NSString *portStr = fields[@"port"];
    NSInteger port = [portStr integerValue];
    if (!portStr || port < 1 || port > 65535) return nil;

    NSString *code = fields[@"c"];
    if (![self isValidPairingCode:code]) return nil;

    NSString *hostsStr = fields[@"h"] ?: @"";
    NSMutableArray *hosts = [NSMutableArray array];
    for (NSString *entry in [hostsStr componentsSeparatedByString:@","]) {
        NSString *h = [entry stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([self isLocalAddress:h] && ![hosts containsObject:h]) {
            [hosts addObject:h];
            if (hosts.count >= 8) break;
        }
    }
    if (hosts.count == 0) return nil;

    NSString *name = [self cleanName:fields[@"pc"]];
    if (name.length == 0) name = @"Computer";

    PBPairLink *link = [[PBPairLink alloc] init];
    link.computerName = name;
    link.fingerprint = [fp lowercaseString];
    link.port = port;
    link.hosts = [hosts copy];
    link.code = code;
    return link;
}

@end

#pragma mark - PBPairedComputer

@interface PBPairedComputer ()
@property (nonatomic, copy, readwrite) NSString *name;
@property (nonatomic, copy, readwrite) NSArray *hosts;
@property (nonatomic, assign, readwrite) NSInteger port;
@property (nonatomic, copy, readwrite) NSString *token;
@property (nonatomic, copy, readwrite) NSString *fingerprint;
@end

@implementation PBPairedComputer

- (instancetype)initWithName:(NSString *)name
                       hosts:(NSArray *)hosts
                        port:(NSInteger)port
                       token:(NSString *)token
                 fingerprint:(NSString *)fingerprint {
    self = [super init];
    if (self) {
        _name = [name copy] ?: @"Computer";
        _hosts = [hosts copy] ?: @[];
        _port = port;
        _token = [token copy] ?: @"";
        _fingerprint = [[fingerprint lowercaseString] copy] ?: @"";
    }
    return self;
}

- (NSString *)identifier {
    return self.fingerprint;
}

- (NSString *)checkCode {
    return [PBPairLink checkCodeForFingerprint:self.fingerprint];
}

- (NSDictionary *)toDictionary {
    return @{
        @"name": self.name ?: @"Computer",
        @"hosts": self.hosts ?: @[],
        @"port": @(self.port),
        @"token": self.token ?: @"",
        @"fingerprint": self.fingerprint ?: @""
    };
}

+ (instancetype)fromDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;
    NSString *name = PBString(dict[@"name"], PBString(dict[@"pc"], @"PC (USB)"));
    if (name.length == 0) name = @"PC (USB)";
    NSArray *rawHosts = PBArray(dict[@"hosts"]);
    NSMutableArray *hosts = [NSMutableArray array];
    for (id item in rawHosts) {
        if ([item isKindOfClass:[NSString class]] && [PBPairLink isLocalAddress:(NSString *)item]) {
            [hosts addObject:item];
        }
    }
    NSInteger port = PBInt(dict[@"port"], 8766);
    if (port == 0) port = 8766;
    NSString *token = [PBString(dict[@"token"], PBString(dict[@"t"], @"")) stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *fp = [PBPairLink cleanFingerprint:PBString(dict[@"fingerprint"], PBString(dict[@"fp"], @""))];
    // hosts may be empty for pure-USB pairings (zero Wi-Fi required!)
    if (port < 1 || port > 65535 || token.length == 0 || ![PBPairLink isValidFingerprint:fp]) {
        return nil;
    }
    return [[PBPairedComputer alloc] initWithName:name hosts:hosts port:port token:token fingerprint:fp];
}

+ (instancetype)usbComputerFromImportString:(NSString *)raw errorMessage:(NSString **)errorOut {
    if (errorOut) *errorOut = nil;
    if (![raw isKindOfClass:[NSString class]]) return nil;
    NSString *trimmed = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) return nil;

    // Format 1: JSON object or pairings.json array
    if ([trimmed hasPrefix:@"{"] || [trimmed hasPrefix:@"["]) {
        NSData *data = [trimmed dataUsingEncoding:NSUTF8StringEncoding];
        id parsed = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSDictionary *dict = PBDict(parsed);
        if (!dict && PBArray(parsed).count > 0) {
            dict = PBDict(PBArray(parsed)[0]);
        }
        PBPairedComputer *pc = [PBPairedComputer fromDictionary:dict];
        if (!pc && errorOut) {
            *errorOut = @"JSON unvollständig: token und 64-stelliger SHA-256 fingerprint erforderlich.";
        }
        return pc;
    }

    // Format 2: phonebox-usb://pair?... or phonebox://usb?... or https://ersinkoc.github.io/phonebox/usb/#...
    NSURL *url = [NSURL URLWithString:trimmed];
    if (!url) return nil;
    NSURLComponents *comp = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    if (!comp) return nil;
    NSString *scheme = [comp.scheme lowercaseString] ?: @"";
    NSString *host = [comp.host lowercaseString] ?: @"";

    BOOL isUsbURI = [scheme isEqualToString:@"phonebox-usb"]
                 || ([scheme isEqualToString:@"phonebox"] && [host isEqualToString:@"usb"])
                 || ([scheme isEqualToString:@"https"] && [host isEqualToString:@"ersinkoc.github.io"] && [comp.path hasPrefix:@"/phonebox/usb"]);
    if (!isUsbURI) return nil;

    NSString *paramRaw = comp.percentEncodedQuery.length > 0 ? comp.percentEncodedQuery : comp.percentEncodedFragment;
    NSDictionary *fields = PBParseQueryPairs(paramRaw);
    if (!fields) {
        if (errorOut) *errorOut = @"USB-Link enthält keine gültigen Parameter.";
        return nil;
    }

    NSString *token = [(fields[@"token"] ?: fields[@"t"] ?: @"") stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (token.length == 0) {
        if (errorOut) *errorOut = @"Token fehlt im USB-Link (token=...).";
        return nil;
    }

    NSString *fp = [PBPairLink cleanFingerprint:(fields[@"fp"] ?: fields[@"fingerprint"] ?: @"")];
    if (![PBPairLink isValidFingerprint:fp]) {
        if (errorOut) *errorOut = @"SHA-256 Fingerabdruck im USB-Link muss genau 64 Hex-Zeichen haben.";
        return nil;
    }

    NSInteger port = fields[@"port"] ? [fields[@"port"] integerValue] : 8766;
    if (port < 1 || port > 65535) port = 8766;

    NSString *name = [PBPairLink cleanName:(fields[@"pc"] ?: fields[@"name"] ?: @"")];
    if (name.length == 0) name = @"PC (USB)";

    NSMutableArray *hosts = [NSMutableArray array];
    NSString *hostsStr = fields[@"h"] ?: fields[@"hosts"] ?: @"";
    for (NSString *entry in [hostsStr componentsSeparatedByString:@","]) {
        NSString *h = [entry stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([PBPairLink isLocalAddress:h] && ![hosts containsObject:h]) {
            [hosts addObject:h];
            if (hosts.count >= 8) break;
        }
    }

    return [[PBPairedComputer alloc] initWithName:name hosts:hosts port:port token:token fingerprint:fp];
}

@end
