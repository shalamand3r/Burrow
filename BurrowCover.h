#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

enum { BurrowSteps = 14 }; // from clean to fully covered
extern const float BurrowHome; // somebody moves in above this

typedef NS_ENUM(NSInteger, BurrowStyle) { // saved in the settings winter was already 1
    BurrowStyleSpring,
    BurrowStyleWinter,
    BurrowStyleSummer,
    BurrowStyleFall,
};

typedef struct { BurrowStyle style; BOOL details; } BurrowLook;

typedef struct { CGFloat size, scale, radius; } BurrowShape;

@interface BurrowCover : NSObject
@property (nonatomic, readonly) size_t pixels;       // width and height
@property (nonatomic, readonly) const uint8_t *bytes; // rgba premultiplied
@property (nonatomic, readonly) CGImageRef image;

+ (instancetype)coverWithSeed:(uint32_t)seed level:(CGFloat)level shape:(BurrowShape)shape look:(BurrowLook)look;

+ (instancetype)readyCoverWithSeed:(uint32_t)seed level:(CGFloat)level shape:(BurrowShape)shape look:(BurrowLook)look exact:(BOOL *)exact;

+ (void)prepareLevels:(NSDictionary<NSString *, NSNumber *> *)levels look:(BurrowLook)look;
+ (BOOL)addShape:(BurrowShape)shape; // yes if it is a new one
@end

uint32_t BurrowSeed(NSString *identifier);

typedef NS_ENUM(NSInteger, BurrowPiece) {
    BurrowPiecePetal,
    BurrowPieceLeaf,
};

enum { BurrowPieceSize = 14 };

CGImageRef BurrowCreatePiece(BurrowPiece piece, uint32_t kind, CGFloat scale) CF_RETURNS_RETAINED;
