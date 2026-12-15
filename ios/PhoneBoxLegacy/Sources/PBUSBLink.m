#import "PBUSBLink.h"
#import "PBPinnedSession.h"
#import <CommonCrypto/CommonHMAC.h>
#import <Security/SecRandom.h>
#import <arpa/inet.h>
#import <errno.h>
#import <fcntl.h>
#import <netinet/in.h>
#import <netinet/tcp.h>
#import <poll.h>
#import <stdlib.h>
#import <sys/socket.h>
#import <unistd.h>

const uint16_t PBUSBHostPort = 8765;
const uint16_t PBUSBProxyPort = 8767;

static const NSUInteger PBUSBMaxIdlePipes = 12;
static const int PBUSBHandshakeTimeoutMs = 10000;

@interface PBUSBLink ()
@property (nonatomic, copy) NSString *token;
@property (nonatomic, strong) dispatch_queue_t stateQueue;
@property (nonatomic, strong) dispatch_queue_t ioQueue;
@property (nonatomic, strong) NSMutableArray *idlePipeFds; // NSNumber*(int)
@property (nonatomic, assign) int hostListenFd;
@property (nonatomic, assign) int proxyListenFd;
@property (nonatomic, assign) NSInteger activeSessions;
@property (nonatomic, assign) BOOL running;
@property (nonatomic, assign, readwrite) BOOL isConnected;
@end

@implementation PBUSBLink

- (instancetype)initWithToken:(NSString *)token {
    self = [super init];
    if (self) {
        _token = [token copy] ?: @"";
        _stateQueue = dispatch_queue_create("net.oxog.phonebox.usb.state", DISPATCH_QUEUE_SERIAL);
        _ioQueue = dispatch_queue_create("net.oxog.phonebox.usb.io", DISPATCH_QUEUE_CONCURRENT);
        _idlePipeFds = [NSMutableArray array];
        _hostListenFd = -1;
        _proxyListenFd = -1;
    }
    return self;
}

- (void)dealloc {
    [self stop];
}

- (void)start {
    if (self.token.length == 0) return;
    dispatch_async(self.stateQueue, ^{
        if (self.running) return;
        self.running = YES;
        [self ensureHostListenerLocked];
    });
}

- (void)stop {
    dispatch_async(self.stateQueue, ^{
        if (!self.running) return;
        self.running = NO;
        if (self.hostListenFd >= 0) {
            shutdown(self.hostListenFd, SHUT_RDWR);
            close(self.hostListenFd);
            self.hostListenFd = -1;
        }
        [self closeProxyListenerLocked];
        for (NSNumber *fdNum in self.idlePipeFds) {
            int fd = [fdNum intValue];
            shutdown(fd, SHUT_RDWR);
            close(fd);
        }
        [self.idlePipeFds removeAllObjects];
        [self updateConnectedLocked];
    });
}

#pragma mark - Socket Helpers

+ (void)configureSocket:(int)fd {
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
}

+ (int)openLoopbackListenerOnPort:(uint16_t)port {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return -1;

    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons(port);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);

    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        close(fd);
        return -1;
    }
    if (listen(fd, 16) != 0) {
        close(fd);
        return -1;
    }
    return fd;
}

+ (BOOL)sendAll:(int)fd bytes:(const void *)buf length:(size_t)len timeoutMs:(int)timeoutMs {
    const uint8_t *p = (const uint8_t *)buf;
    size_t sent = 0;
    while (sent < len) {
        struct pollfd pfd = { .fd = fd, .events = POLLOUT, .revents = 0 };
        int rc = poll(&pfd, 1, timeoutMs);
        if (rc <= 0) return NO;
        ssize_t n = send(fd, p + sent, len - sent, 0);
        if (n <= 0) {
            if (n < 0 && errno == EINTR) continue;
            return NO;
        }
        sent += (size_t)n;
    }
    return YES;
}

+ (NSString *)readLineFromFd:(int)fd maxLength:(size_t)maxLen timeoutMs:(int)timeoutMs {
    NSMutableData *buf = [NSMutableData dataWithCapacity:128];
    uint8_t byte = 0;
    while (buf.length < maxLen) {
        struct pollfd pfd = { .fd = fd, .events = POLLIN, .revents = 0 };
        int rc = poll(&pfd, 1, timeoutMs);
        if (rc <= 0) return nil;
        ssize_t n = recv(fd, &byte, 1, 0);
        if (n <= 0) {
            if (n < 0 && errno == EINTR) continue;
            return nil;
        }
        if (byte == '\n') {
            NSString *line = [[NSString alloc] initWithData:buf encoding:NSUTF8StringEncoding];
            return [line stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\r"]];
        }
        [buf appendBytes:&byte length:1];
    }
    return nil;
}

+ (BOOL)isSocketStillAlive:(int)fd {
    struct pollfd pfd = { .fd = fd, .events = POLLIN | POLLERR | POLLHUP, .revents = 0 };
    int rc = poll(&pfd, 1, 0);
    if (rc < 0) return NO;
    if (rc == 0) return YES; // No error and no unexpected data / EOF
    if (pfd.revents & (POLLERR | POLLHUP | POLLNVAL)) return NO;
    if (pfd.revents & POLLIN) {
        char peek = 0;
        ssize_t n = recv(fd, &peek, 1, MSG_PEEK | MSG_DONTWAIT);
        if (n <= 0) return NO; // Peer closed gracefully (EOF)
    }
    return YES;
}

+ (NSString *)randomHexNonce32 {
    uint8_t raw[32];
    if (SecRandomCopyBytes(kSecRandomDefault, sizeof(raw), raw) != errSecSuccess) {
        arc4random_buf(raw, sizeof(raw));
    }
    NSMutableString *hex = [NSMutableString stringWithCapacity:64];
    for (int i = 0; i < 32; i++) {
        [hex appendFormat:@"%02x", raw[i]];
    }
    return hex;
}

+ (NSString *)hmacSHA256HexWithToken:(NSString *)token nonce:(NSString *)nonce {
    NSData *keyData = [token dataUsingEncoding:NSUTF8StringEncoding];
    NSData *msgData = [nonce dataUsingEncoding:NSASCIIStringEncoding];
    uint8_t mac[CC_SHA256_DIGEST_LENGTH];
    CCHmac(kCCHmacAlgSHA256, keyData.bytes, keyData.length, msgData.bytes, msgData.length, mac);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", mac[i]];
    }
    return hex;
}

#pragma mark - Listeners & Pool

- (void)ensureHostListenerLocked {
    if (!self.running || self.hostListenFd >= 0) return;
    int fd = [PBUSBLink openLoopbackListenerOnPort:PBUSBHostPort];
    if (fd < 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), self.stateQueue, ^{
            [self ensureHostListenerLocked];
        });
        return;
    }
    self.hostListenFd = fd;
    int listenFd = fd;
    dispatch_async(self.ioQueue, ^{
        while (YES) {
            struct sockaddr_in peer;
            socklen_t len = sizeof(peer);
            int clientFd = accept(listenFd, (struct sockaddr *)&peer, &len);
            if (clientFd < 0) {
                if (errno == EINTR) continue;
                break;
            }
            [PBUSBLink configureSocket:clientFd];
            dispatch_async(self.ioQueue, ^{
                [self handleHostHandshake:clientFd];
            });
        }
        dispatch_async(self.stateQueue, ^{
            if (self.hostListenFd == listenFd) {
                close(listenFd);
                self.hostListenFd = -1;
                if (self.running) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), self.stateQueue, ^{
                        [self ensureHostListenerLocked];
                    });
                }
            }
        });
    });
}

- (void)ensureProxyListenerLocked {
    if (!self.running || self.proxyListenFd >= 0) return;
    int fd = [PBUSBLink openLoopbackListenerOnPort:PBUSBProxyPort];
    if (fd < 0) return;
    self.proxyListenFd = fd;
    int listenFd = fd;
    dispatch_async(self.ioQueue, ^{
        while (YES) {
            struct sockaddr_in peer;
            socklen_t len = sizeof(peer);
            int localFd = accept(listenFd, (struct sockaddr *)&peer, &len);
            if (localFd < 0) {
                if (errno == EINTR) continue;
                break;
            }
            [PBUSBLink configureSocket:localFd];
            dispatch_async(self.ioQueue, ^{
                [self handleLocalProxyConnection:localFd];
            });
        }
        dispatch_async(self.stateQueue, ^{
            if (self.proxyListenFd == listenFd) {
                close(listenFd);
                self.proxyListenFd = -1;
            }
        });
    });
}

- (void)closeProxyListenerLocked {
    if (self.proxyListenFd >= 0) {
        shutdown(self.proxyListenFd, SHUT_RDWR);
        close(self.proxyListenFd);
        self.proxyListenFd = -1;
    }
}

- (void)updateConnectedLocked {
    // Prune dead idle pipes first
    for (NSInteger i = (NSInteger)self.idlePipeFds.count - 1; i >= 0; i--) {
        int fd = [self.idlePipeFds[(NSUInteger)i] intValue];
        if (![PBUSBLink isSocketStillAlive:fd]) {
            close(fd);
            [self.idlePipeFds removeObjectAtIndex:(NSUInteger)i];
        }
    }

    BOOL hasTransport = self.running && (self.idlePipeFds.count > 0 || self.activeSessions > 0);
    if (hasTransport) {
        [self ensureProxyListenerLocked];
    } else {
        [self closeProxyListenerLocked];
    }

    if (self.isConnected != hasTransport) {
        self.isConnected = hasTransport;
        id<PBUSBLinkDelegate> delegate = self.delegate;
        if ([delegate respondsToSelector:@selector(usbLink:didChangeConnected:)]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [delegate usbLink:self didChangeConnected:hasTransport];
            });
        }
    }
}

#pragma mark - Handshake & Relay

- (void)handleHostHandshake:(int)pipeFd {
    NSString *nonce = [PBUSBLink randomHexNonce32];
    NSString *challenge = [NSString stringWithFormat:@"PhoneBox-USB 1 %@\n", nonce];
    NSData *challengeData = [challenge dataUsingEncoding:NSASCIIStringEncoding];

    if (![PBUSBLink sendAll:pipeFd bytes:challengeData.bytes length:challengeData.length timeoutMs:PBUSBHandshakeTimeoutMs]) {
        close(pipeFd);
        return;
    }

    NSString *reply = [PBUSBLink readLineFromFd:pipeFd maxLength:256 timeoutMs:PBUSBHandshakeTimeoutMs];
    if (!reply || ![reply hasPrefix:@"AUTH "]) {
        close(pipeFd);
        return;
    }

    NSString *givenHex = [[reply substringFromIndex:5] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *expectedHex = [PBUSBLink hmacSHA256HexWithToken:self.token nonce:nonce];
    if (![PBPinnedSession constantTimeEqualString:[givenHex lowercaseString] toString:expectedHex]) {
        close(pipeFd);
        return;
    }

    dispatch_async(self.stateQueue, ^{
        if (!self.running) {
            close(pipeFd);
            return;
        }
        // Evict oldest pipe if pool is full
        while (self.idlePipeFds.count >= PBUSBMaxIdlePipes) {
            int oldFd = [self.idlePipeFds[0] intValue];
            [self.idlePipeFds removeObjectAtIndex:0];
            close(oldFd);
        }
        [self.idlePipeFds addObject:@(pipeFd)];
        [self updateConnectedLocked];
    });
}

- (int)popLivePipeWaitMs:(int)maxWaitMs {
    int waited = 0;
    while (waited <= maxWaitMs) {
        __block int foundFd = -1;
        __block BOOL stillRunning = NO;
        dispatch_sync(self.stateQueue, ^{
            stillRunning = self.running;
            while (self.idlePipeFds.count > 0) {
                int candidate = [self.idlePipeFds[0] intValue];
                [self.idlePipeFds removeObjectAtIndex:0];
                if ([PBUSBLink isSocketStillAlive:candidate]) {
                    foundFd = candidate;
                    self.activeSessions += 1;
                    break;
                } else {
                    close(candidate);
                }
            }
            [self updateConnectedLocked];
        });
        if (foundFd >= 0 || !stillRunning) return foundFd;
        usleep(50000); // 50 ms
        waited += 50;
    }
    return -1;
}

- (void)handleLocalProxyConnection:(int)localFd {
    int pipeFd = [self popLivePipeWaitMs:3000];
    if (pipeFd < 0) {
        close(localFd);
        return;
    }

    // Wake up the desktop agent pipe to connect to its local HTTPS port
    static const char goMsg[] = "GO\n";
    if (![PBUSBLink sendAll:pipeFd bytes:goMsg length:3 timeoutMs:5000]) {
        close(pipeFd);
        close(localFd);
        dispatch_async(self.stateQueue, ^{
            self.activeSessions = MAX(0, self.activeSessions - 1);
            [self updateConnectedLocked];
        });
        return;
    }

    // Bidirectional zero-overhead poll() relay (16 KB stack buffer, tiny RAM)
    uint8_t buf[16384];
    struct pollfd pfds[2];
    BOOL localOpen = YES;
    BOOL pipeOpen = YES;

    while (localOpen && pipeOpen) {
        pfds[0].fd = localFd;
        pfds[0].events = POLLIN;
        pfds[0].revents = 0;
        pfds[1].fd = pipeFd;
        pfds[1].events = POLLIN;
        pfds[1].revents = 0;

        int rc = poll(pfds, 2, 30000);
        if (rc < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (rc == 0) continue; // Keep-alive idle

        if (pfds[0].revents & (POLLIN | POLLHUP | POLLERR)) {
            ssize_t n = recv(localFd, buf, sizeof(buf), 0);
            if (n <= 0) {
                localOpen = NO;
            } else if (![PBUSBLink sendAll:pipeFd bytes:buf length:(size_t)n timeoutMs:15000]) {
                pipeOpen = NO;
            }
        }
        if (pipeOpen && (pfds[1].revents & (POLLIN | POLLHUP | POLLERR))) {
            ssize_t n = recv(pipeFd, buf, sizeof(buf), 0);
            if (n <= 0) {
                pipeOpen = NO;
            } else if (![PBUSBLink sendAll:localFd bytes:buf length:(size_t)n timeoutMs:15000]) {
                localOpen = NO;
            }
        }
    }

    shutdown(pipeFd, SHUT_RDWR);
    shutdown(localFd, SHUT_RDWR);
    close(pipeFd);
    close(localFd);

    dispatch_async(self.stateQueue, ^{
        self.activeSessions = MAX(0, self.activeSessions - 1);
        [self updateConnectedLocked];
    });
}

@end
