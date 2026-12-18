#import <Foundation/Foundation.h>

FOUNDATION_EXPORT const uint16_t PBUSBHostPort;  // 8765 (usbmuxd dials in from desktop agent)
FOUNDATION_EXPORT const uint16_t PBUSBProxyPort; // 8767 (PBAgentClient dials locally)

@class PBUSBLink;

@protocol PBUSBLinkDelegate <NSObject>
@optional
- (void)usbLink:(PBUSBLink *)link didChangeConnected:(BOOL)connected;
- (void)usbLinkDidUpdateStatus:(PBUSBLink *)link;
@end

/// Pure POSIX BSD-socket + CommonCrypto USB relay for iOS 8.4.1 (no Network.framework / CryptoKit).
/// Protocol-compatible with agent/PhoneBox.Agent/IosUsbBridge.cs.
@interface PBUSBLink : NSObject

@property (nonatomic, weak) id<PBUSBLinkDelegate> delegate;
@property (atomic, assign, readonly) BOOL isConnected;
@property (atomic, assign, readonly) BOOL hostListening;
@property (atomic, assign, readonly) NSInteger idlePipeCount;
@property (atomic, assign, readonly) NSInteger activeSessionCount;
@property (atomic, assign, readonly) NSInteger totalHandshakes;
@property (atomic, assign, readonly) NSInteger rejectedHandshakes;
@property (atomic, copy, readonly) NSString *lastStatusMessage;

- (instancetype)initWithToken:(NSString *)token;
- (void)start;
- (void)stop;
- (void)checkPipes;

@end
