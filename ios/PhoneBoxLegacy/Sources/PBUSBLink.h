#import <Foundation/Foundation.h>

FOUNDATION_EXPORT const uint16_t PBUSBHostPort;  // 8765 (usbmuxd dials in from desktop agent)
FOUNDATION_EXPORT const uint16_t PBUSBProxyPort; // 8767 (PBAgentClient dials locally)

@class PBUSBLink;

@protocol PBUSBLinkDelegate <NSObject>
@optional
- (void)usbLink:(PBUSBLink *)link didChangeConnected:(BOOL)connected;
@end

/// Pure POSIX BSD-socket + CommonCrypto USB relay for iOS 8.4.1 (no Network.framework / CryptoKit).
/// Protocol-compatible with agent/PhoneBox.Agent/IosUsbBridge.cs.
@interface PBUSBLink : NSObject

@property (nonatomic, weak) id<PBUSBLinkDelegate> delegate;
@property (nonatomic, assign, readonly) BOOL isConnected;

- (instancetype)initWithToken:(NSString *)token;
- (void)start;
- (void)stop;

@end
