#import "LintWiper.h"
#import "LintDust.h"
#import <objc/runtime.h>

static const NSTimeInterval LintWipeTime = 0.75;

@implementation LintWiper {
    __weak UIView *_icon, *_page;
    __weak LintDustView *_dust;
    CAEmitterLayer *_puff;
    CADisplayLink *_link; // only while it wipes
    CFTimeInterval _started;
    CGFloat _progress;
    CGPoint _last;
    NSString *_app;
    CGFloat _sinceTick, _dustSinceTick;
    UIImpactFeedbackGenerator *_soft, *_done;
}

static const void *LintWiperKey = &LintWiperKey;

+ (instancetype)wiperOn:(UIView *)icon {
    LintWiper *wiper = objc_getAssociatedObject(icon, LintWiperKey);
    if (wiper) return wiper;
    wiper = [self new];
    wiper->_icon = icon;
    objc_setAssociatedObject(icon, LintWiperKey, wiper, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return wiper;
}

- (void)dealloc {
    [_puff removeFromSuperlayer];
}

#pragma mark - Wiping

- (CGPoint)pointAt:(CGFloat)progress {
    CGRect bounds = _dust.bounds;
    CGFloat side = 0.5 - 0.42 * cos(progress * M_PI * 5);
    return CGPointMake(CGRectGetWidth(bounds) * side, CGRectGetHeight(bounds) * (0.1 + 0.8 * progress));
}

- (void)wipe:(LintDustView *)dust haptics:(BOOL)haptics {
    if (_link || !dust.dusty) return;
    _dust = dust;
    if (!dust.window || UIAccessibilityIsReduceMotionEnabled()) {
        [dust finish];
        return;
    }
    if (haptics) {
        _soft = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleSoft];
        _done = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleRigid];
        [_soft prepare];
    }
    _app = dust.app;
    _last = [self pointAt:0];
    _started = CACurrentMediaTime();
    _sinceTick = _dustSinceTick = 0;
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step)]; // keeps this alive until it is done
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)step {
    LintDustView *dust = _dust;
    CGFloat progress = MIN((CACurrentMediaTime() - _started) / LintWipeTime, 1);
    if (!dust.dusty || ![dust.app isEqualToString:_app]) { // the app was opened or ios uses the icon for another one
        if (dust.onClean) dust.onClean(_app);
        [self stop];
        return;
    }
    CGFloat from = _progress;
    CGFloat removed = 0;
    CGPoint before = _last;
    int parts = MAX(1, (int)ceil((progress - from) / 0.03));
    for (int i = 1; i <= parts; i++) {
        CGPoint point = [self pointAt:from + (progress - from) * i / parts];
        removed += [dust wipeFrom:_last to:point];
        _sinceTick += hypot(point.x - _last.x, point.y - _last.y);
        before = _last;
        _last = point;
    }
    _progress = progress;
    if (removed > 0) [self puffAt:_last angle:atan2(_last.y - before.y, _last.x - before.x) amount:removed];
    _dustSinceTick += removed;
    if (_sinceTick > 9) {
        CGFloat strength = MIN(_dustSinceTick * 14, 1); // gets weaker as the dust goes away
        if (strength > 0.08) [_soft impactOccurredWithIntensity:0.22 + strength * 0.5];
        _sinceTick = _dustSinceTick = 0;
    }
    [dust showWiped];
    if (progress < 1) return;
    [dust finish];
    [self shine];
    [_done impactOccurredWithIntensity:0.7];
    [self stop];
}

- (void)stop {
    [_link invalidate];
    _link = nil;
    _app = nil;
    _progress = 0;
    _soft = _done = nil;
}

#pragma mark - Dust in the air

- (void)arrange {
    NSMutableArray<UIView *> *others = [NSMutableArray array];
    BOOL flying = NO;
    for (UIView *view in _page.subviews) {
        if (![view isKindOfClass:_icon.class]) continue;
        LintWiper *wiper = objc_getAssociatedObject(view, LintWiperKey);
        if (wiper && wiper->_puff) flying = YES;
        else [others addObject:view];
        view.layer.zPosition = 0;
    }
    if (flying) for (UIView *view in others) view.layer.zPosition = 1;
}

- (CAEmitterLayer *)puff {
    LintDustView *dust = _dust;
    if (_puff || !dust.superview || UIAccessibilityIsReduceMotionEnabled()) return _puff;
    static NSArray *pictures;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGFloat scale = UIScreen.mainScreen.scale;
        pictures = @[CFBridgingRelease(LintCreateSpeck(scale)), CFBridgingRelease(LintCreateFluff(1, scale)), CFBridgingRelease(LintCreateFluff(5, scale)), CFBridgingRelease(LintCreateFluff(9, scale))];
    });
    NSMutableArray<CAEmitterCell *> *cells = [NSMutableArray array];
    for (NSUInteger i = 0; i < pictures.count; i++) {
        CAEmitterCell *cell = [CAEmitterCell emitterCell];
        BOOL speck = i == 0;
        cell.name = [NSString stringWithFormat:@"dust%lu", (unsigned long)i];
        cell.contents = pictures[i];
        cell.contentsScale = UIScreen.mainScreen.scale;
        cell.birthRate = speck ? 100 : 3;
        cell.lifetime = speck ? 0.75 : 1.1;
        cell.lifetimeRange = 0.35;
        cell.velocity = speck ? 42 : 26;
        cell.velocityRange = speck ? 38 : 18;
        cell.emissionRange = M_PI * 0.9;
        cell.yAcceleration = speck ? 95 : 46; // fluff floats
        cell.scale = speck ? 0.42 : 0.75;
        cell.scaleRange = speck ? 0.26 : 0.35;
        cell.alphaRange = 0.2;
        cell.alphaSpeed = speck ? -1.0 : -0.75;
        cell.spin = 0;
        cell.spinRange = speck ? 0 : 3;
        cell.color = (dust.look.style == LintStyleMoss ? [UIColor colorWithRed:0.56 green:0.76 blue:0.34 alpha:1] : UIColor.whiteColor).CGColor;
        [cells addObject:cell];
    }
    _puff = [CAEmitterLayer layer];
    _puff.emitterCells = cells;
    _puff.emitterShape = kCAEmitterLayerCircle;
    _puff.emitterMode = kCAEmitterLayerVolume;
    _puff.birthRate = 0;
    _puff.beginTime = CACurrentMediaTime();
    [dust.superview.layer insertSublayer:_puff above:dust.layer]; // under the badge
    _page = _icon.superview;
    [self arrange];
    return _puff;
}

- (void)puffAt:(CGPoint)point angle:(CGFloat)angle amount:(CGFloat)amount {
    CAEmitterLayer *puff = [self puff];
    if (!puff) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    puff.emitterSize = CGSizeMake(9, 9);
    puff.emitterPosition = [_dust.superview convertPoint:point fromView:_dust];
    for (CAEmitterCell *cell in puff.emitterCells) [puff setValue:@(angle) forKeyPath:[NSString stringWithFormat:@"emitterCells.%@.emissionLongitude", cell.name]];
    puff.birthRate = MIN(amount * 60, 1.3);
    [CATransaction commit];

    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(putDown) object:nil];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(calm) object:nil];
    [self performSelector:@selector(calm) withObject:nil afterDelay:0.08];
    [self performSelector:@selector(putDown) withObject:nil afterDelay:1.6];
}

- (void)calm {
    _puff.birthRate = 0; // nothing came off for a moment
}

- (void)putDown {
    [_puff removeFromSuperlayer];
    _puff = nil;
    [self arrange];
}

- (void)shine {
    LintDustView *dust = _dust;
    if (!dust.superview || UIAccessibilityIsReduceMotionEnabled()) return;
    CGFloat size = CGRectGetWidth(dust.bounds);
    CALayer *shape = [CALayer layer];
    shape.frame = dust.frame;
    shape.cornerRadius = dust.cornerRadius;
    shape.cornerCurve = kCACornerCurveContinuous;
    shape.masksToBounds = YES;
    CAGradientLayer *light = [CAGradientLayer layer];
    UIColor *white = UIColor.whiteColor;
    light.colors = @[(id)[white colorWithAlphaComponent:0].CGColor, (id)[white colorWithAlphaComponent:0.62].CGColor, (id)[white colorWithAlphaComponent:0].CGColor];
    light.startPoint = CGPointMake(0, 0.5);
    light.endPoint = CGPointMake(1, 0.5);
    light.bounds = CGRectMake(0, 0, size * 0.75, size * 2);
    light.position = CGPointMake(-size, size / 2);
    light.affineTransform = CGAffineTransformMakeRotation(0.42);
    [shape addSublayer:light];
    [dust.superview.layer insertSublayer:shape above:dust.layer]; // under the badge

    [CATransaction begin];
    [CATransaction setCompletionBlock:^{ [shape removeFromSuperlayer]; }];
    CABasicAnimation *run = [CABasicAnimation animationWithKeyPath:@"position.x"];
    run.fromValue = @(-size * 0.8);
    run.toValue = @(size * 1.8);
    run.duration = 0.62;
    run.beginTime = CACurrentMediaTime() + 0.1;
    run.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [light addAnimation:run forKey:nil];
    [CATransaction commit];
}

@end
