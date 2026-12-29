#import "BurrowWiper.h"
#import "BurrowCover.h"

static CGFloat BurrowRange(CGFloat low, CGFloat high) { return low + (high - low) * arc4random_uniform(10001) / 10000; }

#pragma mark - Animations

static CFTimeInterval BurrowNow; // the same for every piece so they never get out of step

static CAKeyframeAnimation *BurrowFrames(NSString *key, NSArray *values, NSTimeInterval start, NSTimeInterval time) {
    CAKeyframeAnimation *frames = [CAKeyframeAnimation animationWithKeyPath:key];
    frames.values = values;
    frames.duration = time;
    frames.beginTime = BurrowNow + start;
    frames.fillMode = kCAFillModeBoth;
    frames.removedOnCompletion = NO;
    frames.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120);
    return frames;
}

static void BurrowMove(CALayer *layer, NSString *key, NSArray *values, NSTimeInterval start, NSTimeInterval time, CAMediaTimingFunctionName curve) {
    CAKeyframeAnimation *frames = BurrowFrames(key, values, start, time);
    frames.timingFunction = [CAMediaTimingFunction functionWithName:curve];
    [layer addAnimation:frames forKey:key];
}

static void BurrowShow(CALayer *layer, NSTimeInterval start, NSTimeInterval time) {
    CABasicAnimation *shown = [CABasicAnimation animationWithKeyPath:@"opacity"];
    shown.fromValue = shown.toValue = @1;
    shown.beginTime = BurrowNow + start;
    shown.duration = time;
    [layer addAnimation:shown forKey:nil];
}

static void BurrowNudge(CALayer *icon, NSString *key, NSArray *values, NSTimeInterval start, NSTimeInterval time) {
    CAKeyframeAnimation *frames = BurrowFrames(key, values, start, time);
    frames.calculationMode = kCAAnimationCubic;
    frames.fillMode = kCAFillModeRemoved;
    frames.removedOnCompletion = YES;
    [icon addAnimation:frames forKey:nil];
}

static CALayer *BurrowPicture(CGImageRef image, CGRect frame) {
    CALayer *layer = [CALayer layer];
    layer.frame = frame;
    layer.contents = (__bridge id)image;
    return layer;
}

static CGImageRef BurrowPicked(BurrowPiece piece, uint32_t kind) {
    static NSMutableDictionary *pictures;
    if (!pictures) pictures = [NSMutableDictionary dictionary];
    NSNumber *key = @(piece * 100 + kind);
    if (!pictures[key]) pictures[key] = CFBridgingRelease(BurrowCreatePiece(piece, kind, UIScreen.mainScreen.scale));
    return (__bridge CGImageRef)pictures[key];
}

@implementation BurrowWiper

+ (void)wipe:(BurrowCoverView *)cover on:(UIView *)icon haptics:(BOOL)haptics {
    if (!cover.covered) return;
    BurrowCover *picture = cover.picture;
    BurrowStyle style = cover.look.style;
    BOOL still = !cover.window || UIAccessibilityIsReduceMotionEnabled();
    CGFloat amount = cover.level, radius = cover.cornerRadius;
    CALayer *stage = [cover takeOff];
    if (still) {
        [cover landed];
        return;
    }
    CALayer *body = cover.superview.layer;
    BurrowNow = CACurrentMediaTime();
    icon.layer.zPosition = -1; // it all flies behind the other icons moving those instead makes their shadows blink
    NSTimeInterval time = style == BurrowStyleWinter ? [self melt:picture off:stage icon:body radius:radius]
        : style == BurrowStyleSummer ? [self wash:picture off:stage icon:body radius:radius]
        : style == BurrowStyleFall ? [self blow:picture off:stage icon:body amount:amount]
        : [self duck:picture off:stage icon:body radius:radius amount:amount];
    [self leave:style on:stage after:time * 0.7];
    if (haptics) [self feel:style time:time];

    __weak BurrowCoverView *view = cover;
    __weak UIView *lowered = icon;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((time + 0.8) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (stage.superlayer) [view landed];
        lowered.layer.zPosition = 0;
    });
}

#pragma mark - Each style

static CALayer *BurrowInside(CALayer *stage, CGFloat radius) {
    CALayer *inside = [CALayer layer];
    inside.frame = stage.bounds;
    inside.cornerRadius = radius;
    inside.cornerCurve = kCACornerCurveContinuous;
    inside.masksToBounds = YES;
    [stage addSublayer:inside];
    return inside;
}

+ (NSTimeInterval)duck:(BurrowCover *)picture off:(CALayer *)stage icon:(CALayer *)body radius:(CGFloat)radius amount:(CGFloat)amount {
    CGFloat size = CGRectGetWidth(stage.bounds), unit = size / 60;
    CALayer *meadow = BurrowPicture(picture.image, CGRectMake(0, 0, size, size));
    meadow.anchorPoint = CGPointMake(0.5, 1);
    meadow.position = CGPointMake(size / 2, size);
    [BurrowInside(stage, radius) addSublayer:meadow];
    NSMutableArray *sway = [NSMutableArray array];
    for (int i = 0; i <= 36; i++) { // the wind goes through it then it is gone
        CGFloat t = i / 36.0, wind = sin(t * 3.4 * M_PI) * 0.16 * sin(MIN(t * 1.5, 1) * M_PI), sink = pow(MAX((t - 0.42) / 0.58, 0), 1.9), hop = sin(MIN(MAX((t - 0.24) / 0.24, 0), 1) * M_PI) * 0.07;
        CATransform3D move = CATransform3DMakeTranslation(0, size * 1.04 * sink, 0);
        move.m21 = -wind;
        move.m22 = 1 + hop;
        [sway addObject:@(move)];
    }
    BurrowMove(meadow, @"transform", sway, 0, 0.95, kCAMediaTimingFunctionLinear);

    int petals = 8 + (int)lround(amount * 10);
    for (int i = 0; i < petals; i++) {
        CGFloat big = BurrowRange(3.4, 5.6) * unit, start = 0.3 + 0.022 * i, x = size * BurrowRange(0.06, 0.94), y = size * BurrowRange(0.45, 0.9), away = (x - size / 2) * 0.5 + BurrowRange(-12, 12) * unit, up = BurrowRange(30, 58) * unit;
        CALayer *petal = BurrowPicture(BurrowPicked(BurrowPiecePetal, i % 3), CGRectMake(0, 0, big, big));
        petal.position = CGPointMake(x, y);
        petal.opacity = 0;
        [stage addSublayer:petal];
        BurrowMove(petal, @"transform.translation.y", @[@0, @(-up * 0.62), @(-up * 0.94), @(-up), @(-up * 0.93), @(-up * 0.78)], start, 0.95, kCAMediaTimingFunctionLinear);
        BurrowMove(petal, @"transform.translation.x", @[@0, @(away * 0.5), @(away * 0.75), @(away)], start, 0.95, kCAMediaTimingFunctionEaseOut);
        BurrowMove(petal, @"transform.rotation.z", @[@(BurrowRange(-3, 3)), @(BurrowRange(-5, 5))], start, 0.95, kCAMediaTimingFunctionEaseOut);
        BurrowMove(petal, @"transform.rotation.x", @[@0, @(BurrowRange(3, 7))], start, 0.95, kCAMediaTimingFunctionLinear);
        BurrowMove(petal, @"opacity", @[@0, @1, @1, @1, @0.9, @0], start, 0.95, kCAMediaTimingFunctionLinear);
    }
    BurrowNudge(body, @"transform.scale", @[@1, @0.95, @1.035, @0.985, @1.01, @1], 0.3, 0.65);
    return 1.15;
}

+ (NSTimeInterval)wash:(BurrowCover *)picture off:(CALayer *)stage icon:(CALayer *)body radius:(CGFloat)radius {
    CGFloat size = CGRectGetWidth(stage.bounds), unit = size / 60, wide = size * 1.6, tall = size * 1.5;
    CALayer *inside = BurrowInside(stage, radius), *sand = BurrowPicture(picture.image, stage.bounds);
    UIBezierPath *crest = [UIBezierPath bezierPath];
    for (int i = 0; i <= 48; i++) {
        CGFloat x = wide * i / 48, y = (4 + 2.4 * sin(x / unit * 0.13 + 1) + 1.1 * sin(x / unit * 0.31)) * unit;
        if (i == 0) [crest moveToPoint:CGPointMake(x, y)];
        else [crest addLineToPoint:CGPointMake(x, y)];
    }
    UIBezierPath *full = [crest copy];
    [full addLineToPoint:CGPointMake(wide, tall)];
    [full addLineToPoint:CGPointMake(0, tall)];
    [full closePath];

    enum { steps = 40 };
    CGFloat time = 1.15, high = -9 * unit, low = size + 3 * unit;
    NSMutableArray *water = [NSMutableArray array], *left = [NSMutableArray array], *drag = [NSMutableArray array];
    for (int i = 0; i <= steps; i++) {
        CGFloat t = i / (CGFloat)steps, up = MIN(t / 0.45, 1), down = MAX((t - 0.52) / 0.48, 0);
        CGFloat gone = down * down * (3 - 2 * down), y = low + (high - low) * (1 - pow(1 - up, 2.2)) * (1 - gone), x = sin(t * 5) * 6 * unit;
        [water addObject:@(CGPointMake(size / 2 + x, y))];
        [left addObject:@(CGPointMake(size / 2 + x, t < 0.52 ? high : y))]; // no sand where the water has been
        [drag addObject:@(gone * 16 * unit)];
    }
    CALayer *(^sheet)(UIBezierPath *, UIColor *, UIColor *, CGFloat) = ^CALayer *(UIBezierPath *path, UIColor *fill, UIColor *line, CGFloat thick) {
        CAShapeLayer *shape = [CAShapeLayer layer];
        shape.bounds = CGRectMake(0, 0, wide, tall);
        shape.anchorPoint = CGPointMake(0.5, 0);
        shape.position = CGPointMake(size / 2, low);
        shape.path = path.CGPath;
        shape.fillColor = fill.CGColor;
        shape.strokeColor = line.CGColor;
        shape.lineWidth = thick;
        return shape;
    };
    CALayer *rest = [CALayer layer]; // the mask stays put only its shape moves
    rest.frame = stage.bounds;
    CALayer *shape = sheet(full, UIColor.blackColor, nil, 0);
    [rest addSublayer:shape];
    CALayer *beach = [CALayer layer];
    beach.frame = stage.bounds;
    [inside addSublayer:beach];
    [beach addSublayer:sand];
    beach.mask = rest;
    BurrowMove(shape, @"position", left, 0, time, kCAMediaTimingFunctionLinear);
    BurrowMove(sand, @"transform.translation.y", drag, 0, time, kCAMediaTimingFunctionLinear);
    BurrowMove(sand, @"opacity", @[@1, @1, @1, @0.75, @0.35, @0], 0, time, kCAMediaTimingFunctionLinear);

    CALayer *wave = sheet(full, nil, nil, 0);
    CAGradientLayer *blue = [CAGradientLayer layer];
    blue.frame = wave.bounds;
    blue.colors = @[(id)[UIColor colorWithRed:0.62 green:0.92 blue:0.95 alpha:0.72].CGColor, (id)[UIColor colorWithRed:0.24 green:0.74 blue:0.90 alpha:0.86].CGColor, (id)[UIColor colorWithRed:0.10 green:0.52 blue:0.82 alpha:0.9].CGColor];
    blue.locations = @[@0, @0.22, @0.8];
    blue.mask = sheet(full, UIColor.blackColor, nil, 0);
    blue.mask.position = CGPointMake(wide / 2, 0);
    [wave addSublayer:blue];
    UIBezierPath *second = [crest copy];
    [second applyTransform:CGAffineTransformMakeTranslation(-3 * unit, 5.5 * unit)];
    for (int i = 0; i < 3; i++) { // foam
        CALayer *foam = sheet(i == 1 ? second : crest, nil, [UIColor colorWithWhite:1 alpha:i ? i == 1 ? 0.5 : 1 : 0.35], (i ? i == 1 ? 0.9 : 2.2 : 5.5) * unit);
        foam.position = CGPointMake(wide / 2, 0);
        [wave addSublayer:foam];
    }
    for (int i = 0; i < 22; i++) {
        CGFloat r = BurrowRange(0.5, 1.7) * unit, x = wide * (i + BurrowRange(0, 1)) / 22;
        CALayer *bubble = [CALayer layer];
        bubble.frame = CGRectMake(x - r, (4 + 2.4 * sin(x / unit * 0.13 + 1)) * unit + BurrowRange(-1.6, 7) * unit - r, r * 2, r * 2);
        bubble.cornerRadius = r;
        bubble.backgroundColor = [UIColor colorWithWhite:1 alpha:BurrowRange(0.6, 1)].CGColor;
        [wave addSublayer:bubble];
    }
    [inside addSublayer:wave];
    BurrowMove(wave, @"position", water, 0, time, kCAMediaTimingFunctionLinear);
    BurrowNudge(body, @"transform.translation.y", @[@0, @(-2.5 * unit), @(-1 * unit), @(1.5 * unit), @0], 0.15, 0.95);
    return 1.15;
}

+ (NSTimeInterval)blow:(BurrowCover *)picture off:(CALayer *)stage icon:(CALayer *)body amount:(CGFloat)amount {
    CGFloat size = CGRectGetWidth(stage.bounds), unit = size / 60;
    CALayer *pile = BurrowPicture(picture.image, stage.bounds);
    CAGradientLayer *edge = [CAGradientLayer layer];
    edge.colors = @[(id)UIColor.clearColor.CGColor, (id)UIColor.blackColor.CGColor];
    edge.startPoint = CGPointMake(0.40, 0.485);
    edge.endPoint = CGPointMake(0.48, 0.515);
    edge.bounds = CGRectMake(0, 0, size * 4, size * 2);
    edge.position = CGPointMake(size * 1.95, size / 2);
    pile.mask = edge;
    [stage addSublayer:pile];
    BurrowMove(edge, @"position.x", @[@(size * -0.4), @(size * 1.95)], 0.06, 0.6, kCAMediaTimingFunctionEaseInEaseOut);
    BurrowMove(pile, @"transform.translation.x", @[@0, @(3 * unit)], 0.08, 0.5, kCAMediaTimingFunctionEaseIn);

    int leaves = 10 + (int)lround(amount * 16);
    for (int i = 0; i < leaves; i++) { // they take off right where the edge is
        CGFloat across = (i + BurrowRange(0, 1)) / leaves, start = 0.14 + across * 0.40, big = BurrowRange(11, 15) * unit, time = BurrowRange(0.72, 0.95);
        CGFloat x = size * (0.04 + across * 0.92), y = size * (i % 4 ? BurrowRange(0.5, 0.95) : BurrowRange(0.1, 0.5)), far = size * BurrowRange(0.75, 1.25), up = BurrowRange(14, 40) * unit, loop = BurrowRange(5, 10) * unit;
        CALayer *leaf = BurrowPicture(BurrowPicked(BurrowPieceLeaf, i % 6), CGRectMake(0, 0, big, big));
        leaf.position = CGPointMake(x, y);
        leaf.opacity = 0;
        [stage addSublayer:leaf];
        NSMutableArray *path = [NSMutableArray array];
        CGFloat phase = BurrowRange(0, 2 * M_PI);
        for (int step = 0; step <= 20; step++) { // in little loops
            CGFloat t = step / 20.0, turn = phase + t * 2.2 * M_PI, along = pow(t, 1.35);
            [path addObject:@(CGPointMake(x + far * along + (sin(turn) - sin(phase)) * loop * t, y - up * sin(t * M_PI * 0.72) + (cos(turn) - cos(phase)) * loop * t))];
        }
        BurrowMove(leaf, @"position", path, start, time, kCAMediaTimingFunctionLinear);
        BurrowMove(leaf, @"transform.rotation.z", @[@(phase), @(phase + BurrowRange(3, 7))], start, time, kCAMediaTimingFunctionLinear);
        BurrowMove(leaf, @"transform.rotation.x", @[@0, @(BurrowRange(-6, 6))], start, time, kCAMediaTimingFunctionLinear);
        BurrowMove(leaf, @"opacity", @[@0, @1, @1, @1, @1, @1, @0.8, @0], start, time, kCAMediaTimingFunctionLinear);
    }
    BurrowNudge(body, @"transform.rotation.z", @[@0, @0.075, @0.05, @-0.025, @0], 0.05, 0.75);
    return 1.1;
}

+ (NSTimeInterval)melt:(BurrowCover *)picture off:(CALayer *)stage icon:(CALayer *)body radius:(CGFloat)radius {
    CGFloat size = CGRectGetWidth(stage.bounds), unit = size / 60;
    CALayer *snow = BurrowInside(stage, radius);
    CALayer *whole = BurrowPicture(picture.image, stage.bounds); // while it shivers
    whole.opacity = 0;
    [snow addSublayer:whole];
    CGFloat start = 0.36, time = 0.85;
    BurrowShow(whole, -0.1, start + 0.1);
    enum { strips = 20, steps = 24 };
    int count = (int)picture.pixels;
    CGFloat wave = BurrowRange(0, 2 * M_PI), edges[strips + 1], down[strips + 1][steps + 1];
    for (int i = 0; i <= strips; i++) { // some parts run down sooner than others
        edges[i] = round((CGFloat)i * count / strips) / count;
        CGFloat x = edges[i] * 60, early = 0.5 + 0.30 * sin(x * 0.17 + wave) + 0.15 * sin(x * 0.36 + wave * 2) + 0.05 * sin(x * 0.71 + 4);
        for (int step = 0; step <= steps; step++) down[i][step] = pow(MIN(MAX((step / (CGFloat)steps - 0.11 * (1 - early)) / 0.89, 0), 1), 1.7) * size * 1.02;
    }
    for (int i = 0; i < strips; i++) { // slanted so that they always meet that makes it one smooth wave
        CGFloat wide = (edges[i + 1] - edges[i]) * size;
        NSMutableArray *path = [NSMutableArray array];
        for (int step = 0; step <= steps; step++) {
            CATransform3D slide = CATransform3DMakeTranslation(0, (down[i][step] + down[i + 1][step]) / 2, 0);
            slide.m12 = (down[i + 1][step] - down[i][step]) / wide;
            [path addObject:@(slide)];
        }
        CALayer *strip = BurrowPicture(picture.image, CGRectMake(edges[i] * size, 0, wide, size));
        strip.contentsRect = CGRectMake(edges[i], 0, edges[i + 1] - edges[i], 1);
        strip.opacity = 0;
        [snow addSublayer:strip];
        BurrowMove(strip, @"transform", path, start, time, kCAMediaTimingFunctionLinear);
        BurrowShow(strip, start, time + 0.1);
    }

    for (int i = 0; i < 8; i++) {
        CGFloat wide = BurrowRange(2.6, 4.4) * unit, x = size * (0.13 + 0.105 * i) + BurrowRange(-2, 2) * unit, start = 0.5 + 0.09 * ((i * 5) % 8);
        CAShapeLayer *drop = [CAShapeLayer layer];
        UIBezierPath *path = [UIBezierPath bezierPath];
        [path moveToPoint:CGPointMake(wide / 2, 0)];
        [path addCurveToPoint:CGPointMake(wide / 2, wide * 1.55) controlPoint1:CGPointMake(wide * 0.62, wide * 0.55) controlPoint2:CGPointMake(wide * 1.45, wide * 1.55)];
        [path addCurveToPoint:CGPointMake(wide / 2, 0) controlPoint1:CGPointMake(-wide * 0.45, wide * 1.55) controlPoint2:CGPointMake(wide * 0.38, wide * 0.55)];
        drop.path = path.CGPath;
        drop.fillColor = [UIColor colorWithRed:0.66 green:0.85 blue:0.99 alpha:0.95].CGColor;
        drop.strokeColor = [UIColor colorWithWhite:1 alpha:0.9].CGColor;
        drop.lineWidth = 0.5;
        drop.bounds = CGRectMake(0, 0, wide, wide * 1.55);
        drop.anchorPoint = CGPointMake(0.5, 0);
        drop.position = CGPointMake(x, size - 1.5 * unit);
        drop.opacity = 0;
        [stage addSublayer:drop];
        BurrowMove(drop, @"transform.scale", @[@0.1, @1], start, 0.22, kCAMediaTimingFunctionEaseOut); // hangs there first
        BurrowMove(drop, @"position.y", @[@(size - 1.5 * unit), @(size + BurrowRange(24, 36) * unit)], start + 0.2, 0.42, kCAMediaTimingFunctionEaseIn);
        BurrowMove(drop, @"opacity", @[@0, @1, @1, @1, @0], start, 0.62, kCAMediaTimingFunctionLinear);
    }
    BurrowNudge(body, @"transform.rotation.z", @[@0, @0.045, @-0.045, @0.04, @-0.035, @0.02, @0], 0, 0.36);
    return 1.3;
}

#pragma mark - Finishing touches

+ (void)feel:(BurrowStyle)style time:(NSTimeInterval)time {
    static const float spring[][2] = {{0.12, 0.25}, {0.3, 0.35}, {0.42, 0.55}, {0.54, 0.4}, {0.66, 0.3}, {0.78, 0.2}};
    static const float winter[][2] = {{0.02, 0.5}, {0.1, 0.5}, {0.18, 0.4}, {0.6, 0.2}, {0.9, 0.2}, {1.05, 0.25}};
    static const float summer[][2] = {{0.08, 0.3}, {0.2, 0.45}, {0.32, 0.6}, {0.46, 0.65}, {0.7, 0.4}, {0.9, 0.25}};
    static const float fall[][2] = {{0.1, 0.3}, {0.2, 0.5}, {0.3, 0.6}, {0.4, 0.55}, {0.52, 0.4}, {0.66, 0.25}};
    const float (*beats)[2] = style == BurrowStyleSpring ? spring : style == BurrowStyleWinter ? winter : style == BurrowStyleSummer ? summer : fall;
    int count = sizeof(spring) / sizeof(spring[0]);
    UIImpactFeedbackGenerator *soft = [[UIImpactFeedbackGenerator alloc] initWithStyle:style == BurrowStyleFall ? UIImpactFeedbackStyleLight : UIImpactFeedbackStyleSoft];
    UIImpactFeedbackGenerator *done = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleRigid];
    [soft prepare];
    for (int i = 0; i < count; i++) {
        CGFloat strength = beats[i][1];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(beats[i][0] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [soft impactOccurredWithIntensity:strength]; });
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(time * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [done impactOccurredWithIntensity:0.6]; });
}

+ (void)leave:(BurrowStyle)style on:(CALayer *)stage after:(NSTimeInterval)start {
    CGFloat size = CGRectGetWidth(stage.bounds), unit = size / 60;
    __block CALayer *thing = [CALayer layer];
    void (^add)(UIBezierPath *, UIColor *, UIColor *, CGFloat) = ^(UIBezierPath *path, UIColor *fill, UIColor *line, CGFloat wide) {
        CAShapeLayer *shape = [CAShapeLayer layer];
        [path applyTransform:CGAffineTransformMakeScale(unit, unit)];
        shape.path = path.CGPath;
        shape.fillColor = fill.CGColor;
        shape.strokeColor = line.CGColor;
        shape.lineWidth = wide * unit;
        shape.lineCap = kCALineCapRound;
        [thing addSublayer:shape];
    };
    if (style == BurrowStyleWinter) {
        for (int layer = 0; layer < 2; layer++) { // the first one is an outline for white icons
            UIBezierPath *flake = [UIBezierPath bezierPath];
            for (int arm = 0; arm < 6; arm++) {
                CGFloat angle = arm * M_PI / 3;
                [flake moveToPoint:CGPointZero];
                [flake addLineToPoint:CGPointMake(cos(angle) * 5, sin(angle) * 5)];
                for (int side = -1; side <= 1; side += 2) {
                    [flake moveToPoint:CGPointMake(cos(angle) * 2.8, sin(angle) * 2.8)];
                    [flake addLineToPoint:CGPointMake(cos(angle) * 2.8 + cos(angle + side * 0.9) * 1.9, sin(angle) * 2.8 + sin(angle + side * 0.9) * 1.9)];
                }
            }
            add(flake, nil, layer ? UIColor.whiteColor : [UIColor colorWithRed:0.45 green:0.66 blue:0.88 alpha:0.75], layer ? 0.75 : 1.7);
        }
    } else if (style == BurrowStyleSummer) { // a bubble
        add([UIBezierPath bezierPathWithOvalInRect:CGRectMake(-4.5, -4.5, 9, 9)], [UIColor colorWithRed:0.60 green:0.88 blue:0.98 alpha:0.35], [UIColor colorWithRed:0.30 green:0.66 blue:0.88 alpha:0.8], 0.9);
        add([UIBezierPath bezierPathWithOvalInRect:CGRectMake(-4, -4, 8, 8)], nil, [UIColor colorWithWhite:1 alpha:0.85], 0.5);
        add([UIBezierPath bezierPathWithOvalInRect:CGRectMake(-2.8, -3, 2, 1.6)], UIColor.whiteColor, nil, 0);
    } else if (style == BurrowStyleFall) [thing addSublayer:BurrowPicture(BurrowPicked(BurrowPieceLeaf, 0), CGRectMake(-7.5 * unit, -7.5 * unit, 15 * unit, 15 * unit))];
    else for (int side = -1; side <= 1; side += 2) { // a butterfly
        CALayer *wing = [CALayer layer], *whole = thing;
        thing = wing;
        UIBezierPath *upper = [UIBezierPath bezierPath], *lower = [UIBezierPath bezierPath];
        [upper moveToPoint:CGPointMake(0, 0.5)];
        [upper addCurveToPoint:CGPointMake(side * 5.6, -4.6) controlPoint1:CGPointMake(side * 0.6, -3) controlPoint2:CGPointMake(side * 3.4, -6.6)];
        [upper addCurveToPoint:CGPointMake(0, 0.5) controlPoint1:CGPointMake(side * 7.4, -2) controlPoint2:CGPointMake(side * 3.6, 0.8)];
        [lower moveToPoint:CGPointMake(0, 0)];
        [lower addCurveToPoint:CGPointMake(side * 3.4, 4.6) controlPoint1:CGPointMake(side * 4.4, 0) controlPoint2:CGPointMake(side * 5.4, 3.4)];
        [lower addCurveToPoint:CGPointMake(0, 0) controlPoint1:CGPointMake(side * 1.6, 5.4) controlPoint2:CGPointMake(side * 0.4, 2.6)];
        UIColor *line = [UIColor colorWithRed:0.60 green:0.26 blue:0.44 alpha:1];
        add(lower, [UIColor colorWithRed:1 green:0.80 blue:0.55 alpha:1], line, 0.5);
        add(upper, [UIColor colorWithRed:0.99 green:0.62 blue:0.70 alpha:1], line, 0.5);
        add([UIBezierPath bezierPathWithOvalInRect:CGRectMake(side * 3.9 - 0.8, -4, 1.6, 1.6)], UIColor.whiteColor, nil, 0);
        thing = whole;
        [thing addSublayer:wing];
        BurrowMove(wing, @"transform.scale.x", @[@1, @0.25, @1, @0.25, @1, @0.25, @1, @0.25, @1, @0.25, @1, @0.25, @1], start, 1, kCAMediaTimingFunctionLinear);
        if (side == 1) add([UIBezierPath bezierPathWithRoundedRect:CGRectMake(-0.55, -2.6, 1.1, 6) cornerRadius:0.55], [UIColor colorWithRed:0.35 green:0.17 blue:0.26 alpha:1], nil, 0);
    }
    BOOL up = style == BurrowStyleSpring || style == BurrowStyleSummer;
    CGFloat x = size * BurrowRange(0.4, 0.6), sway = (arc4random_uniform(2) ? 1 : -1) * 6 * unit, turn = sway > 0 ? 1 : -1;
    thing.position = CGPointMake(x, size / 2);
    thing.opacity = 0;
    [stage addSublayer:thing];
    BurrowMove(thing, @"position.y", up ? @[@(size * 0.62), @(size * -0.3)] : @[@(size * 0.12), @(size * 1.18)], start, 1, kCAMediaTimingFunctionLinear);
    CAKeyframeAnimation *side = BurrowFrames(@"position.x", @[@(x), @(x + sway), @(x - sway * 0.7), @(x + sway * 0.8)], start, 1);
    side.calculationMode = kCAAnimationCubic;
    [thing addAnimation:side forKey:@"position.x"];
    BurrowMove(thing, @"transform.rotation.z", up ? @[@0, @(turn * 0.35), @(-turn * 0.25), @(turn * 0.3)] : @[@0, @(turn * 2.4)], start, 1, kCAMediaTimingFunctionLinear);
    BurrowMove(thing, @"opacity", @[@0, @1, @1, @1, @0], start, 1, kCAMediaTimingFunctionLinear);
}

@end
