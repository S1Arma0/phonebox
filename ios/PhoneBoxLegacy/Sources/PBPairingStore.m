#import "PBPairingStore.h"
#import <Security/Security.h>
#import <sys/utsname.h>
#import <sys/stat.h>

static NSString * const PBKeychainService = @"net.oxog.phonebox.legacy";
static NSString * const PBKeychainAccount = @"pairings.v1";
static NSString * const PBDeviceIDDefaultsKey = @"pb_legacy_device_id";
static NSString * const PBActiveIDDefaultsKey = @"pb_legacy_active_id";

@interface PBPairingStore ()
@property (nonatomic, strong) NSMutableArray *mutableComputers;
@property (nonatomic, copy) NSString *activeID;
@property (nonatomic, copy, readwrite) NSString *deviceID;
@property (nonatomic, copy, readwrite) NSString *deviceModel;
@property (nonatomic, copy, readwrite) NSString *appVersion;
@end

@implementation PBPairingStore

+ (instancetype)sharedStore {
    static PBPairingStore *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[PBPairingStore alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _mutableComputers = [NSMutableArray array];
        _deviceID = [self loadOrCreateDeviceID];
        _deviceModel = [self readHardwareModel];
        _appVersion = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"0.1.0";
        _activeID = [[NSUserDefaults standardUserDefaults] stringForKey:PBActiveIDDefaultsKey];
        [self loadFromStorage];
    }
    return self;
}

- (NSArray *)computers {
    return [self.mutableComputers copy];
}

- (PBPairedComputer *)activeComputer {
    if (self.mutableComputers.count == 0) return nil;
    if (self.activeID.length > 0) {
        for (PBPairedComputer *c in self.mutableComputers) {
            if ([c.identifier isEqualToString:self.activeID]) {
                return c;
            }
        }
    }
    return self.mutableComputers[0];
}

- (void)saveComputer:(PBPairedComputer *)computer makeActive:(BOOL)makeActive {
    if (!computer) return;
    NSUInteger idx = NSNotFound;
    for (NSUInteger i = 0; i < self.mutableComputers.count; i++) {
        PBPairedComputer *existing = self.mutableComputers[i];
        if ([existing.identifier isEqualToString:computer.identifier]) {
            idx = i;
            break;
        }
    }
    if (idx != NSNotFound) {
        self.mutableComputers[idx] = computer;
    } else {
        [self.mutableComputers addObject:computer];
    }
    if (makeActive || self.activeID.length == 0) {
        self.activeID = computer.identifier;
        [[NSUserDefaults standardUserDefaults] setObject:self.activeID forKey:PBActiveIDDefaultsKey];
        [[NSUserDefaults standardUserDefaults] synchronize];
    }
    [self persistToStorage];
}

- (void)selectComputerWithID:(NSString *)identifier {
    if (identifier.length == 0) return;
    for (PBPairedComputer *c in self.mutableComputers) {
        if ([c.identifier isEqualToString:identifier]) {
            self.activeID = c.identifier;
            [[NSUserDefaults standardUserDefaults] setObject:self.activeID forKey:PBActiveIDDefaultsKey];
            [[NSUserDefaults standardUserDefaults] synchronize];
            return;
        }
    }
}

- (void)removeComputerWithID:(NSString *)identifier {
    if (identifier.length == 0) return;
    for (NSInteger i = (NSInteger)self.mutableComputers.count - 1; i >= 0; i--) {
        PBPairedComputer *c = self.mutableComputers[(NSUInteger)i];
        if ([c.identifier isEqualToString:identifier]) {
            [self.mutableComputers removeObjectAtIndex:(NSUInteger)i];
        }
    }
    if ([self.activeID isEqualToString:identifier]) {
        PBPairedComputer *next = self.mutableComputers.firstObject;
        self.activeID = next.identifier;
        if (self.activeID) {
            [[NSUserDefaults standardUserDefaults] setObject:self.activeID forKey:PBActiveIDDefaultsKey];
        } else {
            [[NSUserDefaults standardUserDefaults] removeObjectForKey:PBActiveIDDefaultsKey];
        }
        [[NSUserDefaults standardUserDefaults] synchronize];
    }
    [self persistToStorage];
}

- (void)forgetAll {
    [self.mutableComputers removeAllObjects];
    self.activeID = nil;
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PBActiveIDDefaultsKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self deleteKeychainData];
    NSString *fallbackPath = [self fallbackStoragePath];
    if (fallbackPath) {
        [[NSFileManager defaultManager] removeItemAtPath:fallbackPath error:nil];
    }
}

#pragma mark - Keychain + Jailbreak Fallback Storage

- (NSString *)fallbackStoragePath {
    NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    NSString *base = dirs.firstObject;
    if (!base) return nil;
    NSString *dir = [base stringByAppendingPathComponent:@"PhoneBoxLegacy"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES
                                               attributes:@{ NSFilePosixPermissions: @(0700) }
                                                    error:nil];
    return [dir stringByAppendingPathComponent:@"pairings.json"];
}

- (NSData *)readKeychainData {
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: PBKeychainService,
        (__bridge id)kSecAttrAccount: PBKeychainAccount,
        (__bridge id)kSecReturnData: @YES,
        (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne
    };
    CFTypeRef result = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    if (status == errSecSuccess && result != NULL) {
        return (__bridge_transfer NSData *)result;
    }
    return nil;
}

- (BOOL)writeKeychainData:(NSData *)data {
    [self deleteKeychainData];
    NSDictionary *item = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: PBKeychainService,
        (__bridge id)kSecAttrAccount: PBKeychainAccount,
        (__bridge id)kSecAttrAccessible: (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        (__bridge id)kSecValueData: data
    };
    OSStatus status = SecItemAdd((__bridge CFDictionaryRef)item, NULL);
    return (status == errSecSuccess);
}

- (void)deleteKeychainData {
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: PBKeychainService,
        (__bridge id)kSecAttrAccount: PBKeychainAccount
    };
    SecItemDelete((__bridge CFDictionaryRef)query);
}

- (void)loadFromStorage {
    NSData *data = [self readKeychainData];
    if (!data) {
        NSString *path = [self fallbackStoragePath];
        if (path) {
            data = [NSData dataWithContentsOfFile:path];
        }
    }
    if (!data || data.length == 0) return;

    id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    NSArray *list = PBArray(parsed);
    [self.mutableComputers removeAllObjects];
    for (id item in list) {
        PBPairedComputer *c = [PBPairedComputer fromDictionary:PBDict(item)];
        if (c) [self.mutableComputers addObject:c];
    }
}

- (void)persistToStorage {
    NSMutableArray *arr = [NSMutableArray arrayWithCapacity:self.mutableComputers.count];
    for (PBPairedComputer *c in self.mutableComputers) {
        [arr addObject:[c toDictionary]];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:arr options:0 error:nil];
    if (!data) return;

    BOOL savedInKeychain = [self writeKeychainData:data];
    NSString *fallbackPath = [self fallbackStoragePath];
    if (savedInKeychain) {
        // Keep tokens solely in Keychain when entitlements work
        if (fallbackPath) {
            [[NSFileManager defaultManager] removeItemAtPath:fallbackPath error:nil];
        }
    } else if (fallbackPath) {
        // Jailbroken /Applications or AppSync installs without keychain entitlement (-34018):
        // store strictly owner-only (0600) in Application Support.
        [data writeToFile:fallbackPath options:NSDataWritingAtomic error:nil];
        chmod([fallbackPath fileSystemRepresentation], 0600);
    }
}

#pragma mark - Device Identity

- (NSString *)loadOrCreateDeviceID {
    NSString *existing = [[NSUserDefaults standardUserDefaults] stringForKey:PBDeviceIDDefaultsKey];
    if (existing.length >= 8 && existing.length <= 32) {
        return existing;
    }
    // Alphanumeric 24-char ID (matches PhoneBox agent regex ^[A-Za-z0-9]{1,32}$)
    NSString *raw = [[[NSUUID UUID] UUIDString] stringByReplacingOccurrencesOfString:@"-" withString:@""];
    NSString *trimmed = raw.length > 24 ? [raw substringToIndex:24] : raw;
    [[NSUserDefaults standardUserDefaults] setObject:trimmed forKey:PBDeviceIDDefaultsKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    return trimmed;
}

- (NSString *)readHardwareModel {
    struct utsname u;
    if (uname(&u) == 0) {
        NSString *machine = [NSString stringWithCString:u.machine encoding:NSUTF8StringEncoding];
        if ([machine isEqualToString:@"iPad2,5"] || [machine isEqualToString:@"iPad2,6"] || [machine isEqualToString:@"iPad2,7"]) {
            return @"iPad mini (iOS 8.4)";
        }
        if (machine.length > 0) return machine;
    }
    return @"iPad (iOS 8.4)";
}

@end
