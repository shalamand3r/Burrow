#import "LintDust.h"
#import <UIKit/UIKit.h>

static const int LintVariants = 10; // different pictures to go around

#pragma mark - Random

static uint32_t LintHash(uint32_t x) {
    x ^= x >> 16; x *= 0x7feb352d; x ^= x >> 15; x *= 0x846ca68b; x ^= x >> 16;
    return x;
}

static float LintRandom(uint32_t *state) {
    *state = LintHash(*state + 0x9e3779b9);
    return (*state >> 8) / 16777216.0f;
}

static float LintBetween(uint32_t *state, float low, float high) { return low + (high - low) * LintRandom(state); }

static float LintSmooth(float low, float high, float x) {
    float t = fminf(fmaxf((x - low) / (high - low), 0), 1);
    return t * t * (3 - 2 * t);
}

static float LintLattice(int x, int y, uint32_t seed) {
    return (LintHash((uint32_t)x * 374761393u + (uint32_t)y * 668265263u + seed * 2246822519u) >> 8) / 16777216.0f;
}

static float LintNoise(float x, float y, uint32_t seed) {
    int left = (int)floorf(x), top = (int)floorf(y);
    float u = LintSmooth(0, 1, x - left), v = LintSmooth(0, 1, y - top);
    float a = LintLattice(left, top, seed), b = LintLattice(left + 1, top, seed);
    float c = LintLattice(left, top + 1, seed), d = LintLattice(left + 1, top + 1, seed);
    return (a + (b - a) * u) * (1 - v) + (c + (d - c) * u) * v;
}

static float LintClouds(float x, float y, uint32_t seed, int octaves) {
    float sum = 0, weight = 0.5f, total = 0;
    for (int i = 0; i < octaves; i++) {
        sum += LintNoise(x, y, seed + i * 101) * weight;
        total += weight;
        weight *= 0.5f;
        x = x * 2.03f + 17.1f;
        y = y * 2.03f + 9.7f;
    }
    return sum / total;
}

#pragma mark - Fibers

typedef struct { float red, green, blue; } LintColor;

static const LintColor LintFiberColors[] = {
    {0.93, 0.91, 0.88}, {0.86, 0.84, 0.81}, {0.96, 0.95, 0.93}, {0.62, 0.59, 0.56}, {0.36, 0.34, 0.34}, {0.55, 0.62, 0.72},
};

static CGPathRef LintCreateFiber(uint32_t *state, CGPoint start, float length, float curl) {
    CGMutablePathRef path = CGPathCreateMutable();
    int steps = MAX(6, (int)(length / 1.1f));
    float angle = LintBetween(state, 0, 2 * M_PI), turn = LintBetween(state, -curl, curl);
    CGPoint point = start, previous = start;
    CGPathMoveToPoint(path, NULL, start.x, start.y);
    for (int i = 0; i < steps; i++) {
        turn = turn * 0.86f + LintBetween(state, -curl, curl) * 0.36f;
        angle += turn;
        point.x += cosf(angle) * length / steps;
        point.y += sinf(angle) * length / steps;
        CGPathAddQuadCurveToPoint(path, NULL, previous.x, previous.y, (previous.x + point.x) / 2, (previous.y + point.y) / 2);
        previous = point;
    }
    return path;
}

static void LintStroke(CGContextRef context, CGPathRef path, LintColor color, float alpha, float width) {
    CGContextSetRGBStrokeColor(context, color.red, color.green, color.blue, alpha);
    CGContextSetLineWidth(context, width);
    CGContextAddPath(context, path);
    CGContextStrokePath(context);
}

static void LintDrawFiber(CGContextRef context, uint32_t *state, CGPoint start, float length, float curl, float alpha, float width, BOOL pink) {
    LintColor color = LintFiberColors[(int)(LintRandom(state) * 5.99f)];
    if (pink) color = (LintColor){0.992, 0.655, 0.675};
    CGPathRef path = LintCreateFiber(state, start, length, curl);
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, 0.15, 0.4);
    LintStroke(context, path, (LintColor){0.1, 0.08, 0.06}, alpha * 0.22f, width * 1.3f);
    CGContextRestoreGState(context);
    LintStroke(context, path, color, alpha, width);
    CGPathRelease(path);
}

static void LintDrawBunny(CGContextRef context, uint32_t *state, CGPoint center, float radius, float amount) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    for (int i = 0; i < 9; i++) {
        float angle = LintBetween(state, 0, 2 * M_PI), away = radius * 0.55f * LintRandom(state), size = radius * LintBetween(state, 0.45, 0.85);
        CGPoint puff = CGPointMake(center.x + cosf(angle) * away * 1.4f, center.y + sinf(angle) * away * 0.8f);
        float shade = LintBetween(state, 0.62, 0.76), alpha = 0.26f * amount;
        CGFloat parts[] = {shade, shade * 0.97, shade * 0.93, alpha, shade, shade * 0.97, shade * 0.93, alpha * 0.5, shade, shade * 0.97, shade * 0.93, 0};
        CGGradientRef gradient = CGGradientCreateWithColorComponents(space, parts, (CGFloat[]){0, 0.5, 1}, 3);
        CGContextDrawRadialGradient(context, gradient, puff, 0, puff, size, 0);
        CGGradientRelease(gradient);
    }
    CGColorSpaceRelease(space);
    int hairs = (int)(70 * amount);
    for (int i = 0; i < hairs; i++) {
        float angle = LintBetween(state, 0, 2 * M_PI), away = radius * 0.85f * sqrtf(LintRandom(state));
        CGPoint start = CGPointMake(center.x + cosf(angle) * away * 1.35f, center.y + sinf(angle) * away * 0.8f);
        float shade = LintRandom(state) < 0.24f ? LintBetween(state, 0.34, 0.50) : LintBetween(state, 0.74, 0.97);
        CGPathRef path = LintCreateFiber(state, start, LintBetween(state, 0.7, 1.9) * radius, 1.15);
        LintStroke(context, path, (LintColor){shade, shade * 0.98f, shade * 0.95f}, LintBetween(state, 0.22, 0.55), LintBetween(state, 0.13, 0.26));
        CGPathRelease(path);
    }
}

static const float LintHome = 0.93f;

static void LintDot(CGContextRef context, float x, float y, float wide, float high, LintColor color, float alpha) {
    CGContextSetRGBFillColor(context, color.red, color.green, color.blue, alpha);
    CGContextFillEllipseInRect(context, CGRectMake(x - wide, y - high, wide * 2, high * 2));
}

static void LintBall(CGContextRef context, float x, float y, float r, LintColor light, LintColor dark) {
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

static uint8_t LintByte(float value) { return (uint8_t)(fminf(fmaxf(value, 0), 1) * 255 + 0.5f); }

static float LintInset(float x, float y, float size, float radius) {
    float half = size / 2, dx = fabsf(x - half) - (half - radius), dy = fabsf(y - half) - (half - radius);
    return radius - hypotf(fmaxf(dx, 0), fmaxf(dy, 0)) - fminf(fmaxf(dx, dy), 0);
}

static CGPoint LintSpot(uint32_t *state, float size, float radius, float edge) {
    CGPoint point = CGPointZero;
    for (int tries = 0; tries < 12; tries++) {
        point = CGPointMake(LintBetween(state, 0, size), LintBetween(state, 0, size));
        float inset = LintInset(point.x, point.y, size, radius);
        if (inset > 1 && LintRandom(state) < 1 - edge * LintSmooth(0, size * 0.42f, inset)) break;
    }
    return point;
}

@implementation LintDust {
    NSMutableData *_data;
}

static NSMutableDictionary<NSString *, LintDust *> *LintPictures; // use these three inside of @synchronized(lintdust.class)
static NSMutableDictionary<NSString *, NSValue *> *LintShapes;
static NSUInteger LintPreparing;

+ (void)initialize {
    if (self != LintDust.class) return;
    LintPictures = [NSMutableDictionary dictionary];
    LintShapes = [NSMutableDictionary dictionary];
}

static int LintStep(CGFloat level) { return (int)lround(MIN(MAX(level, 0), 1) * LintSteps); }

static NSString *LintKey(uint32_t seed, int step, LintShape shape, LintLook look) {
    return [NSString stringWithFormat:@"%u-%d-%.1f-%.0f-%.1f-%ld-%d", seed % LintVariants, step, shape.size, shape.scale, shape.radius, (long)look.style, look.details];
}

+ (instancetype)dustWithSeed:(uint32_t)seed level:(CGFloat)level shape:(LintShape)shape look:(LintLook)look {
    int step = LintStep(level);
    if (step == 0 || shape.size < 8 || shape.scale < 1) return nil;
    NSString *key = LintKey(seed, step, shape, look);
    LintDust *dust;
    @synchronized(LintDust.class) { dust = LintPictures[key]; }
    if (dust) return dust;
    dust = [[self alloc] initWithSeed:LintHash(seed % LintVariants * 7919 + 11) level:step / (float)LintSteps shape:shape look:look];
    @synchronized(LintDust.class) { LintPictures[key] = dust; }
    return dust;
}

+ (instancetype)readyDustWithSeed:(uint32_t)seed level:(CGFloat)level shape:(LintShape)shape look:(LintLook)look exact:(BOOL *)exact {
    int wanted = LintStep(level);
    @synchronized(LintDust.class) {
        for (int step = wanted; step > MAX(wanted - 4, 0); step--) {
            LintDust *dust = LintPictures[LintKey(seed, step, shape, look)];
            if (!dust) continue;
            *exact = step == wanted;
            return dust;
        }
    }
    *exact = NO;
    return nil;
}

+ (BOOL)addShape:(LintShape)shape {
    if (shape.size < 8 || shape.scale < 1) return NO;
    NSString *key = LintKey(0, 0, shape, (LintLook){0});
    @synchronized(LintDust.class) {
        if (LintShapes[key]) return NO;
        LintShapes[key] = [NSValue valueWithBytes:&shape objCType:@encode(LintShape)];
    }
    return YES;
}

+ (void)prepareLevels:(NSDictionary<NSString *, NSNumber *> *)levels look:(LintLook)look {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.shalamand3r.lint.prepare", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0)); });
    NSMutableSet<NSString *> *needed = [NSMutableSet set];
    NSMutableArray<dispatch_block_t> *missing = [NSMutableArray array];
    @synchronized(LintDust.class) {
        NSUInteger turn = ++LintPreparing; // whatever is still left of the last time stops
        for (NSValue *value in LintShapes.allValues) {
            LintShape shape;
            [value getValue:&shape size:sizeof(shape)];
            for (NSString *app in levels) {
                uint32_t seed = LintSeed(app);
                CGFloat level = levels[app].doubleValue;
                NSString *key = LintKey(seed, LintStep(level), shape, look);
                if (LintStep(level) == 0 || [needed containsObject:key]) continue;
                [needed addObject:key];
                if (LintPictures[key]) continue;
                [missing addObject:^{
                    @synchronized(LintDust.class) { if (turn != LintPreparing) return; }
                    @autoreleasepool { [LintDust dustWithSeed:seed level:level shape:shape look:look]; }
                }];
            }
        }
        for (NSString *key in LintPictures.allKeys) if (![needed containsObject:key]) [LintPictures removeObjectForKey:key];
    }
    for (dispatch_block_t draw in missing) dispatch_async(queue, draw);
}

- (instancetype)initWithSeed:(uint32_t)seed level:(float)level shape:(LintShape)shape look:(LintLook)look {
    if (!(self = [super init])) return nil;
    float size = shape.size, scale = shape.scale, radius = shape.radius;
    _pixels = (size_t)lroundf(size * scale);
    _data = [NSMutableData dataWithLength:_pixels * _pixels * 4];
    uint8_t *bytes = _data.mutableBytes;
    _bytes = bytes;

    if (look.style == LintStyleSnow) [self drawSnow:bytes seed:seed level:level size:size scale:scale details:look.details];
    else if (look.style == LintStyleMoss) [self drawMoss:bytes seed:seed level:level size:size scale:scale radius:radius];
    else [self drawFilm:bytes seed:seed level:look.style == LintStyleCobwebs ? level * 0.45f : level size:size scale:scale radius:radius];

    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(bytes, _pixels, _pixels, 8, _pixels * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(context, 0, _pixels);
    CGContextScaleCTM(context, scale, -scale);
    CGContextSetLineCap(context, kCGLineCapRound);
    CGContextSetLineJoin(context, kCGLineJoinRound);
    if (look.style == LintStyleSnow) [self drawFlakes:context seed:seed level:level size:size radius:radius details:look.details];
    else if (look.style == LintStyleCobwebs) [self drawWebs:context seed:seed level:level size:size radius:radius details:look.details];
    else if (look.style == LintStyleDust) [self drawSpecks:context seed:seed level:level size:size radius:radius];
    if (look.style == LintStyleDust && look.details) [self drawFuzz:context seed:seed level:level size:size radius:radius];
    if (look.style == LintStyleMoss && look.details) [self drawPlants:context seed:seed level:level size:size];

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

- (void)drawFilm:(uint8_t *)bytes seed:(uint32_t)seed level:(float)level size:(float)size scale:(float)scale radius:(float)radius {
    int count = (int)_pixels;
    float unit = 60 / size; // so ipad and settings icons get the same pattern
    float *height = malloc(sizeof(float) * count * count);
    for (int y = 0; y < count; y++) for (int x = 0; x < count; x++) {
        float px = (x + 0.5f) / scale, py = (y + 0.5f) / scale;
        float patches = LintClouds(px * unit / 17, py * unit / 17, seed, 4);
        float powder = LintClouds(px * unit / 2.6f, py * unit / 2.6f, seed + 31, 3);
        float edge = expf(-fmaxf(LintInset(px, py, size, radius), 0) * unit / 6.5f);
        float start = LintSmooth(0.75f, 0.25f, patches) * 0.42f - edge * 0.22f;
        float film = LintSmooth(start - 0.05f, start + 1.0f, level);
        height[y * count + x] = film * (0.67f + 0.34f * (patches - 0.5f) + 0.26f * (powder - 0.5f) + 0.17f * edge);
    }
    for (int y = 0; y < count; y++) for (int x = 0; x < count; x++) {
        float here = height[y * count + x];
        float above = height[MAX(y - 1, 0) * count + MAX(x - 1, 0)], below = height[MIN(y + 1, count - 1) * count + MIN(x + 1, count - 1)];
        float grain = LintLattice(x, y, seed + 77) * 0.6f + LintNoise(x * 0.55f, y * 0.55f, seed + 78) * 0.4f - 0.5f;
        float alpha = fminf(fmaxf(here * (1 + grain * 0.34f), 0), 0.86f);
        float light = 1 + (here - above) * 0.7f - (below - here) * 0.7f + grain * 0.13f;
        uint8_t *pixel = bytes + (y * count + x) * 4;
        pixel[0] = LintByte(MIN(0.745f * light, 1) * alpha);
        pixel[1] = LintByte(MIN(0.716f * light, 1) * alpha);
        pixel[2] = LintByte(MIN(0.672f * light, 1) * alpha);
        pixel[3] = LintByte(alpha);
    }
    free(height);
}

- (void)drawSpecks:(CGContextRef)context seed:(uint32_t)seed level:(float)level size:(float)size radius:(float)radius {
    float unit = size / 60;
    for (int i = 0; i < 150; i++) {
        uint32_t state = seed + i * 4099 + 5;
        float birth = LintRandom(&state);
        CGPoint spot = LintSpot(&state, size, radius, 0.55);
        float big = LintRandom(&state), kind = LintRandom(&state), alpha = LintBetween(&state, 0.35, 0.85);
        if (birth > level) continue;
        float r = (0.18f + 0.62f * big * big * big) * unit;
        LintColor color = kind < 0.62f ? (LintColor){0.95, 0.93, 0.90} : kind < 0.84f ? (LintColor){0.60, 0.54, 0.46} : (LintColor){0.27, 0.24, 0.22};
        CGContextSetRGBFillColor(context, 0.1, 0.08, 0.06, alpha * 0.30);
        CGContextFillEllipseInRect(context, CGRectMake(spot.x - r + 0.15, spot.y - r + 0.45, r * 2, r * 2));
        CGContextSetRGBFillColor(context, color.red, color.green, color.blue, alpha);
        CGContextFillEllipseInRect(context, CGRectMake(spot.x - r, spot.y - r, r * 2, r * 2 * LintBetween(&state, 0.75, 1)));
    }
}

- (void)drawFuzz:(CGContextRef)context seed:(uint32_t)seed level:(float)level size:(float)size radius:(float)radius {
    float unit = size / 60;
    for (int i = 0; i < 7; i++) {
        uint32_t state = seed + i * 7001 + 9;
        float birth = 0.24f + 0.11f * i;
        CGPoint spot = LintSpot(&state, size, radius, 0.35);
        float length = LintBetween(&state, 9, 32) * unit, curl = LintBetween(&state, 0.18, 0.62);
        if (birth > level) continue;
        LintDrawFiber(context, &state, spot, length, curl, LintBetween(&state, 0.62, 0.95), LintBetween(&state, 0.17, 0.32) * unit, i == 3);
    }
    uint32_t state = seed + 90001;
    float side = LintRandom(&state) < 0.5f ? 0.24f : 0.76f;
    CGPoint corner = CGPointMake((side + LintBetween(&state, -0.05, 0.05)) * size, LintBetween(&state, 0.80, 0.87) * size);
    float amount = LintSmooth(0.55, 1.0, level);
    if (amount <= 0.05f) return;
    if (level > LintHome) for (int ear = -1; ear <= 1; ear += 2) { // it really is a bunny
        CGContextSaveGState(context);
        CGContextTranslateCTM(context, corner.x + ear * 2.1 * unit, corner.y - 5.6 * unit);
        CGContextRotateCTM(context, ear * 0.24);
        LintDot(context, 0, 0, 1.6 * unit, 4.2 * unit, (LintColor){0.70, 0.68, 0.65}, 0.95);
        LintDot(context, 0, 0.3 * unit, 0.75 * unit, 2.9 * unit, (LintColor){0.96, 0.70, 0.71}, 0.9);
        CGContextRestoreGState(context);
    }
    if (level > LintHome) LintBall(context, corner.x, corner.y, 4.6 * unit, (LintColor){0.86, 0.84, 0.81}, (LintColor){0.58, 0.56, 0.53});
    LintDrawBunny(context, &state, corner, LintBetween(&state, 5.0, 6.8) * unit, amount);
    if (level <= LintHome) return;
    for (int eye = -1; eye <= 1; eye += 2) {
        LintDot(context, corner.x + eye * 2.1 * unit, corner.y - 0.6 * unit, 0.72 * unit, 0.85 * unit, (LintColor){0.13, 0.11, 0.11}, 1);
        LintDot(context, corner.x + (eye * 2.1 + 0.22) * unit, corner.y - 0.9 * unit, 0.24 * unit, 0.24 * unit, (LintColor){1, 1, 1}, 1);
    }
    LintDot(context, corner.x, corner.y + 0.9 * unit, 0.55 * unit, 0.4 * unit, (LintColor){0.95, 0.55, 0.58}, 1);
}

#pragma mark - Snow

static float LintSnowCap(float x, uint32_t seed, float level) { return level * (13 + 26 * LintClouds(x / 13, 0.5f, seed, 2)); }
static float LintSnowPile(float x, uint32_t seed, float level) { return LintSmooth(0.2f, 1, level) * (2 + 13 * LintClouds(x / 16, 7.5f, seed + 5, 2)); }

- (void)drawSnow:(uint8_t *)bytes seed:(uint32_t)seed level:(float)level size:(float)size scale:(float)scale details:(BOOL)details {
    int count = (int)_pixels;
    float unit = 60 / size;
    for (int x = 0; x < count; x++) {
        float px = (x + 0.5f) / scale * unit;
        float cap = LintSnowCap(px, seed, level), pile = LintSnowPile(px, seed, level);
        for (int y = 0; y < count; y++) {
            float py = (y + 0.5f) / scale * unit;
            float above = cap - py, below = py - (60 - pile), inside = MAX(above, below);
            float powder = LintClouds(px / 2.2f, py / 2.2f, seed + 31, 2) - 0.5f;
            float dusting = LintSmooth(0.25f, 1, LintClouds(px / 15, py / 15, seed + 9, 2)) * (0.75f + powder) * level * 0.42f;
            float snow = LintSmooth(-0.5f, 0.7f, inside), alpha = MAX(snow * 0.97f, dusting);
            float round = above > below ? LintSmooth(0, 6, above) : 0.55f + 0.45f * LintSmooth(3, 0, below);
            float light = snow > 0.02f ? 0.80f + 0.20f * round + powder * 0.07f + (details && LintLattice(x, y, seed + 61) > 0.992f ? 0.2f : 0) : 0.98f; // with a glint here and there
            float shadow = snow < 1 && cap > 1 ? LintSmooth(-3.2f, 0, above) * 0.26f * (1 - alpha) : 0; // on the icon below the cap
            uint8_t *pixel = bytes + (y * count + x) * 4;
            pixel[0] = LintByte(MIN(light * 0.965f, 1) * alpha + 0.10f * shadow);
            pixel[1] = LintByte(MIN(light * 0.985f, 1) * alpha + 0.16f * shadow);
            pixel[2] = LintByte(MIN(light * 0.94f + 0.08f, 1) * alpha + 0.30f * shadow);
            pixel[3] = LintByte(alpha + shadow);
        }
    }
}

- (void)drawFlakes:(CGContextRef)context seed:(uint32_t)seed level:(float)level size:(float)size radius:(float)radius details:(BOOL)details {
    float unit = size / 60;
    for (int i = 0; details && i < 5; i++) { // icicles
        uint32_t state = seed + i * 3001 + 71;
        float x = (i + LintBetween(&state, 0.25, 0.75)) * 12, birth = LintBetween(&state, 0.35, 0.8);
        float length = LintBetween(&state, 5, 10.5) * LintSmooth(birth, birth + 0.35f, level), wide = 0.9f + length * 0.07f;
        if (length < 1) continue;
        float top = LintSnowCap(x, seed, level) - 1.2f;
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
        LintDot(context, (x - wide * 0.2f) * unit, (top + length * 0.42f) * unit, 0.2 * unit, length * 0.24f * unit, (LintColor){1, 1, 1}, 0.95);
    }
    if (details && level > LintHome) [self drawSnowman:context seed:seed unit:unit];
    for (int i = 0; i < 46; i++) {
        uint32_t state = seed + i * 4099 + 5;
        float birth = LintRandom(&state);
        CGPoint spot = LintSpot(&state, size, radius, 0.2);
        float big = LintRandom(&state), turn = LintBetween(&state, 0, M_PI);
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
        LintStroke(context, star, (LintColor){0.2, 0.32, 0.5}, 0.35, 0.75 * unit);
        LintStroke(context, star, (LintColor){1, 1, 1}, 0.95, 0.42 * unit);
        CGPathRelease(star);
    }
}

- (void)drawSnowman:(CGContextRef)context seed:(uint32_t)seed unit:(float)unit {
    float x = LintHash(seed + 19) % 2 ? 17 : 43, y = 60 - LintSnowPile(x, seed, 1) - 2.6f;
    LintColor light = {1, 1, 1}, dark = {0.74, 0.81, 0.91}, coal = {0.13, 0.13, 0.16}, pink = {0.98, 0.50, 0.55};
    LintDot(context, x * unit, (y + 3.6f) * unit, 5 * unit, 1.2 * unit, (LintColor){0.3, 0.4, 0.58}, 0.3);
    LintBall(context, x * unit, y * unit, 4.4 * unit, light, dark);
    LintBall(context, x * unit, (y - 6.1f) * unit, 3.1 * unit, light, dark);
    LintDot(context, x * unit, (y - 3.6f) * unit, 2.7 * unit, 0.75 * unit, pink, 1); // scarf
    LintDot(context, (x + 1.9f) * unit, (y - 2.2f) * unit, 0.65 * unit, 1.5 * unit, pink, 1);
    for (int eye = -1; eye <= 1; eye += 2) LintDot(context, (x + eye * 1.1f) * unit, (y - 6.8f) * unit, 0.4 * unit, 0.46 * unit, coal, 1);
    LintDot(context, x * unit, (y - 0.8f) * unit, 0.36 * unit, 0.36 * unit, coal, 1);
    LintDot(context, x * unit, (y + 1.1f) * unit, 0.36 * unit, 0.36 * unit, coal, 1);
    LintDot(context, (x + 0.6f) * unit, (y - 5.8f) * unit, 1 * unit, 0.4 * unit, (LintColor){0.98, 0.55, 0.2}, 1);
}

#pragma mark - Cobwebs

static void LintDrawThread(CGContextRef context, CGPathRef path, float alpha, float width) {
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, 0.2, 0.45);
    LintStroke(context, path, (LintColor){0.08, 0.08, 0.1}, alpha * 0.42f, width * 1.5f);
    CGContextRestoreGState(context);
    LintStroke(context, path, (LintColor){0.96, 0.96, 0.97}, alpha, width);
}

- (void)drawWebs:(CGContextRef)context seed:(uint32_t)seed level:(float)level size:(float)size radius:(float)radius details:(BOOL)details {
    float unit = size / 60, inset = radius * 0.27f;
    int first = (int)(LintHash(seed + 41) % 4);
    static const int order[] = {0, 2, 1, 3};
    for (int i = 0; i < 4; i++) {
        float grown = LintSmooth(i * 0.24f - 0.12f, i * 0.24f + 0.5f, level);
        if (grown < 0.14f) continue; // would only be a blob
        uint32_t state = seed + i * 6007 + 3;
        int corner = (first + order[i]) % 4; // clockwise from the top left
        BOOL right = corner == 1 || corner == 2, bottom = corner >= 2;
        CGPoint hub = CGPointMake(right ? size - inset : inset, bottom ? size - inset : inset);
        float reach = LintBetween(&state, i ? 22 : 34, i ? 32 : 44) * unit * grown;
        enum { spokes = 7 };
        float angles[spokes], lengths[spokes];
        CGMutablePathRef web = CGPathCreateMutable();
        for (int spoke = 0; spoke < spokes; spoke++) {
            angles[spoke] = -0.12f + spoke * (M_PI_2 + 0.24f) / (spokes - 1) + LintBetween(&state, -0.05, 0.05);
            lengths[spoke] = reach * LintBetween(&state, 0.82, 1.12);
            CGPathMoveToPoint(web, NULL, hub.x, hub.y);
            CGPathAddLineToPoint(web, NULL, hub.x + cosf(angles[spoke]) * lengths[spoke] * (right ? -1 : 1), hub.y + sinf(angles[spoke]) * lengths[spoke] * (bottom ? -1 : 1));
        }
        LintDrawThread(context, web, 0.9, 0.36 * unit);
        CGPathRelease(web);
        web = CGPathCreateMutable();
        int rings = 2 + (int)(5 * grown), drops = 0;
        CGPoint dew[12];
        for (int ring = 1; ring <= rings; ring++) for (int spoke = 0; spoke + 1 < spokes; spoke++) {
            float missing = LintRandom(&state), along = (ring - LintBetween(&state, 0, 0.18)) / rings * 0.93f;
            if (missing < 0.07f) continue; // it is an old web
            float a = angles[spoke], b = angles[spoke + 1], middle = (a + b) / 2, sag = along * (lengths[spoke] + lengths[spoke + 1]) / 2 * 0.84f;
            CGPoint (^at)(float, float) = ^(float angle, float away) { return CGPointMake(hub.x + cosf(angle) * away * (right ? -1 : 1), hub.y + sinf(angle) * away * (bottom ? -1 : 1)); };
            CGPoint from = at(a, lengths[spoke] * along), over = at(middle, sag), to = at(b, lengths[spoke + 1] * along);
            CGPathMoveToPoint(web, NULL, from.x, from.y);
            CGPathAddQuadCurveToPoint(web, NULL, over.x, over.y, to.x, to.y);
            if (missing > 0.86f && drops < 12) dew[drops++] = CGPointMake((from.x + 2 * over.x + to.x) / 4, (from.y + 2 * over.y + to.y) / 4);
        }
        LintDrawThread(context, web, 0.78, 0.27 * unit);
        CGPathRelease(web);
        for (int drop = 0; details && drop < drops; drop++) {
            float r = (0.45f + 0.3f * LintLattice(drop, i, seed)) * unit;
            LintDot(context, dew[drop].x + 0.1 * unit, dew[drop].y + 0.3 * unit, r, r, (LintColor){0.08, 0.12, 0.2}, 0.35);
            LintBall(context, dew[drop].x, dew[drop].y, r, (LintColor){1, 1, 1}, (LintColor){0.70, 0.82, 0.93});
        }
    }
    if (details && level > LintHome) [self drawSpider:context seed:seed size:size];
}

- (void)drawSpider:(CGContextRef)context seed:(uint32_t)seed size:(float)size {
    float unit = size / 60;
    uint32_t state = seed + 777;
    CGPoint body = CGPointMake(LintBetween(&state, 0.4, 0.6) * size, LintBetween(&state, 0.42, 0.6) * size);
    CGMutablePathRef thread = CGPathCreateMutable();
    CGPathMoveToPoint(thread, NULL, body.x, 0);
    CGPathAddLineToPoint(thread, NULL, body.x, body.y);
    LintDrawThread(context, thread, 0.85, 0.3 * unit);
    CGPathRelease(thread);
    CGMutablePathRef legs = CGPathCreateMutable();
    for (int side = -1; side <= 1; side += 2) for (int leg = 0; leg < 4; leg++) {
        float up = (leg - 1.5f) * 1.5f * unit;
        CGPathMoveToPoint(legs, NULL, body.x, body.y + up * 0.3f);
        CGPathAddQuadCurveToPoint(legs, NULL, body.x + side * 2.6f * unit, body.y + up * 0.6f - 1.7f * unit, body.x + side * 3.9f * unit, body.y + up * 1.25f + 0.9f * unit);
    }
    LintStroke(context, legs, (LintColor){0.9, 0.9, 0.9}, 0.4, 0.85 * unit); // so it shows on dark icons
    LintStroke(context, legs, (LintColor){0.13, 0.11, 0.13}, 1, 0.42 * unit);
    CGPathRelease(legs);
    CGContextSetRGBFillColor(context, 0.13, 0.11, 0.13, 1);
    CGContextFillEllipseInRect(context, CGRectMake(body.x - 1.7 * unit, body.y - 0.9 * unit, 3.4 * unit, 3.8 * unit));
    CGContextFillEllipseInRect(context, CGRectMake(body.x - 1.1 * unit, body.y - 2.3 * unit, 2.2 * unit, 2 * unit));
    LintDot(context, body.x - 0.5 * unit, body.y + 0.2 * unit, 0.45 * unit, 0.7 * unit, (LintColor){0.5, 0.46, 0.52}, 0.8);
    for (int eye = -1; eye <= 1; eye += 2) LintDot(context, body.x + eye * 0.45 * unit, body.y - 1.5 * unit, 0.27 * unit, 0.3 * unit, (LintColor){1, 1, 1}, 1);
}

#pragma mark - Moss

- (void)drawMoss:(uint8_t *)bytes seed:(uint32_t)seed level:(float)level size:(float)size scale:(float)scale radius:(float)radius {
    int count = (int)_pixels;
    float unit = 60 / size;
    float *height = malloc(sizeof(float) * count * count);
    for (int y = 0; y < count; y++) for (int x = 0; x < count; x++) {
        float px = (x + 0.5f) / scale, py = (y + 0.5f) / scale;
        float inset = fmaxf(LintInset(px, py, size, radius), 0) * unit / 30;
        px *= unit; py *= unit;
        float far = LintClouds(px / 12, py / 12, seed, 3) * 0.95f + inset * 0.85f - py / 60 * 0.32f;
        float grown = (level * 0.70f + 0.02f - far) / 0.2f;
        float cushions = LintClouds(px / 3.4f, py / 3.4f, seed + 31, 2), leaves = LintNoise(px * 1.25f, py * 1.25f, seed + 47);
        height[y * count + x] = grown <= 0 ? 0 : fminf(grown, 1) * (0.55f + 0.75f * cushions) + (leaves - 0.5f) * 0.18f * fminf(grown * 2, 1);
    }
    int step = MAX(1, (int)lroundf(scale * 0.4f)), away = MAX(1, (int)lroundf(scale * 0.8f));
    for (int y = 0; y < count; y++) for (int x = 0; x < count; x++) {
        float here = height[y * count + x];
        float above = height[MAX(y - step, 0) * count + MAX(x - step, 0)], below = height[MIN(y + step, count - 1) * count + MIN(x + step, count - 1)];
        float over = height[MAX(y - away * 2, 0) * count + MAX(x - away, 0)];
        float alpha = LintSmooth(0.03f, 0.2f, here) * 0.98f, shadow = LintSmooth(0.05f, 0.5f, over) * 0.34f * (1 - alpha);
        float light = fminf(fmaxf(0.42f + (here - 0.62f) * 0.55f + (here - above) * 0.6f - (below - here) * 0.6f + (LintLattice(x, y, seed + 77) - 0.5f) * 0.10f, 0), 1);
        float warm = LintNoise(x / scale * unit / 9, y / scale * unit / 9, seed + 90) * 0.10f;
        uint8_t *pixel = bytes + (y * count + x) * 4;
        pixel[0] = LintByte((0.10f + 0.38f * light + warm * 0.8f) * alpha + 0.04f * shadow);
        pixel[1] = LintByte((0.27f + 0.56f * light) * alpha + 0.07f * shadow);
        pixel[2] = LintByte((0.09f + 0.22f * light) * alpha + 0.03f * shadow);
        pixel[3] = LintByte(alpha + shadow);
    }
    free(height);
}

- (void)drawPlants:(CGContextRef)context seed:(uint32_t)seed level:(float)level size:(float)size {
    float unit = size / 60;
    for (int i = 0; i < 11; i++) {
        uint32_t state = seed + i * 5003 + 13;
        float birth = LintBetween(&state, 0.3, 0.9), x = LintBetween(&state, 8, 52), y = LintBetween(&state, 54, 58.5);
        float tall = LintBetween(&state, 4, 8.5) * LintSmooth(birth, birth + 0.3f, level), lean = LintBetween(&state, -2.2, 2.2);
        BOOL flower = i % 3 == 0;
        if (tall < 1.2f) continue;
        CGPoint tip = CGPointMake((x + lean) * unit, (y - tall) * unit);
        CGMutablePathRef stalk = CGPathCreateMutable();
        CGPathMoveToPoint(stalk, NULL, x * unit, y * unit);
        CGPathAddQuadCurveToPoint(stalk, NULL, x * unit, (y - tall * 0.6f) * unit, tip.x, tip.y);
        LintStroke(context, stalk, (LintColor){0.10, 0.18, 0.06}, 0.5, 0.75 * unit);
        LintStroke(context, stalk, (LintColor){0.62, 0.74, 0.30}, 1, 0.42 * unit);
        CGPathRelease(stalk);
        if (!flower) {
            LintDot(context, tip.x, tip.y, 0.5 * unit, 0.8 * unit, (LintColor){0.72, 0.50, 0.24}, 1);
            continue;
        }
        for (int petal = 0; petal < 5; petal++) {
            float angle = petal * 2 * M_PI / 5 + lean;
            LintDot(context, tip.x + cosf(angle) * 0.95f * unit, tip.y + sinf(angle) * 0.95f * unit, 0.72 * unit, 0.72 * unit, (LintColor){1, 0.95, 0.96}, 1);
        }
        LintDot(context, tip.x, tip.y, 0.55 * unit, 0.55 * unit, (LintColor){0.98, 0.78, 0.25}, 1);
    }
    if (level <= LintHome) return;
    float x = (LintHash(seed + 23) % 2 ? 16 : 44) * unit, y = 54.5f * unit;
    LintDot(context, x, y, 3 * unit, 0.9 * unit, (LintColor){0.05, 0.1, 0.03}, 0.4);
    CGContextSetRGBFillColor(context, 0.97, 0.93, 0.85, 1);
    UIBezierPath *stem = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(x - 1.7 * unit, y - 6.5 * unit, 3.4 * unit, 6.9 * unit) cornerRadius:1.5 * unit];
    CGContextAddPath(context, stem.CGPath);
    CGContextFillPath(context);
    CGContextSaveGState(context);
    CGContextClipToRect(context, CGRectMake(x - 7 * unit, y - 13 * unit, 14 * unit, 8.2 * unit));
    LintBall(context, x, y - 5.6 * unit, 5.6 * unit, (LintColor){1, 0.50, 0.50}, (LintColor){0.80, 0.18, 0.22});
    LintDot(context, x - 2.5 * unit, y - 7 * unit, 0.95 * unit, 0.85 * unit, (LintColor){1, 0.97, 0.94}, 1);
    LintDot(context, x + 1 * unit, y - 9 * unit, 1.1 * unit, 0.9 * unit, (LintColor){1, 0.97, 0.94}, 1);
    LintDot(context, x + 3.3 * unit, y - 6.3 * unit, 0.8 * unit, 0.75 * unit, (LintColor){1, 0.97, 0.94}, 1);
    CGContextRestoreGState(context);
    for (int eye = -1; eye <= 1; eye += 2) LintDot(context, x + eye * 0.75 * unit, y - 2.9 * unit, 0.32 * unit, 0.45 * unit, (LintColor){0.2, 0.13, 0.1}, 1);
}

@end

#pragma mark - What flies off

uint32_t LintSeed(NSString *identifier) {
    uint32_t seed = 2166136261u;
    for (NSUInteger i = 0; i < identifier.length; i++) seed = (seed ^ [identifier characterAtIndex:i]) * 16777619u;
    return LintHash(seed);
}

static CGContextRef LintCreateContext(CGFloat points, CGFloat scale) CF_RETURNS_RETAINED {
    size_t pixels = (size_t)ceil(points * scale);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, pixels, pixels, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextScaleCTM(context, scale, scale);
    CGContextSetLineCap(context, kCGLineCapRound);
    return context;
}

CGImageRef LintCreateSpeck(CGFloat scale) {
    CGContextRef context = LintCreateContext(6, scale);
    for (int i = 5; i > 0; i--) {
        CGContextSetRGBFillColor(context, 0.90, 0.88, 0.84, 0.34);
        CGContextFillEllipseInRect(context, CGRectMake(3 - i * 0.5, 3 - i * 0.5, i, i));
    }
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

CGImageRef LintCreateFluff(uint32_t seed, CGFloat scale) {
    CGContextRef context = LintCreateContext(12, scale);
    uint32_t state = LintHash(seed + 3);
    for (int i = 0; i < 16; i++) {
        CGPathRef path = LintCreateFiber(&state, CGPointMake(LintBetween(&state, 4.6, 7.4), LintBetween(&state, 4.8, 7.2)), LintBetween(&state, 3, 7), 1.3);
        LintStroke(context, path, (LintColor){0.93, 0.91, 0.88}, LintBetween(&state, 0.3, 0.6), 0.3);
        CGPathRelease(path);
    }
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}
