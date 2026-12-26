#import <UIKit/UIKit.h>
#import "LintDust.h"

@interface LintDustView : UIView
@property (nonatomic, copy, readonly) NSString *app;
@property (nonatomic, readonly) BOOL dusty;
@property (nonatomic, readonly) LintLook look;
@property (nonatomic) CGFloat cornerRadius;
@property (nonatomic, copy) void (^onClean)(NSString *app); // wiped clean

- (void)showApp:(NSString *)app level:(CGFloat)level look:(LintLook)look;

- (CGFloat)wipeFrom:(CGPoint)from to:(CGPoint)to;
- (void)showWiped;
- (void)finish; // the rest comes off by itself
@end
