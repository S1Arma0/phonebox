#import <Foundation/Foundation.h>
#import "PBModels.h"
#import "PBUSBLink.h"

typedef void (^PBPairClaimCompletion)(PBPairedComputer *computer, NSString *errorMessage);
typedef void (^PBJSONCompletion)(NSInteger statusCode, id jsonObject, NSError *error);
typedef void (^PBDataCompletion)(NSInteger statusCode, NSString *contentType, NSData *data, NSError *error);

/// Communicates with the paired PhoneBox desktop agent over pinned TLS 1.2 (USB relay first, then Wi-Fi/Tailscale).
@interface PBAgentClient : NSObject

@property (nonatomic, strong, readonly) PBPairedComputer *computer;
@property (nonatomic, strong, readonly) PBUSBLink *usbLink;
@property (atomic, assign, readonly) BOOL isUsingUSB;
@property (atomic, copy, readonly) NSString *lastErrorSummary;

- (instancetype)initWithComputer:(PBPairedComputer *)computer;
- (void)startUSB;
- (void)stopUSB;
- (void)cancelNonUSBRequests;
- (void)invalidate;

/// One-time QR/link pairing claim (POST /api/pair/claim) with leaf SHA-256 certificate pinning.
+ (void)claimPairLink:(PBPairLink *)link completion:(PBPairClaimCompletion)completion;

/// JSON GET/POST requests to the paired agent (e.g. @"/api/state", @"/api/config", @"/api/run/terminal").
- (void)getJSON:(NSString *)pathAndQuery completion:(PBJSONCompletion)completion;
- (void)postJSON:(NSString *)pathAndQuery body:(NSDictionary *)body completion:(PBJSONCompletion)completion;

/// Raw binary GET (e.g. @"/api/art", @"/api/proxy?url=...").
- (void)getData:(NSString *)pathAndQuery completion:(PBDataCompletion)completion;

@end
