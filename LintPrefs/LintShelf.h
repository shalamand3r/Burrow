#import <UIKit/UIKit.h>
#import "../LintDust.h"

@interface LintShelf : UIView
@property (class, nonatomic, readonly) CGFloat height;
- (void)showDays:(NSInteger)days look:(LintLook)look haptics:(BOOL)haptics enabled:(BOOL)enabled;
@end
