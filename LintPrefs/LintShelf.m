#import "LintShelf.h"
#import "../LintWiper.h"

static const CGFloat LintIconSize = 57, LintIconTop = 18;

@interface UIImage (LintIcons)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)identifier format:(int)format scale:(CGFloat)scale;
@end

@implementation LintShelf {
    NSArray<UIView *> *_icons;
    NSArray<LintDustView *> *_dust;
    NSArray<UILabel *> *_labels;
    NSInteger _days;
    LintLook _look;
    BOOL _enabled, _haptics;
}

+ (CGFloat)height { return LintIconTop + LintIconSize + 38; } // with the labels

+ (NSArray<NSString *> *)apps {
    return @[@"com.apple.mobileslideshow", @"com.apple.Maps", @"com.apple.Passbook", @"com.apple.Health"];
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    self.layer.cornerRadius = 22;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    NSMutableArray *icons = [NSMutableArray array], *dusts = [NSMutableArray array], *labels = [NSMutableArray array];
    for (NSString *app in LintShelf.apps) {
        UIView *icon = [[UIView alloc] initWithFrame:CGRectMake(0, 0, LintIconSize, LintIconSize)];
        UIImageView *picture = [[UIImageView alloc] initWithFrame:icon.bounds];
        picture.image = [UIImage _applicationIconImageForBundleIdentifier:app format:2 scale:UIScreen.mainScreen.scale];
        picture.layer.cornerRadius = LintIconSize * 0.225;
        picture.layer.cornerCurve = kCACornerCurveContinuous;
        picture.layer.borderWidth = 0.5;
        picture.layer.borderColor = [UIColor colorWithWhite:0.5 alpha:0.3].CGColor;
        [icon addSubview:picture];
        LintDustView *dust = [[LintDustView alloc] initWithFrame:icon.bounds];
        dust.cornerRadius = LintIconSize * 0.225;
        [icon addSubview:dust];
        [self addSubview:icon];
        __weak LintShelf *weakSelf = self;
        dust.onClean = ^(NSString *wiped) { [weakSelf settleAgain]; };
        [icon addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped:)]];

        UILabel *label = [UILabel new];
        label.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
        label.textColor = UIColor.secondaryLabelColor;
        label.textAlignment = NSTextAlignmentCenter;
        [self addSubview:label];
        [icons addObject:icon];
        [dusts addObject:dust];
        [labels addObject:label];
    }
    _icons = icons;
    _dust = dusts;
    _labels = labels;
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat gap = (CGRectGetWidth(self.bounds) - LintIconSize * _icons.count) / (_icons.count + 1);
    for (NSUInteger i = 0; i < _icons.count; i++) {
        CGRect frame = CGRectMake(gap + (LintIconSize + gap) * i, LintIconTop, LintIconSize, LintIconSize);
        _icons[i].frame = frame;
        _labels[i].frame = CGRectMake(CGRectGetMinX(frame) - gap / 2, CGRectGetMaxY(frame) + 6, LintIconSize + gap, 16);
    }
}

- (void)showDays:(NSInteger)days look:(LintLook)look haptics:(BOOL)haptics enabled:(BOOL)enabled {
    _days = days;
    _look = look;
    _enabled = enabled;
    _haptics = haptics;
    for (NSUInteger i = 0; i < _labels.count; i++) {
        NSInteger day = [self dayAt:i];
        _labels[i].text = i == 0 ? @"Today" : [NSString stringWithFormat:@"%ld days", (long)day];
    }
    [self settle];
}

- (NSInteger)dayAt:(NSUInteger)index { return lround((double)_days * index / (_icons.count - 1)); }

- (void)settle {
    for (NSUInteger i = 0; i < _dust.count; i++) {
        CGFloat level = _enabled ? ([self dayAt:i] - 1.0) / (_days - 1.0) : 0;
        [_dust[i] showApp:LintShelf.apps[i] level:level look:_look];
    }
}

- (void)tapped:(UITapGestureRecognizer *)tap { [[LintWiper wiperOn:tap.view] wipe:_dust[[_icons indexOfObject:tap.view]] haptics:_haptics]; }

- (void)settleAgain {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(settle) object:nil];
    [self performSelector:@selector(settle) withObject:nil afterDelay:3];
}

- (void)willMoveToWindow:(UIWindow *)window {
    [super willMoveToWindow:window];
    if (!window) [NSObject cancelPreviousPerformRequestsWithTarget:self];
}

@end
