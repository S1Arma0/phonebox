#import <UIKit/UIKit.h>
#import <signal.h>
#import "PBAppDelegate.h"

int main(int argc, char *argv[]) {
    // Prevent SIGPIPE from terminating the app when a USB relay socket disconnects
    signal(SIGPIPE, SIG_IGN);
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([PBAppDelegate class]));
    }
}
