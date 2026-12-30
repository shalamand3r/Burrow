#import "BurrowCoverView.h"
#import "BurrowCover.h"
#import <objc/runtime.h>

static const NSTimeInterval BurrowFadeTime = 0.7;

@implementation BurrowCoverView {
    NSString *_wanted; // what is being drawn in the background right now
    CALayer *_stage;   // only while it flies off
    UIImage *_faded;   // what the last fade started with
    CFTimeInterval _fadeStart;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = NO;
    return self;
}

- (BOOL)covered { return _picture && !_stage; }

#pragma mark - Showing it

- (void)showApp:(NSString *)app level:(CGFloat)level look:(BurrowLook)look {
    CGFloat size = CGRectGetWidth(self.bounds), scale = self.window.screen.scale ?: UIScreen.mainScreen.scale;
    if (_stage && [app isEqualToString:_app]) return; // the last bits are still flying off
    if (![app isEqualToString:_app]) {
        [self landed];
        _app = [app copy];
        _wanted = nil;
    }
    if (!app || level <= 0 || size < 8) {
        _wanted = nil;
        [self show:nil fade:_fades];
        return;
    }

    NSString *wanted = [NSString stringWithFormat:@"%@ %ld %.1f %.1f %ld %d", app, lround(level * BurrowSteps), size, _cornerRadius, (long)look.style, look.details];
    if ([wanted isEqualToString:_wanted]) return;
    _wanted = wanted;
    _level = level;
    _look = look;

    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.shalamand3r.lint.cover", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0)); });
    uint32_t seed = BurrowSeed(app);
    BurrowShape shape = {size, scale, _cornerRadius};

    BOOL exact;
    BurrowCover *ready = [BurrowCover readyCoverWithSeed:seed level:level shape:shape look:look exact:&exact];
    if (exact || (ready && !_picture)) [self show:ready fade:_fades];
    if (exact) return;

    __weak BurrowCoverView *weakSelf = self;
    dispatch_async(queue, ^{
        BurrowCover *cover = [BurrowCover coverWithSeed:seed level:level shape:shape look:look];
        dispatch_async(dispatch_get_main_queue(), ^{
            BurrowCoverView *view = weakSelf;
            if (view && [view->_wanted isEqualToString:wanted]) [view show:cover fade:view->_fades || !view->_picture];
        });
    });
}

- (void)show:(BurrowCover *)cover fade:(BOOL)fade {
    if (_fades) {
        if (cover == _picture) return;
        UIImage *seen = fade && self.window ? [self seen] : nil;
        [self.layer removeAnimationForKey:@"contents"];
        if (seen) {
            static UIImage *clear;
            if (!clear) clear = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(1, 1)] imageWithActions:^(UIGraphicsImageRendererContext *context) {}];
            CABasicAnimation *change = [CABasicAnimation animationWithKeyPath:@"contents"];
            change.fromValue = (__bridge id)seen.CGImage;
            change.toValue = (__bridge id)(cover ? cover.image : clear.CGImage);
            change.duration = BurrowFadeTime;
            [self.layer addAnimation:change forKey:@"contents"];
            _faded = seen;
            _fadeStart = CACurrentMediaTime();
        }
    } else if (fade && cover && self.window) {
        CATransition *settle = [CATransition animation];
        settle.duration = 0.2;
        [self.layer addAnimation:settle forKey:nil];
    }
    _picture = cover;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.layer.contents = (__bridge id)cover.image;
    [CATransaction commit];
}

- (UIImage *)seen { // halfway through a fade it is a bit of both
    CGFloat done = [self.layer animationForKey:@"contents"] ? MIN((CACurrentMediaTime() - _fadeStart) / BurrowFadeTime, 1) : 1;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:self.bounds.size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        if (done < 1) [self->_faded drawInRect:self.bounds blendMode:kCGBlendModeNormal alpha:1 - done];
        if (self->_picture) [[UIImage imageWithCGImage:self->_picture.image] drawInRect:self.bounds blendMode:kCGBlendModePlusLighter alpha:done];
    }];
}

#pragma mark - Coming off

- (CALayer *)takeOff {
    NSString *app = _app;
    _stage = [CALayer layer];
    _stage.frame = self.frame;
    [self.superview.layer insertSublayer:_stage above:self.layer]; // under the badge
    _wanted = nil;
    [self show:nil fade:NO];
    CALayer *stage = _stage;
    if (_onClean) _onClean(app);
    return stage;
}

- (void)landed {
    [_stage removeFromSuperlayer];
    _stage = nil;
    [self show:nil fade:NO];
}

@end
