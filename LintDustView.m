#import "LintDustView.h"
#import "LintDust.h"
#import <objc/runtime.h>

static const CGFloat LintCloth = 11.5;     // radius on a 60 pt icon
static const float LintPile = 1.8;          // how much thicker than before pushed dust can get

enum { LintStreakCount = 8192 };

static const float *LintStreaks(void) {
    static float streaks[LintStreakCount];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (int i = 0; i < LintStreakCount; i++) {
            float across = (i - LintStreakCount / 2) / 32.0f;
            float value = sinf(across * 2.9f) * 0.5f + sinf(across * 6.7f + 1.3f) * 0.3f + sinf(across * 13.1f + 0.4f) * 0.2f;
            streaks[i] = 0.72f + 0.28f * value;
        }
    });
    return streaks;
}

@implementation LintDustView {
    LintDust *_dust;
    NSString *_wanted;  // what is being drawn in the background right now
    NSMutableData *_left; // how much of it at each pixel only while it gets wiped
    float _carried;     // dust the cloth is pushing along
    CGPoint _direction;
    BOOL _finishing, _wiped;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = NO;
    return self;
}

- (BOOL)dusty { return _dust && !_finishing; }

#pragma mark - Showing it

- (void)showApp:(NSString *)app level:(CGFloat)level look:(LintLook)look {
    CGFloat size = CGRectGetWidth(self.bounds), scale = self.window.screen.scale ?: UIScreen.mainScreen.scale;
    if (_finishing && [app isEqualToString:_app]) return; // the last bits are still flying off
    if (![app isEqualToString:_app]) {
        _finishing = NO;
        [self.layer removeAnimationForKey:@"gone"];
        [self show:nil fade:NO];
        _app = [app copy];
        _left = nil;
        _carried = 0;
        _wanted = nil;
    }
    if (!app || level <= 0 || size < 8) {
        _wanted = nil;
        [self show:nil fade:NO];
        return;
    }

    NSString *wanted = [NSString stringWithFormat:@"%@ %ld %.1f %.1f %ld %d", app, lround(level * LintSteps), size, _cornerRadius, (long)look.style, look.details];
    if ([wanted isEqualToString:_wanted]) return;
    _wanted = wanted;
    _look = look;

    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.shalamand3r.lint.dust", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0)); });
    uint32_t seed = LintSeed(app);
    LintShape shape = {size, scale, _cornerRadius};

    BOOL exact;
    LintDust *ready = [LintDust readyDustWithSeed:seed level:level shape:shape look:look exact:&exact];
    if (exact || (ready && !_dust)) [self show:ready fade:NO];
    if (exact) return;

    __weak LintDustView *weakSelf = self;
    dispatch_async(queue, ^{
        LintDust *dust = [LintDust dustWithSeed:seed level:level shape:shape look:look];
        dispatch_async(dispatch_get_main_queue(), ^{
            LintDustView *view = weakSelf;
            if (view && [view->_wanted isEqualToString:wanted]) [view show:dust fade:!view->_dust];
        });
    });
}

- (void)show:(LintDust *)dust fade:(BOOL)fade {
    if (fade && dust && self.window) {
        CATransition *settle = [CATransition animation];
        settle.duration = 0.2;
        [self.layer addAnimation:settle forKey:nil];
    }
    _dust = dust;
    if (dust.pixels * dust.pixels * sizeof(float) != _left.length) _left = nil;
    if (_left) [self render];
    else [self setPicture:dust.image];
}

- (void)setPicture:(CGImageRef)picture {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.layer.contents = (__bridge id)picture;
    [CATransaction commit];
}

- (void)render {
    size_t pixels = _dust.pixels, count = pixels * pixels;
    const uint8_t *dust = _dust.bytes;
    const float *mask = _left.bytes;
    NSMutableData *data = [NSMutableData dataWithLength:count * 4];
    uint8_t *picture = data.mutableBytes;
    for (size_t i = 0; i < count; i++, dust += 4, picture += 4) {
        float alpha = dust[3], keep = mask[i];
        if (alpha == 0 || keep == 0) continue; // the picture starts out empty
        if (alpha * keep > 235) keep = 235 / alpha; // never fully hides the icon
        for (int part = 0; part < 4; part++) picture[part] = (uint8_t)(dust[part] * keep);
    }
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
    CGImageRef image = CGImageCreate(pixels, pixels, 8, 32, pixels * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast, provider, NULL, true, kCGRenderingIntentDefault);
    [self setPicture:image];
    CGImageRelease(image);
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(space);
}

#pragma mark - Wiping

- (CGFloat)wipeFrom:(CGPoint)from to:(CGPoint)to {
    CGFloat size = CGRectGetWidth(self.bounds);
    if (!self.dusty || size < 8) return 0;
    CGFloat cloth = LintCloth * size / 60, reach = cloth * 1.4;
    CGRect path = CGRectInset(CGRectStandardize(CGRectMake(from.x, from.y, to.x - from.x, to.y - from.y)), -reach, -reach);
    if (!CGRectIntersectsRect(path, self.bounds)) return 0;

    CGFloat length = hypot(to.x - from.x, to.y - from.y);
    if (length > 0.01) _direction = CGPointMake((to.x - from.x) / length, (to.y - from.y) / length);
    if (!_left) {
        size_t count = _dust.pixels * _dust.pixels;
        _left = [NSMutableData dataWithLength:count * sizeof(float)];
        float one = 1;
        memset_pattern4(_left.mutableBytes, &one, count * sizeof(float));
    }
    float *mask = _left.mutableBytes;
    int steps = MAX(1, (int)ceil(length / 1.5));
    float removed = 0;
    for (int i = 1; i <= steps; i++) {
        CGFloat along = (CGFloat)i / steps;
        removed += [self press:CGPointMake(from.x + (to.x - from.x) * along, from.y + (to.y - from.y) * along) cloth:cloth mask:mask];
    }

    _wiped = YES;
    return removed / (_dust.pixels * _dust.pixels);
}

- (void)showWiped {
    if (_wiped && self.dusty) [self render];
    _wiped = NO;
}

- (float)press:(CGPoint)point cloth:(CGFloat)cloth mask:(float *)mask {
    int pixels = (int)_dust.pixels;
    float scale = pixels / CGRectGetWidth(self.bounds), radius = cloth * scale, outer = radius * 1.38f;
    float centerX = point.x * scale, centerY = point.y * scale;
    int left = MAX(0, (int)(centerX - outer)), right = MIN(pixels - 1, (int)(centerX + outer));
    int top = MAX(0, (int)(centerY - outer)), bottom = MIN(pixels - 1, (int)(centerY + outer));
    float push = _carried / (radius * radius * 1.6f), removed = 0, dropped = 0;
    float directionX = _direction.x, directionY = _direction.y;
    const float *streaks = LintStreaks();
    for (int y = top; y <= bottom; y++) for (int x = left; x <= right; x++) {
        float dx = x + 0.5f - centerX, dy = y + 0.5f - centerY, square = dx * dx + dy * dy;
        if (square > outer * outer) continue;
        float *here = mask + y * pixels + x, distance = sqrtf(square) / radius;
        if (distance < 1) {
            if (*here == 0) continue;
            float across = ((x + 0.5f) * directionY - (y + 0.5f) * directionX) / scale;
            float strength = fminf((1 - distance) * 2.6f, 1) * streaks[(int)(across * 32 + LintStreakCount / 2) & (LintStreakCount - 1)] * 0.27f;
            float taken = *here * strength;
            *here -= taken;
            if (*here < 0.012f) *here = 0;
            removed += taken;
        } else if (distance < 1.38f && push > 0) {
            float ahead = (dx * directionX + dy * directionY) / (distance * radius);
            float ridge = (1 - fabsf(distance - 1.15f) / 0.23f) * (0.45f + 0.55f * ahead);
            if (ridge <= 0 || *here >= LintPile) continue;
            float added = fminf(ridge * push, LintPile - *here);
            *here += added;
            dropped += added;
        }
    }
    _carried = MAX(0, _carried + removed * 0.34f - dropped) * 0.97f; // the rest is in the air or in the cloth
    return removed;
}

- (void)finish {
    if (!self.dusty) return;
    NSString *app = _app;
    _finishing = YES;
    _wanted = nil;
    _carried = 0;
    [CATransaction begin];
    __weak LintDustView *weakSelf = self;
    [CATransaction setCompletionBlock:^{
        LintDustView *view = weakSelf;
        if (!view || !view->_finishing || ![view->_app isEqualToString:app]) return;
        view->_finishing = NO;
        [view show:nil fade:NO];
        [view.layer removeAnimationForKey:@"gone"];
    }];
    CABasicAnimation *gone = [CABasicAnimation animationWithKeyPath:@"opacity"];
    gone.fromValue = @1;
    gone.toValue = @0;
    gone.duration = 0.32;
    gone.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    gone.fillMode = kCAFillModeForwards;
    gone.removedOnCompletion = NO;
    [self.layer addAnimation:gone forKey:@"gone"];
    [CATransaction commit];
    _left = nil;
    if (_onClean) _onClean(app);
}

@end
