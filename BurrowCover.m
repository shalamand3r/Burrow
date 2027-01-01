#import "BurrowCover.h"
#import <UIKit/UIKit.h>

static const int BurrowVariants = 10; // different pictures to go around

#pragma mark - Random

static uint32_t BurrowHash(uint32_t x) {
    x ^= x >> 16; x *= 0x7feb352d; x ^= x >> 15; x *= 0x846ca68b; x ^= x >> 16;
    return x;
}

static float BurrowRandom(uint32_t *state) {
    *state = BurrowHash(*state + 0x9e3779b9);
    return (*state >> 8) / 16777216.0f;
}

static float BurrowBetween(uint32_t *state, float low, float high) { return low + (high - low) * BurrowRandom(state); }

static float BurrowSmooth(float low, float high, float x) {
    float t = fminf(fmaxf((x - low) / (high - low), 0), 1);
    return t * t * (3 - 2 * t);
}

static float BurrowLattice(int x, int y, uint32_t seed) {
    return (BurrowHash((uint32_t)x * 374761393u + (uint32_t)y * 668265263u + seed * 2246822519u) >> 8) / 16777216.0f;
}

static float BurrowNoise(float x, float y, uint32_t seed) {
    int left = (int)floorf(x), top = (int)floorf(y);
    float u = BurrowSmooth(0, 1, x - left), v = BurrowSmooth(0, 1, y - top);
    float a = BurrowLattice(left, top, seed), b = BurrowLattice(left + 1, top, seed);
    float c = BurrowLattice(left, top + 1, seed), d = BurrowLattice(left + 1, top + 1, seed);
    return (a + (b - a) * u) * (1 - v) + (c + (d - c) * u) * v;
}

static float BurrowClouds(float x, float y, uint32_t seed, int octaves) {
    float sum = 0, weight = 0.5f, total = 0;
    for (int i = 0; i < octaves; i++) {
        sum += BurrowNoise(x, y, seed + i * 101) * weight;
        total += weight;
        weight *= 0.5f;
        x = x * 2.03f + 17.1f;
        y = y * 2.03f + 9.7f;
    }
    return sum / total;
}

#pragma mark - Shapes

typedef struct { float red, green, blue; } BurrowColor;

static void BurrowStroke(CGContextRef context, CGPathRef path, BurrowColor color, float alpha, float width) {
    CGContextSetRGBStrokeColor(context, color.red, color.green, color.blue, alpha);
    CGContextSetLineWidth(context, width);
    CGContextAddPath(context, path);
    CGContextStrokePath(context);
}

static const float BurrowHome = 0.93f; // somebody moves in above this

static void BurrowDot(CGContextRef context, float x, float y, float wide, float high, BurrowColor color, float alpha) {
    CGContextSetRGBFillColor(context, color.red, color.green, color.blue, alpha);
    CGContextFillEllipseInRect(context, CGRectMake(x - wide, y - high, wide * 2, high * 2));
}

static void BurrowBall(CGContextRef context, float x, float y, float r, BurrowColor light, BurrowColor dark) {
    CGFloat parts[] = {light.red, light.green, light.blue, 1, dark.red, dark.green, dark.blue, 1};
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGGradientRef gradient = CGGradientCreateWithColorComponents(space, parts, NULL, 2);
    CGContextSaveGState(context);
    CGContextAddEllipseInRect(context, CGRectMake(x - r, y - r, r * 2, r * 2));
    CGContextClip(context);
    CGContextDrawRadialGradient(context, gradient, CGPointMake(x - r * 0.3, y - r * 0.4), 0, CGPointMake(x, y), r * 1.15, kCGGradientDrawsAfterEndLocation);
    CGContextRestoreGState(context);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
}

#pragma mark - The picture

static uint8_t BurrowByte(float value) { return (uint8_t)(fminf(fmaxf(value, 0), 1) * 255 + 0.5f); }

static float BurrowInset(float x, float y, float size, float radius) {
    float half = size / 2, dx = fabsf(x - half) - (half - radius), dy = fabsf(y - half) - (half - radius);
    return radius - hypotf(fmaxf(dx, 0), fmaxf(dy, 0)) - fminf(fmaxf(dx, dy), 0);
}

static CGPoint BurrowSpot(uint32_t *state, float size, float radius, float edge) {
    CGPoint point = CGPointZero;
    for (int tries = 0; tries < 12; tries++) {
        point = CGPointMake(BurrowBetween(state, 0, size), BurrowBetween(state, 0, size));
        float inset = BurrowInset(point.x, point.y, size, radius);
        if (inset > 1 && BurrowRandom(state) < 1 - edge * BurrowSmooth(0, size * 0.42f, inset)) break;
    }
    return point;
}

@implementation BurrowCover {
    NSMutableData *_data;
}

static NSMutableDictionary<NSString *, BurrowCover *> *BurrowPictures; // use these three inside of @synchronized(burrowcover.class)
static NSMutableDictionary<NSString *, NSValue *> *BurrowShapes;
static NSUInteger BurrowPreparing;

+ (void)initialize {
    if (self != BurrowCover.class) return;
    BurrowPictures = [NSMutableDictionary dictionary];
    BurrowShapes = [NSMutableDictionary dictionary];
}

static uint32_t BurrowVariant(uint32_t seed) { return BurrowHash(seed % BurrowVariants * 7919 + 11); }

static int BurrowStep(CGFloat level) { return (int)lround(MIN(MAX(level, 0), 1) * BurrowSteps); }

static NSString *BurrowKey(uint32_t seed, int step, BurrowShape shape, BurrowLook look) {
    return [NSString stringWithFormat:@"%u-%d-%.1f-%.0f-%.1f-%ld-%d", seed % BurrowVariants, step, shape.size, shape.scale, shape.radius, (long)look.style, look.details];
}

+ (instancetype)coverWithSeed:(uint32_t)seed level:(CGFloat)level shape:(BurrowShape)shape look:(BurrowLook)look {
    int step = BurrowStep(level);
    if (step == 0 || shape.size < 8 || shape.scale < 1) return nil;
    NSString *key = BurrowKey(seed, step, shape, look);
    BurrowCover *cover;
    @synchronized(BurrowCover.class) { cover = BurrowPictures[key]; }
    if (cover) return cover;
    cover = [[self alloc] initWithSeed:BurrowVariant(seed) level:step / (float)BurrowSteps shape:shape look:look];
    @synchronized(BurrowCover.class) { BurrowPictures[key] = cover; }
    return cover;
}

+ (instancetype)readyCoverWithSeed:(uint32_t)seed level:(CGFloat)level shape:(BurrowShape)shape look:(BurrowLook)look exact:(BOOL *)exact {
    int wanted = BurrowStep(level);
    @synchronized(BurrowCover.class) {
        for (int step = wanted; step > MAX(wanted - 4, 0); step--) {
            BurrowCover *cover = BurrowPictures[BurrowKey(seed, step, shape, look)];
            if (!cover) continue;
            *exact = step == wanted;
            return cover;
        }
    }
    *exact = NO;
    return nil;
}

+ (BOOL)addShape:(BurrowShape)shape {
    if (shape.size < 8 || shape.scale < 1) return NO;
    NSString *key = BurrowKey(0, 0, shape, (BurrowLook){0});
    @synchronized(BurrowCover.class) {
        if (BurrowShapes[key]) return NO;
        BurrowShapes[key] = [NSValue valueWithBytes:&shape objCType:@encode(BurrowShape)];
    }
    return YES;
}

+ (void)prepareLevels:(NSDictionary<NSString *, NSNumber *> *)levels look:(BurrowLook)look {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.shalamand3r.lint.prepare", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0)); });
    NSMutableSet<NSString *> *needed = [NSMutableSet set];
    NSMutableArray<dispatch_block_t> *missing = [NSMutableArray array];
    @synchronized(BurrowCover.class) {
        NSUInteger turn = ++BurrowPreparing; // whatever is still left of the last time stops
        for (NSValue *value in BurrowShapes.allValues) {
            BurrowShape shape;
            [value getValue:&shape size:sizeof(shape)];
            for (NSString *app in levels) {
                uint32_t seed = BurrowSeed(app);
                CGFloat level = levels[app].doubleValue;
                NSString *key = BurrowKey(seed, BurrowStep(level), shape, look);
                if (BurrowStep(level) == 0 || [needed containsObject:key]) continue;
                [needed addObject:key];
                if (BurrowPictures[key]) continue;
                [missing addObject:^{
                    @synchronized(BurrowCover.class) { if (turn != BurrowPreparing) return; }
                    @autoreleasepool { [BurrowCover coverWithSeed:seed level:level shape:shape look:look]; }
                }];
            }
        }
        for (NSString *key in BurrowPictures.allKeys) if (![needed containsObject:key]) [BurrowPictures removeObjectForKey:key];
    }
    for (dispatch_block_t draw in missing) dispatch_async(queue, draw);
}

- (instancetype)initWithSeed:(uint32_t)seed level:(float)level shape:(BurrowShape)shape look:(BurrowLook)look {
    if (!(self = [super init])) return nil;
    float size = shape.size, scale = shape.scale, radius = shape.radius;
    _pixels = (size_t)lroundf(size * scale);
    _data = [NSMutableData dataWithLength:_pixels * _pixels * 4];
    uint8_t *bytes = _data.mutableBytes;

    if (look.style == BurrowStyleWinter) [self drawSnow:bytes seed:seed level:level size:size scale:scale details:look.details];
    else if (look.style == BurrowStyleSummer) [self drawSand:bytes seed:seed level:level size:size scale:scale details:look.details];

    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(bytes, _pixels, _pixels, 8, _pixels * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(context, 0, _pixels);
    CGContextScaleCTM(context, scale, -scale);
    CGContextSetLineCap(context, kCGLineCapRound);
    CGContextSetLineJoin(context, kCGLineJoinRound);
    if (look.style == BurrowStyleWinter) [self drawFlakes:context seed:seed level:level size:size radius:radius details:look.details];
    else if (look.style == BurrowStyleSummer && look.details) [self drawBeach:context seed:seed level:level size:size];
    else if (look.style == BurrowStyleFall) [self drawFall:context seed:seed level:level size:size radius:radius details:look.details];
    else if (look.style == BurrowStyleSpring) [self drawSpring:context seed:seed level:level size:size radius:radius details:look.details];

    UIBezierPath *outside = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size, size) cornerRadius:radius];
    [outside appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(-1, -1, size + 2, size + 2)]];
    CGContextSetBlendMode(context, kCGBlendModeDestinationOut);
    CGContextSetRGBFillColor(context, 0, 0, 0, 1);
    CGContextAddPath(context, outside.CGPath);
    CGContextEOFillPath(context);
    CGContextRelease(context);

    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)_data);
    _image = CGImageCreate(_pixels, _pixels, 8, 32, _pixels * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast, provider, NULL, true, kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(space);
    return self;
}

- (void)dealloc {
    CGImageRelease(_image);
}

#pragma mark - Winter

static float BurrowSnowCap(float x, uint32_t seed, float level) { return level * (13 + 26 * BurrowClouds(x / 13, 0.5f, seed, 2)); }
static float BurrowSnowPile(float x, uint32_t seed, float level) { return BurrowSmooth(0.2f, 1, level) * (2 + 13 * BurrowClouds(x / 16, 7.5f, seed + 5, 2)); }

- (void)drawSnow:(uint8_t *)bytes seed:(uint32_t)seed level:(float)level size:(float)size scale:(float)scale details:(BOOL)details {
    int count = (int)_pixels;
    float unit = 60 / size;
    for (int x = 0; x < count; x++) {
        float px = (x + 0.5f) / scale * unit;
        float cap = BurrowSnowCap(px, seed, level), pile = BurrowSnowPile(px, seed, level);
        for (int y = 0; y < count; y++) {
            float py = (y + 0.5f) / scale * unit;
            float above = cap - py, below = py - (60 - pile), inside = MAX(above, below);
            float powder = BurrowClouds(px / 2.2f, py / 2.2f, seed + 31, 2) - 0.5f;
            float dusting = BurrowSmooth(0.25f, 1, BurrowClouds(px / 15, py / 15, seed + 9, 2)) * (0.75f + powder) * level * 0.42f;
            float snow = BurrowSmooth(-0.5f, 0.7f, inside), alpha = MAX(snow * 0.97f, dusting);
            float round = above > below ? BurrowSmooth(0, 6, above) : 0.55f + 0.45f * BurrowSmooth(3, 0, below);
            float light = snow > 0.02f ? 0.80f + 0.20f * round + powder * 0.07f + (details && BurrowLattice(x, y, seed + 61) > 0.992f ? 0.2f : 0) : 0.98f; // with a glint here and there
            float shadow = snow < 1 && cap > 1 ? BurrowSmooth(-3.2f, 0, above) * 0.26f * (1 - alpha) : 0; // on the icon below the cap
            uint8_t *pixel = bytes + (y * count + x) * 4;
            pixel[0] = BurrowByte(MIN(light * 0.965f, 1) * alpha + 0.10f * shadow);
            pixel[1] = BurrowByte(MIN(light * 0.985f, 1) * alpha + 0.16f * shadow);
            pixel[2] = BurrowByte(MIN(light * 0.94f + 0.08f, 1) * alpha + 0.30f * shadow);
            pixel[3] = BurrowByte(alpha + shadow);
        }
    }
}

- (void)drawFlakes:(CGContextRef)context seed:(uint32_t)seed level:(float)level size:(float)size radius:(float)radius details:(BOOL)details {
    float unit = size / 60;
    for (int i = 0; details && i < 5; i++) { // icicles
        uint32_t state = seed + i * 3001 + 71;
        float x = (i + BurrowBetween(&state, 0.25, 0.75)) * 12, birth = BurrowBetween(&state, 0.35, 0.8);
        float length = BurrowBetween(&state, 5, 10.5) * BurrowSmooth(birth, birth + 0.35f, level), wide = 0.9f + length * 0.07f;
        if (length < 1) continue;
        float top = BurrowSnowCap(x, seed, level) - 1.2f;
        CGMutablePathRef ice = CGPathCreateMutable();
        CGPathMoveToPoint(ice, NULL, (x - wide) * unit, top * unit);
        CGPathAddQuadCurveToPoint(ice, NULL, (x - wide * 0.35f) * unit, (top + length * 0.5f) * unit, x * unit, (top + length + 1.2f) * unit);
        CGPathAddQuadCurveToPoint(ice, NULL, (x + wide * 0.35f) * unit, (top + length * 0.5f) * unit, (x + wide) * unit, top * unit);
        CGFloat parts[] = {0.80, 0.84, 0.88, 0, 0.82, 0.88, 0.94, 0.95, 0.72, 0.86, 0.98, 0.95, 0.93, 0.98, 1, 0.9};
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGGradientRef gradient = CGGradientCreateWithColorComponents(space, parts, (CGFloat[]){0, 0.16, 0.5, 1}, 4);
        CGContextSaveGState(context);
        CGContextAddPath(context, ice);
        CGContextClip(context);
        CGContextDrawLinearGradient(context, gradient, CGPointMake(0, top * unit), CGPointMake(0, (top + length + 1.2f) * unit), 0);
        CGContextRestoreGState(context);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);
        CGPathRelease(ice);
        BurrowDot(context, (x - wide * 0.2f) * unit, (top + length * 0.42f) * unit, 0.2 * unit, length * 0.24f * unit, (BurrowColor){1, 1, 1}, 0.95);
    }
    if (details && level > BurrowHome) [self drawSnowman:context seed:seed unit:unit];
    for (int i = 0; i < 46; i++) {
        uint32_t state = seed + i * 4099 + 5;
        float birth = BurrowRandom(&state);
        CGPoint spot = BurrowSpot(&state, size, radius, 0.2);
        float big = BurrowRandom(&state), turn = BurrowBetween(&state, 0, M_PI);
        if (birth > level) continue;
        if (i % 9) {
            float r = (0.25f + 0.65f * big * big) * unit;
            CGContextSetRGBFillColor(context, 0.12, 0.2, 0.36, 0.22);
            CGContextFillEllipseInRect(context, CGRectMake(spot.x - r + 0.1, spot.y - r + 0.4, r * 2, r * 2));
            CGContextSetRGBFillColor(context, 1, 1, 1, 0.92);
            CGContextFillEllipseInRect(context, CGRectMake(spot.x - r, spot.y - r, r * 2, r * 2));
            continue;
        }
        if (!details) continue;
        CGMutablePathRef star = CGPathCreateMutable();
        float r = (1.8f + 1.3f * big) * unit;
        for (int arm = 0; arm < 6; arm++) {
            float angle = turn + arm * M_PI / 3;
            CGPathMoveToPoint(star, NULL, spot.x, spot.y);
            CGPathAddLineToPoint(star, NULL, spot.x + cosf(angle) * r, spot.y + sinf(angle) * r);
            for (int side = -1; side <= 1; side += 2) {
                CGPathMoveToPoint(star, NULL, spot.x + cosf(angle) * r * 0.55f, spot.y + sinf(angle) * r * 0.55f);
                CGPathAddLineToPoint(star, NULL, spot.x + cosf(angle) * r * 0.55f + cosf(angle + side * 0.9f) * r * 0.36f, spot.y + sinf(angle) * r * 0.55f + sinf(angle + side * 0.9f) * r * 0.36f);
            }
        }
        BurrowStroke(context, star, (BurrowColor){0.2, 0.32, 0.5}, 0.35, 0.75 * unit);
        BurrowStroke(context, star, (BurrowColor){1, 1, 1}, 0.95, 0.42 * unit);
        CGPathRelease(star);
    }
}

- (void)drawSnowman:(CGContextRef)context seed:(uint32_t)seed unit:(float)unit {
    float x = BurrowHash(seed + 19) % 2 ? 17 : 43, y = 60 - BurrowSnowPile(x, seed, 1) - 2.6f;
    BurrowColor light = {1, 1, 1}, dark = {0.74, 0.81, 0.91}, coal = {0.13, 0.13, 0.16}, pink = {0.98, 0.50, 0.55};
    BurrowDot(context, x * unit, (y + 3.6f) * unit, 5 * unit, 1.2 * unit, (BurrowColor){0.3, 0.4, 0.58}, 0.3);
    BurrowBall(context, x * unit, y * unit, 4.4 * unit, light, dark);
    BurrowBall(context, x * unit, (y - 6.1f) * unit, 3.1 * unit, light, dark);
    BurrowDot(context, x * unit, (y - 3.6f) * unit, 2.7 * unit, 0.75 * unit, pink, 1); // scarf
    BurrowDot(context, (x + 1.9f) * unit, (y - 2.2f) * unit, 0.65 * unit, 1.5 * unit, pink, 1);
    for (int eye = -1; eye <= 1; eye += 2) BurrowDot(context, (x + eye * 1.1f) * unit, (y - 6.8f) * unit, 0.4 * unit, 0.46 * unit, coal, 1);
    BurrowDot(context, x * unit, (y - 0.8f) * unit, 0.36 * unit, 0.36 * unit, coal, 1);
    BurrowDot(context, x * unit, (y + 1.1f) * unit, 0.36 * unit, 0.36 * unit, coal, 1);
    BurrowDot(context, (x + 0.6f) * unit, (y - 5.8f) * unit, 1 * unit, 0.4 * unit, (BurrowColor){0.98, 0.55, 0.2}, 1);
}

#pragma mark - Spring

static float BurrowGrass(float x, uint32_t seed, float level) { return level * (13 + 17 * BurrowClouds(x / 15, 0.5f, seed, 2)); }

static void BurrowPetal(CGContextRef context, float x, float y, float r, float angle, BurrowColor color) {
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, x, y);
    CGContextRotateCTM(context, angle);
    CGMutablePathRef petal = CGPathCreateMutable();
    CGPathMoveToPoint(petal, NULL, 0, r);
    CGPathAddCurveToPoint(petal, NULL, -r * 1.15f, r * 0.2f, -r * 0.8f, -r, -r * 0.18f, -r * 0.95f);
    CGPathAddLineToPoint(petal, NULL, 0, -r * 0.68f); // the little notch of a cherry blossom
    CGPathAddLineToPoint(petal, NULL, r * 0.18f, -r * 0.95f);
    CGPathAddCurveToPoint(petal, NULL, r * 0.8f, -r, r * 1.15f, r * 0.2f, 0, r);
    CGContextSetRGBFillColor(context, color.red, color.green, color.blue, 1);
    CGContextAddPath(context, petal);
    CGContextFillPath(context);
    CGPathRelease(petal);
    BurrowDot(context, 0, r * 0.5f, r * 0.22f, r * 0.42f, (BurrowColor){0.93, 0.45, 0.60}, 0.55);
    CGContextRestoreGState(context);
}

static const BurrowColor BurrowPetalColors[] = {{1, 0.80, 0.87}, {1, 0.88, 0.92}, {0.98, 0.69, 0.79}};

static void BurrowDrawFlower(CGContextRef context, uint32_t *state, CGPoint tip, float unit, int kind) {
    if (kind == 0) { // daisy
        for (int petal = 0; petal < 9; petal++) {
            CGContextSaveGState(context);
            CGContextTranslateCTM(context, tip.x, tip.y);
            CGContextRotateCTM(context, petal * 2 * M_PI / 9);
            BurrowDot(context, 0, -2.05 * unit, 0.86 * unit, 1.5 * unit, (BurrowColor){0.72, 0.76, 0.86}, 1);
            BurrowDot(context, 0, -2 * unit, 0.7 * unit, 1.36 * unit, (BurrowColor){1, 1, 1}, 1);
            CGContextRestoreGState(context);
        }
        BurrowBall(context, tip.x, tip.y, 1.35 * unit, (BurrowColor){1, 0.88, 0.36}, (BurrowColor){0.95, 0.64, 0.14});
        return;
    }
    static const BurrowColor colors[][2] = {{{0.99, 0.56, 0.66}, {0.90, 0.30, 0.46}}, {{1, 0.82, 0.36}, {0.96, 0.60, 0.16}}, {{0.80, 0.66, 0.98}, {0.58, 0.40, 0.86}}};
    const BurrowColor *color = colors[(int)(BurrowRandom(state) * 2.99f)];
    for (int side = -1; side <= 1; side += 2) { // tulip
        CGContextSaveGState(context);
        CGContextTranslateCTM(context, tip.x + side * 1.05 * unit, tip.y);
        CGContextRotateCTM(context, side * 0.26);
        BurrowDot(context, 0, 0, 1.5 * unit, 2.8 * unit, color[1], 1);
        CGContextRestoreGState(context);
    }
    BurrowDot(context, tip.x, tip.y + 0.25 * unit, 1.5 * unit, 2.7 * unit, color[0], 1);
    BurrowDot(context, tip.x - 0.5 * unit, tip.y - 0.4 * unit, 0.35 * unit, 1.2 * unit, (BurrowColor){1, 1, 1}, 0.35);
}

static void BurrowDrawRabbit(CGContextRef context, float x, float y, float unit) {
    BurrowColor light = {1, 0.99, 0.98}, dark = {0.84, 0.80, 0.81}, pink = {0.99, 0.66, 0.68}, eyes = {0.20, 0.14, 0.15};
    for (int ear = -1; ear <= 1; ear += 2) {
        CGContextSaveGState(context);
        CGContextTranslateCTM(context, x + ear * 2.7 * unit, y - 8.2 * unit);
        CGContextRotateCTM(context, ear * 0.2);
        BurrowDot(context, 0, 0, 2.15 * unit, 5.7 * unit, (BurrowColor){0.78, 0.73, 0.75}, 1);
        BurrowDot(context, 0, 0, 1.9 * unit, 5.45 * unit, light, 1);
        BurrowDot(context, 0, 0.5 * unit, 0.95 * unit, 4 * unit, pink, 1);
        CGContextRestoreGState(context);
    }
    BurrowDot(context, x, y + 0.2 * unit, 6.5 * unit, 6 * unit, (BurrowColor){0.78, 0.73, 0.75}, 1);
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, x, y);
    CGContextScaleCTM(context, 1.06, 0.97);
    BurrowBall(context, 0, 0, 5.9 * unit, light, dark);
    CGContextRestoreGState(context);
    for (int side = -1; side <= 1; side += 2) {
        BurrowDot(context, x + side * 2.5 * unit, y - 0.7 * unit, 0.8 * unit, 1 * unit, eyes, 1);
        BurrowDot(context, x + (side * 2.5 + 0.25) * unit, y - 1.1 * unit, 0.28 * unit, 0.3 * unit, light, 1);
        BurrowDot(context, x + side * 3.9 * unit, y + 1.2 * unit, 1.05 * unit, 0.7 * unit, pink, 0.6);
    }
    BurrowDot(context, x, y + 0.7 * unit, 0.72 * unit, 0.52 * unit, (BurrowColor){0.95, 0.50, 0.55}, 1);
}

- (void)drawSpring:(CGContextRef)context seed:(uint32_t)seed level:(float)level size:(float)size radius:(float)radius details:(BOOL)details {
    float unit = size / 60;
    for (int i = 0; i < 26; i++) { // blossoms come down first
        uint32_t state = seed + i * 4099 + 5;
        float birth = BurrowRandom(&state) * 0.95f;
        CGPoint spot = BurrowSpot(&state, size, radius, 0.35);
        float r = BurrowBetween(&state, 1.5, 2.5) * unit, angle = BurrowBetween(&state, 0, 2 * M_PI);
        BurrowColor color = BurrowPetalColors[(int)(BurrowRandom(&state) * 2.99f)];
        if (birth > level) continue;
        CGContextSaveGState(context);
        CGContextTranslateCTM(context, 0.2 * unit, 0.6 * unit);
        BurrowDot(context, spot.x, spot.y, r * 0.9f, r * 0.9f, (BurrowColor){0.25, 0.08, 0.14}, 0.28);
        CGContextRestoreGState(context);
        BurrowPetal(context, spot.x, spot.y, r, angle, color);
    }
    float home = BurrowHash(seed + 23) % 2 ? 17 : 43;
    for (int row = 0; row < 4; row++) { // from the back to the front
        if (row == 2 && details && level > BurrowHome) BurrowDrawRabbit(context, home * unit, (60 - BurrowGrass(home, seed, 1) * 0.64f) * unit, unit);
        for (int i = 0; i < 38; i++) {
            uint32_t state = seed + row * 9001 + i * 613 + 17;
            float x = (i + BurrowBetween(&state, 0, 1)) * 62 / 38 - 1, share = 1 - row * 0.2f;
            float tall = BurrowGrass(x, seed, level) * share * BurrowBetween(&state, 0.72, 1.18), wide = BurrowBetween(&state, 0.75, 1.25), lean = BurrowBetween(&state, -0.24, 0.24) * tall;
            if (tall < 0.8f) continue;
            CGMutablePathRef blade = CGPathCreateMutable();
            CGPathMoveToPoint(blade, NULL, (x - wide) * unit, 61 * unit);
            CGPathAddQuadCurveToPoint(blade, NULL, (x - wide * 0.7f) * unit, (60 - tall * 0.6f) * unit, (x + lean) * unit, (60 - tall) * unit);
            CGPathAddQuadCurveToPoint(blade, NULL, (x + wide * 0.9f) * unit, (60 - tall * 0.5f) * unit, (x + wide) * unit, 61 * unit);
            float light = 0.62f + row * 0.11f + BurrowBetween(&state, -0.07, 0.07), warm = BurrowBetween(&state, 0, 0.12);
            CGContextSetRGBFillColor(context, (0.44f + warm) * light, 0.80f * light, 0.30f * light, 1);
            CGContextAddPath(context, blade);
            CGContextFillPath(context);
            CGPathRelease(blade);
            if (i % 3 == 0) {
                CGMutablePathRef shine = CGPathCreateMutable();
                CGPathMoveToPoint(shine, NULL, x * unit, 60 * unit);
                CGPathAddQuadCurveToPoint(shine, NULL, x * unit, (60 - tall * 0.55f) * unit, (x + lean * 0.8f) * unit, (60 - tall * 0.85f) * unit);
                BurrowStroke(context, shine, (BurrowColor){0.80, 0.95, 0.52}, 0.5, 0.28 * unit);
                CGPathRelease(shine);
            }
        }
        for (int i = row; details && i < 8; i += 4) {
            uint32_t state = seed + i * 5003 + 13;
            float birth = 0.22f + i * 0.085f, x = 5 + (i * 3 % 8 + BurrowBetween(&state, 0.15, 0.85)) * 50 / 8;
            float grown = BurrowSmooth(birth, birth + 0.22f, level), tall = BurrowGrass(x, seed, level) * (1.12f - row * 0.2f) * grown, lean = BurrowBetween(&state, -2, 2);
            if (grown < 0.3f || (level > BurrowHome && fabsf(x - home) < 7.5f)) continue;
            CGPoint tip = CGPointMake((x + lean) * unit, (59 - tall) * unit);
            CGMutablePathRef stalk = CGPathCreateMutable();
            CGPathMoveToPoint(stalk, NULL, x * unit, 60 * unit);
            CGPathAddQuadCurveToPoint(stalk, NULL, x * unit, (60 - tall * 0.6f) * unit, tip.x, tip.y);
            BurrowStroke(context, stalk, (BurrowColor){0.33, 0.60, 0.22}, 1, 0.8 * unit);
            CGPathRelease(stalk);
            BurrowDrawFlower(context, &state, tip, unit * (0.7f + 0.45f * grown), i % 2);
        }
    }
}

#pragma mark - Summer

static float BurrowDune(float x, uint32_t seed, float level) { return level * (12 + 32 * BurrowClouds(x / 21, 3.5f, seed + 5, 2)); }

- (void)drawSand:(uint8_t *)bytes seed:(uint32_t)seed level:(float)level size:(float)size scale:(float)scale details:(BOOL)details {
    int count = (int)_pixels;
    float unit = 60 / size;
    for (int x = 0; x < count; x++) {
        float px = (x + 0.5f) / scale * unit, dune = BurrowDune(px, seed, level), slope = BurrowDune(px + 1, seed, level) - BurrowDune(px - 1, seed, level);
        for (int y = 0; y < count; y++) {
            float py = (y + 0.5f) / scale * unit, below = py - (60 - dune);
            float grain = BurrowLattice(x, y, seed + 77) * 0.55f + BurrowNoise(x * 0.6f, y * 0.6f, seed + 78) * 0.45f - 0.5f;
            float thin = BurrowSmooth(0.35f, 0.85f, BurrowClouds(px / 13, py / 13, seed + 9, 3)) * (0.7f + grain * 1.5f) * level * 0.8f;
            float sand = BurrowSmooth(-0.6f, 0.5f, below + grain * 1.4f), alpha = fminf(MAX(sand, thin), 1);
            float ripple = sinf((below + 5 * BurrowClouds(px / 11, py / 20, seed + 40, 2) + px * 0.10f) * 1.25f) * BurrowSmooth(1.5f, 6, below);
            float light = 0.93f + grain * 0.20f + sand * (0.10f * BurrowSmooth(4, 0, below) + 0.055f * ripple + 0.05f * slope) - 0.07f * BurrowSmooth(6, 40, below);
            if (details && BurrowLattice(x, y, seed + 61) > 0.994f) light += 0.22f; // it glitters
            float shadow = BurrowSmooth(-3, 0, below) * 0.2f * (1 - alpha);
            uint8_t *pixel = bytes + (y * count + x) * 4;
            pixel[0] = BurrowByte(MIN(0.98f * light, 1) * alpha + 0.24f * shadow);
            pixel[1] = BurrowByte(MIN(0.85f * light, 1) * alpha + 0.14f * shadow);
            pixel[2] = BurrowByte(MIN(0.61f * light, 1) * alpha + 0.06f * shadow);
            pixel[3] = BurrowByte(alpha + shadow);
        }
    }
}

static void BurrowDrawShell(CGContextRef context, float x, float y, float r, float angle, BurrowColor light, BurrowColor dark) {
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, x, y);
    BurrowDot(context, 0.1f * r, r * 0.75f, r, r * 0.3f, (BurrowColor){0.45, 0.30, 0.14}, 0.35);
    CGContextRotateCTM(context, angle);
    CGMutablePathRef fan = CGPathCreateMutable();
    CGPathMoveToPoint(fan, NULL, 0, r * 0.8f);
    for (int i = 0; i <= 6; i++) { // scalloped along the top
        float a = -M_PI + 0.12f + i * (M_PI - 0.24f) / 6, before = a - (M_PI - 0.24f) / 12;
        CGPoint at = CGPointMake(cosf(a) * r, sinf(a) * r * 0.9f);
        if (i == 0) CGPathAddLineToPoint(fan, NULL, at.x, at.y);
        else CGPathAddQuadCurveToPoint(fan, NULL, cosf(before) * r * 1.18f, sinf(before) * r * 1.06f, at.x, at.y);
    }
    CGPathCloseSubpath(fan);
    CGContextSaveGState(context);
    CGContextAddPath(context, fan);
    CGContextClip(context);
    BurrowBall(context, 0, r * 0.1f, r * 1.4f, light, dark);
    CGContextRestoreGState(context);
    CGMutablePathRef ribs = CGPathCreateMutable();
    for (int i = 1; i < 6; i++) {
        float a = -M_PI + 0.12f + i * (M_PI - 0.24f) / 6;
        CGPathMoveToPoint(ribs, NULL, 0, r * 0.7f);
        CGPathAddLineToPoint(ribs, NULL, cosf(a) * r * 0.92f, sinf(a) * r * 0.82f);
    }
    BurrowStroke(context, ribs, dark, 0.9, r * 0.09f);
    BurrowStroke(context, fan, (BurrowColor){dark.red * 0.8f, dark.green * 0.75f, dark.blue * 0.75f}, 0.8, r * 0.08f);
    CGPathRelease(ribs);
    CGPathRelease(fan);
    CGContextRestoreGState(context);
}

static void BurrowDrawStarfish(CGContextRef context, float x, float y, float r, float angle) {
    CGMutablePathRef star = CGPathCreateMutable();
    for (int i = 0; i <= 5; i++) {
        float a = angle + i * 2 * M_PI / 5, before = a - M_PI / 5;
        if (i == 0) CGPathMoveToPoint(star, NULL, x + cosf(a) * r, y + sinf(a) * r);
        else CGPathAddQuadCurveToPoint(star, NULL, x + cosf(before) * r * 0.12f, y + sinf(before) * r * 0.12f, x + cosf(a) * r, y + sinf(a) * r);
    }
    BurrowDot(context, x, y + r * 0.35f, r * 0.85f, r * 0.6f, (BurrowColor){0.45, 0.30, 0.14}, 0.25);
    BurrowStroke(context, star, (BurrowColor){0.86, 0.38, 0.24}, 1, r * 0.42f);
    CGContextSetRGBFillColor(context, 0.99, 0.56, 0.38, 1);
    CGContextAddPath(context, star);
    CGContextFillPath(context);
    BurrowStroke(context, star, (BurrowColor){0.99, 0.56, 0.38}, 1, r * 0.26f);
    CGPathRelease(star);
    for (int i = 0; i < 5; i++) for (int dot = 1; dot < 4; dot++) {
        float a = angle + i * 2 * M_PI / 5;
        BurrowDot(context, x + cosf(a) * r * 0.25f * dot, y + sinf(a) * r * 0.25f * dot, r * 0.06f, r * 0.06f, (BurrowColor){1, 0.85, 0.72}, 1);
    }
}

static void BurrowDrawCrab(CGContextRef context, float x, float y, float unit) {
    BurrowColor light = {1, 0.58, 0.50}, dark = {0.88, 0.27, 0.25}, line = {0.74, 0.20, 0.20};
    BurrowDot(context, x, y + 3.9 * unit, 7 * unit, 1.2 * unit, (BurrowColor){0.45, 0.30, 0.14}, 0.4);
    CGMutablePathRef legs = CGPathCreateMutable();
    for (int side = -1; side <= 1; side += 2) {
        for (int leg = 0; leg < 3; leg++) {
            CGPathMoveToPoint(legs, NULL, x + side * 3.6 * unit, y + (leg * 0.9 + 0.2) * unit);
            CGPathAddQuadCurveToPoint(legs, NULL, x + side * (6.8 - leg * 0.5) * unit, y + (leg * 0.8 - 0.7) * unit, x + side * (7.5 - leg * 0.9) * unit, y + (2.5 + leg * 0.7) * unit);
        }
        CGPathMoveToPoint(legs, NULL, x + side * 4 * unit, y - 1 * unit);
        CGPathAddQuadCurveToPoint(legs, NULL, x + side * 7 * unit, y - 1.6 * unit, x + side * 7 * unit, y - 4.4 * unit);
        CGPathMoveToPoint(legs, NULL, x + side * 1.5 * unit, y - 2.6 * unit);
        CGPathAddLineToPoint(legs, NULL, x + side * 1.8 * unit, y - 5 * unit);
    }
    BurrowStroke(context, legs, line, 1, 0.95 * unit);
    CGPathRelease(legs);
    for (int side = -1; side <= 1; side += 2) { // claws
        CGMutablePathRef claw = CGPathCreateMutable();
        float cx = x + side * 7 * unit, cy = y - 5.6 * unit, open = -M_PI_2 - side * 0.25f;
        CGPathMoveToPoint(claw, NULL, cx, cy);
        CGPathAddArc(claw, NULL, cx, cy, 2.3 * unit, open + 0.45, open - 0.45 + 2 * M_PI, NO);
        CGPathCloseSubpath(claw);
        CGContextSetRGBFillColor(context, 0.95, 0.38, 0.34, 1);
        CGContextAddPath(context, claw);
        CGContextFillPath(context);
        CGPathRelease(claw);
    }
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, x, y);
    CGContextScaleCTM(context, 1.3, 0.92);
    BurrowBall(context, 0, 0, 4 * unit, light, dark);
    CGContextRestoreGState(context);
    for (int side = -1; side <= 1; side += 2) {
        BurrowDot(context, x + side * 1.85 * unit, y - 5.3 * unit, 1.35 * unit, 1.45 * unit, (BurrowColor){1, 1, 1}, 1);
        BurrowDot(context, x + side * 1.65 * unit, y - 5.1 * unit, 0.72 * unit, 0.85 * unit, (BurrowColor){0.16, 0.10, 0.12}, 1);
        BurrowDot(context, x + (side * 1.65 + 0.2) * unit, y - 5.4 * unit, 0.25 * unit, 0.25 * unit, (BurrowColor){1, 1, 1}, 1);
        BurrowDot(context, x + side * 3 * unit, y + 0.3 * unit, 0.85 * unit, 0.55 * unit, (BurrowColor){1, 0.78, 0.74}, 0.8);
    }
    CGMutablePathRef smile = CGPathCreateMutable();
    CGPathMoveToPoint(smile, NULL, x - 1.2 * unit, y - 0.1 * unit);
    CGPathAddQuadCurveToPoint(smile, NULL, x, y + 1.3 * unit, x + 1.2 * unit, y - 0.1 * unit);
    BurrowStroke(context, smile, (BurrowColor){0.50, 0.10, 0.12}, 1, 0.42 * unit);
    CGPathRelease(smile);
}

- (void)drawBeach:(CGContextRef)context seed:(uint32_t)seed level:(float)level size:(float)size {
    float unit = size / 60, home = BurrowHash(seed + 23) % 2 ? 18 : 42, other = 60 - home;
    static const BurrowColor shells[][2] = {{{1, 0.93, 0.90}, {0.97, 0.66, 0.66}}, {{1, 0.98, 0.93}, {0.90, 0.72, 0.52}}, {{0.96, 0.93, 1}, {0.72, 0.62, 0.88}}};
    for (int i = 0; i < 3; i++) {
        uint32_t state = seed + i * 5003 + 13;
        float birth = 0.35f + i * 0.2f, x = i == 0 ? other + BurrowBetween(&state, -4, 4) : i == 1 ? BurrowBetween(&state, 27, 33) : home + BurrowBetween(&state, -5, 5);
        float dune = BurrowDune(x, seed, level), deep = i == 1 ? 0.24f : BurrowBetween(&state, 0.45, 0.6), r = BurrowBetween(&state, 2.7, 3.5) * BurrowSmooth(birth - 0.2f, birth + 0.15f, level);
        float turn = BurrowBetween(&state, -0.5, 0.5);
        int kind = (int)(BurrowHash(seed + i * 31) % 3);
        if (level < birth || (i == 2 && level > BurrowHome)) continue;
        if (i == 0) BurrowDrawStarfish(context, x * unit, (60 - dune * deep) * unit, r * 1.35f * unit, turn - M_PI_2);
        else BurrowDrawShell(context, x * unit, (60 - dune * deep) * unit, r * unit, turn, shells[kind][0], shells[kind][1]);
    }
    if (level > BurrowHome) BurrowDrawCrab(context, home * unit, (60 - BurrowDune(home, seed, 1) * 0.62f) * unit, unit);
}

#pragma mark - Fall

static const BurrowColor BurrowLeafColors[] = {
    {0.86, 0.27, 0.16}, {0.95, 0.51, 0.14}, {0.98, 0.74, 0.22}, {0.70, 0.17, 0.17}, {0.91, 0.40, 0.13}, {0.68, 0.42, 0.20},
};

static CGPathRef BurrowCreateLeafPath(int kind, float r) {
    CGMutablePathRef leaf = CGPathCreateMutable();
    if (kind == 0) { // maple one half and then the other
        static const float half[][2] = {{0, -1}, {0.17, -0.62}, {0.36, -0.72}, {0.33, -0.36}, {0.62, -0.52}, {0.70, -0.36}, {0.98, -0.30}, {0.80, -0.06}, {0.88, 0.08}, {0.46, 0.34}, {0.52, 0.52}, {0.08, 0.46}};
        enum { points = sizeof(half) / sizeof(half[0]) };
        for (int i = 0; i < points * 2; i++) {
            const float *at = half[i < points ? i : points * 2 - 1 - i];
            float x = (i < points ? at[0] : -at[0]) * r, y = at[1] * r;
            if (i == 0) CGPathMoveToPoint(leaf, NULL, x, y);
            else CGPathAddLineToPoint(leaf, NULL, x, y);
        }
    } else if (kind == 1) { // beech
        CGPathMoveToPoint(leaf, NULL, 0, -r);
        CGPathAddCurveToPoint(leaf, NULL, r * 0.75f, -r * 0.5f, r * 0.7f, r * 0.4f, 0, r * 0.68f);
        CGPathAddCurveToPoint(leaf, NULL, -r * 0.7f, r * 0.4f, -r * 0.75f, -r * 0.5f, 0, -r);
    } else { // oak
        static const float bumps[][4] = {{0.42, -0.98, 0.30, -0.62}, {0.80, -0.62, 0.36, -0.24}, {0.92, -0.16, 0.34, 0.14}, {0.66, 0.34, 0, 0.66}};
        CGPathMoveToPoint(leaf, NULL, 0, -r);
        for (int i = 0; i < 4; i++) CGPathAddQuadCurveToPoint(leaf, NULL, bumps[i][0] * r, bumps[i][1] * r, bumps[i][2] * r, bumps[i][3] * r);
        for (int i = 3; i >= 0; i--) CGPathAddQuadCurveToPoint(leaf, NULL, -bumps[i][0] * r, bumps[i][1] * r, i ? -bumps[i - 1][2] * r : 0, i ? bumps[i - 1][3] * r : -r);
    }
    CGPathCloseSubpath(leaf);
    return leaf;
}

static void BurrowDrawLeaf(CGContextRef context, CGPoint spot, float r, float angle, int kind, BurrowColor color, BOOL details) {
    CGPathRef leaf = BurrowCreateLeafPath(kind, r);
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, spot.x + r * 0.07f, spot.y + r * 0.17f);
    CGContextRotateCTM(context, angle);
    CGContextSetRGBFillColor(context, 0.16, 0.06, 0.02, 0.34);
    CGContextAddPath(context, leaf);
    CGContextFillPath(context);
    CGContextRestoreGState(context);
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, spot.x, spot.y);
    CGContextRotateCTM(context, angle);
    CGMutablePathRef veins = CGPathCreateMutable();
    CGPathMoveToPoint(veins, NULL, 0, -r * 0.8f);
    CGPathAddLineToPoint(veins, NULL, 0, r * 1.02f);
    BurrowColor deep = {color.red * 0.66f, color.green * 0.55f, color.blue * 0.55f};
    BurrowStroke(context, veins, deep, 1, r * 0.13f); // the stem sticks out
    CGContextSaveGState(context);
    CGContextAddPath(context, leaf);
    CGContextClip(context);
    BurrowColor light = {fminf(color.red * 1.1f + 0.04f, 1), fminf(color.green * 1.16f + 0.05f, 1), color.blue * 1.1f};
    BurrowBall(context, 0, 0, r * 1.25f, light, (BurrowColor){color.red * 0.84f, color.green * 0.76f, color.blue * 0.76f});
    CGContextRestoreGState(context);
    if (details) {
        for (int side = -1; side <= 1; side += 2) for (int i = 0; i < 3; i++) {
            float from = r * (0.34f - i * 0.36f);
            CGPathMoveToPoint(veins, NULL, 0, from);
            CGPathAddLineToPoint(veins, NULL, side * r * (kind == 0 ? 0.6f - i * 0.13f : 0.36f - i * 0.06f), from - r * (kind == 0 ? 0.38f : 0.26f));
        }
        BurrowStroke(context, veins, deep, 0.6, r * 0.055f);
    }
    CGPathRelease(veins);
    CGPathRelease(leaf);
    CGContextRestoreGState(context);
}

static void BurrowDrawHedgehog(CGContextRef context, uint32_t seed, float x, float y, float unit, float side) {
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, x, y);
    CGContextScaleCTM(context, side, 1);
    BurrowDot(context, 0.5 * unit, 4.6 * unit, 8 * unit, 1.3 * unit, (BurrowColor){0.16, 0.06, 0.02}, 0.4);
    uint32_t state = seed + 501;
    for (int ring = 0; ring < 5; ring++) { // spikes from the outside in
        CGMutablePathRef spikes = CGPathCreateMutable();
        float away = 1 - ring * 0.19f;
        for (int i = 0; i < 17; i++) {
            float a = 2.75f + i * 3.7f / 16 + BurrowBetween(&state, -0.08, 0.08), far = away * BurrowBetween(&state, 0.98, 1.14);
            CGPathMoveToPoint(spikes, NULL, (cosf(a) * 7.2f * away * 0.6f - 0.8f) * unit, (sinf(a) * 6.8f * away * 0.6f + 1) * unit);
            CGPathAddLineToPoint(spikes, NULL, (cosf(a) * 7.8f * far - 0.8f) * unit, (sinf(a) * 7.4f * far + 1) * unit);
        }
        if (ring == 0) BurrowDot(context, -0.8 * unit, 0.8 * unit, 6.7 * unit, 5.2 * unit, (BurrowColor){0.33, 0.21, 0.14}, 1);
        BurrowStroke(context, spikes, (BurrowColor){0.30, 0.19, 0.13}, 1, 1.05 * unit);
        BurrowStroke(context, spikes, ring % 2 ? (BurrowColor){0.62, 0.45, 0.30} : (BurrowColor){0.47, 0.32, 0.21}, 1, 0.5 * unit);
        CGPathRelease(spikes);
    }
    BurrowColor face = {0.98, 0.86, 0.70}, shade = {0.88, 0.70, 0.51}, eyes = {0.16, 0.10, 0.09};
    BurrowDot(context, 1.6 * unit, 4.4 * unit, 1.3 * unit, 0.8 * unit, shade, 1); // feet
    BurrowDot(context, -3.2 * unit, 4.4 * unit, 1.3 * unit, 0.8 * unit, shade, 1);
    BurrowDot(context, 3 * unit, -1.5 * unit, 1.3 * unit, 1.3 * unit, shade, 1); // ear
    BurrowBall(context, 4.1 * unit, 1.6 * unit, 3.5 * unit, face, shade);
    BurrowDot(context, 7 * unit, 2.3 * unit, 1.9 * unit, 1.3 * unit, face, 1);
    BurrowDot(context, 8.7 * unit, 1.8 * unit, 0.85 * unit, 0.75 * unit, eyes, 1);
    BurrowDot(context, 5.1 * unit, 0.9 * unit, 0.75 * unit, 0.92 * unit, eyes, 1);
    BurrowDot(context, 5.35 * unit, 0.55 * unit, 0.27 * unit, 0.28 * unit, (BurrowColor){1, 1, 1}, 1);
    BurrowDot(context, 4 * unit, 2.7 * unit, 0.95 * unit, 0.6 * unit, (BurrowColor){0.99, 0.60, 0.56}, 0.7);
    CGContextRestoreGState(context);
}

static float BurrowLeaves(float x, uint32_t seed, float level) { return level * (17 + 26 * BurrowClouds(x / 19, 5.5f, seed + 5, 2)); }

- (void)drawFall:(CGContextRef)context seed:(uint32_t)seed level:(float)level size:(float)size radius:(float)radius details:(BOOL)details {
    float unit = size / 60, home = BurrowHash(seed + 23) % 2 ? 18 : 42;
    for (int i = 0; i < 15; i++) { // some only just landed
        uint32_t state = seed + i * 4099 + 5;
        float birth = 0.04f + i * 0.062f;
        CGPoint spot = BurrowSpot(&state, size, radius, 0.6);
        float r = BurrowBetween(&state, 3.8, 5.6) * unit, angle = BurrowBetween(&state, 0, 2 * M_PI);
        int kind = (int)(BurrowRandom(&state) * 2.99f), color = (int)(BurrowRandom(&state) * 5.99f);
        if (birth > level) continue;
        BurrowDrawLeaf(context, spot, r, angle, kind, BurrowLeafColors[color], details);
    }
    for (int row = 0; row < 6; row++) { // the pile from the back to the front
        if (row == 3 && details && level > BurrowHome) BurrowDrawHedgehog(context, seed, home * unit, (60 - BurrowLeaves(home, seed, 1) * 0.64f) * unit, unit, home > 30 ? -1 : 1);
        for (int i = 0; i < 9; i++) {
            uint32_t state = seed + row * 9001 + (i * 5 % 9) * 613 + 17;
            float x = ((i * 5 % 9) + BurrowBetween(&state, 0, 1)) * 64 / 9 - 2, up = BurrowLeaves(x, seed, level) * (1 - row / 5.6f) - 3 + BurrowBetween(&state, -1.5, 1.5);
            float r = BurrowBetween(&state, 4.6, 6.6) * unit, angle = BurrowBetween(&state, 0, 2 * M_PI);
            int kind = (int)(BurrowRandom(&state) * 2.99f), color = (int)(BurrowRandom(&state) * 5.99f);
            if (BurrowBetween(&state, 0, 0.3) > level) continue;
            BurrowDrawLeaf(context, CGPointMake(x * unit, (60 - up) * unit), r, angle, kind, BurrowLeafColors[color], details);
        }
    }
}

@end

#pragma mark - What flies off

uint32_t BurrowSeed(NSString *identifier) {
    uint32_t seed = 2166136261u;
    for (NSUInteger i = 0; i < identifier.length; i++) seed = (seed ^ [identifier characterAtIndex:i]) * 16777619u;
    return BurrowHash(seed);
}

CGImageRef BurrowCreatePiece(BurrowPiece piece, uint32_t kind, CGFloat scale) {
    size_t pixels = (size_t)ceil(BurrowPieceSize * scale);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, pixels, pixels, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextTranslateCTM(context, 0, pixels);
    CGContextScaleCTM(context, scale, -scale);
    CGContextSetLineCap(context, kCGLineCapRound);
    CGContextSetLineJoin(context, kCGLineJoinRound);
    CGFloat middle = BurrowPieceSize / 2;
    if (piece == BurrowPieceLeaf) BurrowDrawLeaf(context, CGPointMake(middle, middle), 5.8, 0, kind % 3, BurrowLeafColors[kind % 6], YES);
    else BurrowPetal(context, middle, middle, 5, 0, BurrowPetalColors[kind % 3]);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}
