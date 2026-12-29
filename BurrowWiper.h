#import "BurrowCoverView.h"

@interface BurrowWiper : NSObject
+ (void)wipe:(BurrowCoverView *)cover on:(UIView *)icon haptics:(BOOL)haptics; // every style comes off in its own way
@end
