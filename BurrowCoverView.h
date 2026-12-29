#import <UIKit/UIKit.h>
#import "BurrowCover.h"

@interface BurrowCoverView : UIView
@property (nonatomic, copy, readonly) NSString *app;
@property (nonatomic, readonly) BOOL covered;
@property (nonatomic, readonly) BurrowLook look;
@property (nonatomic, readonly) CGFloat level;
@property (nonatomic, readonly) BurrowCover *picture;
@property (nonatomic) CGFloat cornerRadius;
@property (nonatomic) BOOL fadesIn; // always not just when it had to be drawn first
@property (nonatomic, copy) void (^onClean)(NSString *app); // wiped clean

- (void)showApp:(NSString *)app level:(CGFloat)level look:(BurrowLook)look;

- (CALayer *)takeOff; // clean from now on what flies off goes in here
- (void)landed;
@end
