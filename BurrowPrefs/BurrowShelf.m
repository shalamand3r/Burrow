#import "BurrowShelf.h"
#import "../BurrowWiper.h"

static const CGFloat BurrowIconSize = 57, BurrowIconTop = 18;

@interface UIImage (BurrowIcons)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)identifier format:(int)format scale:(CGFloat)scale;
@end

@implementation BurrowShelf {
    NSArray<UIView *> *_icons;
    NSArray<BurrowCoverView *> *_covers;
    NSArray<UILabel *> *_labels;
    NSInteger _days;
    BurrowLook _look;
    BOOL _enabled, _haptics;
}

+ (CGFloat)height { return BurrowIconTop + BurrowIconSize + 38; } // with the labels

+ (NSArray<NSString *> *)apps {
    return @[@"com.apple.mobileslideshow", @"com.apple.Maps", @"com.apple.Passbook", @"com.apple.Health"];
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    self.layer.cornerRadius = 22;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    NSMutableArray *icons = [NSMutableArray array], *covers = [NSMutableArray array], *labels = [NSMutableArray array];
    for (NSString *app in BurrowShelf.apps) {
        UIView *icon = [[UIView alloc] initWithFrame:CGRectMake(0, 0, BurrowIconSize, BurrowIconSize)];
        UIImageView *picture = [[UIImageView alloc] initWithFrame:icon.bounds];
        picture.image = [UIImage _applicationIconImageForBundleIdentifier:app format:2 scale:UIScreen.mainScreen.scale];
        picture.layer.cornerRadius = BurrowIconSize * 0.225;
        picture.layer.cornerCurve = kCACornerCurveContinuous;
        picture.layer.borderWidth = 0.5;
        picture.layer.borderColor = [UIColor colorWithWhite:0.5 alpha:0.3].CGColor;
        [icon addSubview:picture];
        BurrowCoverView *cover = [[BurrowCoverView alloc] initWithFrame:icon.bounds];
        cover.cornerRadius = BurrowIconSize * 0.225;
        cover.fadesIn = YES;
        [icon addSubview:cover];
        [self addSubview:icon];
        __weak BurrowShelf *weakSelf = self;
        cover.onClean = ^(NSString *wiped) { [weakSelf settleAgain]; };
        [icon addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped:)]];

        UILabel *label = [UILabel new];
        label.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
        label.textColor = UIColor.secondaryLabelColor;
        label.textAlignment = NSTextAlignmentCenter;
        [self addSubview:label];
        [icons addObject:icon];
        [covers addObject:cover];
        [labels addObject:label];
    }
    _icons = icons;
    _covers = covers;
    _labels = labels;
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat gap = (CGRectGetWidth(self.bounds) - BurrowIconSize * _icons.count) / (_icons.count + 1);
    for (NSUInteger i = 0; i < _icons.count; i++) {
        CGRect frame = CGRectMake(gap + (BurrowIconSize + gap) * i, BurrowIconTop, BurrowIconSize, BurrowIconSize);
        _icons[i].frame = frame;
        _labels[i].frame = CGRectMake(CGRectGetMinX(frame) - gap / 2, CGRectGetMaxY(frame) + 6, BurrowIconSize + gap, 16);
    }
}

- (void)showDays:(NSInteger)days look:(BurrowLook)look haptics:(BOOL)haptics enabled:(BOOL)enabled {
    _days = days;
    _look = look;
    _enabled = enabled;
    _haptics = haptics;
    for (NSUInteger i = 0; i < _labels.count; i++) {
        NSInteger day = [self dayAt:i];
        _labels[i].text = i == 0 ? @"Today" : day == 1 ? @"1 day" : [NSString stringWithFormat:@"%ld days", (long)day];
    }
    [self settle];
}

- (NSInteger)dayAt:(NSUInteger)index { return lround((double)_days * index / (_icons.count - 1)); }

- (void)settle {
    for (NSUInteger i = 0; i < _covers.count; i++) {
        CGFloat level = _enabled ? ([self dayAt:i] - 1.0) / (_days - 1.0) : 0;
        [_covers[i] showApp:BurrowShelf.apps[i] level:level look:_look];
    }
}

- (void)tapped:(UITapGestureRecognizer *)tap { [BurrowWiper wipe:_covers[[_icons indexOfObject:tap.view]] on:tap.view haptics:_haptics]; }

- (void)settleAgain {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(settle) object:nil];
    [self performSelector:@selector(settle) withObject:nil afterDelay:3];
}

- (void)willMoveToWindow:(UIWindow *)window {
    [super willMoveToWindow:window];
    if (!window) [NSObject cancelPreviousPerformRequestsWithTarget:self];
}

@end
