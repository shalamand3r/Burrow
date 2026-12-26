#import "LintDustView.h"

@interface LintWiper : NSObject
+ (instancetype)wiperOn:(UIView *)icon;

- (void)wipe:(LintDustView *)dust haptics:(BOOL)haptics; // the dust view calls onclean once it is done
@end
