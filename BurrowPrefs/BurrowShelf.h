#import <UIKit/UIKit.h>
#import "../BurrowCover.h"

@interface BurrowShelf : UIView
@property (class, nonatomic, readonly) CGFloat height;
- (void)showDays:(NSInteger)days look:(BurrowLook)look haptics:(BOOL)haptics enabled:(BOOL)enabled;
@end
