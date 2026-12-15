#import <Foundation/Foundation.h>
#import "PBModels.h"

@interface PBPairingStore : NSObject

+ (instancetype)sharedStore;

@property (nonatomic, copy, readonly) NSArray *computers; // PBPairedComputer*
@property (nonatomic, strong, readonly) PBPairedComputer *activeComputer;
@property (nonatomic, copy, readonly) NSString *deviceID;
@property (nonatomic, copy, readonly) NSString *deviceModel;
@property (nonatomic, copy, readonly) NSString *appVersion;

- (void)saveComputer:(PBPairedComputer *)computer makeActive:(BOOL)makeActive;
- (void)selectComputerWithID:(NSString *)identifier;
- (void)removeComputerWithID:(NSString *)identifier;
- (void)forgetAll;

@end
