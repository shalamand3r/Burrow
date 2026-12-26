#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

enum { LintSteps = 14 }; // from clean to fully dusty

typedef NS_ENUM(NSInteger, LintStyle) {
    LintStyleDust,
    LintStyleSnow,
    LintStyleCobwebs,
    LintStyleMoss,
};

typedef struct { LintStyle style; BOOL details; } LintLook;

typedef struct { CGFloat size, scale, radius; } LintShape;

@interface LintDust : NSObject
@property (nonatomic, readonly) size_t pixels;       // width and height
@property (nonatomic, readonly) const uint8_t *bytes; // rgba premultiplied
@property (nonatomic, readonly) CGImageRef image;

+ (instancetype)dustWithSeed:(uint32_t)seed level:(CGFloat)level shape:(LintShape)shape look:(LintLook)look;

+ (instancetype)readyDustWithSeed:(uint32_t)seed level:(CGFloat)level shape:(LintShape)shape look:(LintLook)look exact:(BOOL *)exact;

+ (void)prepareLevels:(NSDictionary<NSString *, NSNumber *> *)levels look:(LintLook)look;
+ (BOOL)addShape:(LintShape)shape; // yes if it is a new one
@end

uint32_t LintSeed(NSString *identifier);

CGImageRef LintCreateSpeck(CGFloat scale) CF_RETURNS_RETAINED;
CGImageRef LintCreateFluff(uint32_t seed, CGFloat scale) CF_RETURNS_RETAINED;
