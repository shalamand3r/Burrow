#import "LintDust.h"
#import "LintStore.h"
#import "LintWiper.h"
#import <objc/runtime.h>

@interface SBIcon : NSObject
- (BOOL)isApplicationIcon;
- (NSString *)applicationBundleID;
@end

@interface SBSApplicationShortcutIcon : NSObject
@end

@interface SBSApplicationShortcutSystemIcon : SBSApplicationShortcutIcon
- (instancetype)initWithSystemImageName:(NSString *)name;
@end

@interface SBSApplicationShortcutItem : NSObject
@property (nonatomic, copy) NSString *type, *localizedTitle;
@property (nonatomic, copy) SBSApplicationShortcutIcon *icon;
@end

@interface SBIconView : UIView
@property (nonatomic, readonly) SBIcon *icon;
@property (nonatomic, copy) NSString *location;
@end

@interface SBIconImageView : UIView
@property (nonatomic, readonly) SBIcon *icon;
@property (nonatomic, readonly) NSString *location;
@property (nonatomic, weak) SBIconView *iconView;
@property (nonatomic, readonly) double continuousCornerRadius;
@end

@interface SBFolder : NSObject
- (NSSet<SBIcon *> *)allIcons;
@end

@interface SBIconController : UIViewController
+ (instancetype)sharedInstance;
- (SBFolder *)rootFolder;
@end

@interface SBApplication : NSObject
@property (nonatomic, readonly) NSString *bundleIdentifier;
@end

static const void *LintDustKey = &LintDustKey;

static NSHashTable<SBIconImageView *> *LintPictures(void) {
    static NSHashTable *pictures;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ pictures = [NSHashTable weakObjectsHashTable]; });
    return pictures;
}

static BOOL LintBelongsAt(NSString *location) {
    static NSSet *places;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        places = [NSSet setWithObjects:@"SBIconLocationRoot", @"SBIconLocationRootWithWidgets", @"SBIconLocationDock", @"SBIconLocationFloatingDock", @"SBIconLocationFolder", nil];
    });
    return location && [places containsObject:location];
}

static void LintPlace(LintDustView *dust, UIView *picture) {
    NSArray<UIView *> *views = picture.subviews;
    UIView *badge = nil;
    for (UIView *view in views) {
        NSString *name = NSStringFromClass(view.class);
        if (![name containsString:@"Badge"] && ![name containsString:@"CloseBox"]) continue;
        badge = view;
        break;
    }
    if (!badge) {
        if (views.lastObject != dust) [picture addSubview:dust];
    } else if (dust.superview != picture || [views indexOfObject:dust] + 1 != [views indexOfObject:badge]) {
        [picture insertSubview:dust belowSubview:badge];
    }
}

static NSSet<NSString *> *LintHomeApps(void) {
    Class controllerClass = NSClassFromString(@"SBIconController");
    SBIconController *controller = [controllerClass respondsToSelector:@selector(sharedInstance)] ? [controllerClass sharedInstance] : nil;
    SBFolder *root = [controller respondsToSelector:@selector(rootFolder)] ? [controller rootFolder] : nil;
    if (![root respondsToSelector:@selector(allIcons)]) return nil;
    NSMutableSet *apps = [NSMutableSet set];
    for (SBIcon *icon in [root allIcons]) {
        NSString *app = [icon isApplicationIcon] ? [icon applicationBundleID] : nil;
        if (app) [apps addObject:app];
    }
    if (!apps.count) return nil;
    for (SBIconImageView *picture in LintPictures().allObjects) { // just in case one is missing
        LintDustView *dust = objc_getAssociatedObject(picture, LintDustKey);
        if (dust.app) [apps addObject:dust.app];
    }
    return apps;
}

static void LintPrepareSoon(void) {
    static BOOL waiting;
    if (waiting) return;
    waiting = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
        waiting = NO;
        [LintDust prepareLevels:[LintStore.shared levelsForApps:LintHomeApps()] look:LintStore.shared.look];
    });
}

static void LintUpdate(SBIconImageView *picture) {
    LintDustView *dust = objc_getAssociatedObject(picture, LintDustKey);
    SBIconView *iconView = picture.iconView;
    SBIcon *icon = picture.icon;
    LintStore *store = LintStore.shared;
    NSString *app = nil;
    if (iconView && [icon isApplicationIcon] && LintBelongsAt(iconView.location)) {
        app = [icon applicationBundleID];
        [LintPictures() addObject:picture];
    }
    CGFloat level = [store levelForApp:app];
    if (!dust) {
        if (level <= 0) return;
        dust = [[LintDustView alloc] initWithFrame:picture.bounds];
        dust.onClean = ^(NSString *wiped) { [LintStore.shared cleanApp:wiped]; };
        objc_setAssociatedObject(picture, LintDustKey, dust, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    LintPlace(dust, picture);
    if (!CGRectEqualToRect(dust.frame, picture.bounds)) dust.frame = picture.bounds;
    dust.cornerRadius = picture.continuousCornerRadius;
    [dust showApp:app level:level look:store.look];
    if (level > 0 && picture.window && [LintDust addShape:(LintShape){CGRectGetWidth(dust.bounds), picture.window.screen.scale, dust.cornerRadius}]) LintPrepareSoon();
}

static CFTimeInterval LintUpdated;

static void LintUpdateAll(void) {
    LintUpdated = CACurrentMediaTime();
    for (SBIconImageView *picture in LintPictures().allObjects) LintUpdate(picture);
    LintPrepareSoon();
}

%hook SBIconImageView

- (void)setIcon:(SBIcon *)icon location:(NSString *)location animated:(BOOL)animated {
    %orig;
    LintUpdate(self);
}

- (void)layoutSubviews {
    %orig;
    LintUpdate(self);
}

%end

%hook SpringBoard

- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[LintStoreDidChangeNotification, UIApplicationSignificantTimeChangeNotification]) {
        [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { LintUpdateAll(); }];
    }
}

- (void)frontDisplayDidChange:(id)display {
    %orig;
    static NSString *front;
    NSString *now = [display respondsToSelector:@selector(bundleIdentifier)] ? [display bundleIdentifier] : nil;
    if (front) [LintStore.shared cleanApp:front];
    if (now && ![now isEqualToString:front]) [LintStore.shared cleanApp:now];
    front = [now copy];
    if (!now && CACurrentMediaTime() - LintUpdated > 1800) LintUpdateAll(); // dust doesnt get thicker any faster
}

%end

#pragma mark - Dust Off

static NSString *const LintDustOff = @"com.shalamand3r.lint.dustoff";

static NSString *LintDustyApp(SBIconView *iconView) {
    if (![iconView.icon isApplicationIcon] || !LintBelongsAt(iconView.location)) return nil;
    NSString *app = [iconView.icon applicationBundleID];
    return [LintStore.shared levelForApp:app] > 0 ? app : nil;
}

static void LintWipe(NSString *app) {
    BOOL shown = NO;
    for (SBIconImageView *picture in LintPictures().allObjects) {
        LintDustView *dust = objc_getAssociatedObject(picture, LintDustKey);
        if (!dust.window || !dust.dusty || ![dust.app isEqualToString:app] || !picture.iconView) continue;
        [[LintWiper wiperOn:picture.iconView] wipe:dust haptics:LintStore.shared.haptics];
        shown = YES;
    }
    if (!shown) [LintStore.shared cleanApp:app];
}

%group Menu
%hook SBIconView

- (NSArray<SBSApplicationShortcutItem *> *)applicationShortcutItems {
    NSArray *items = %orig;
    if (!LintDustyApp(self)) return items;
    SBSApplicationShortcutItem *item = [NSClassFromString(@"SBSApplicationShortcutItem") new];
    if (!item) return items;
    item.type = LintDustOff;
    LintStyle style = LintStore.shared.look.style;
    item.localizedTitle = style == LintStyleSnow ? @"Clear Snow" : style == LintStyleCobwebs ? @"Clear Cobwebs" : style == LintStyleMoss ? @"Clear Moss" : @"Dust Off";
    Class iconClass = NSClassFromString(@"SBSApplicationShortcutSystemIcon");
    if ([iconClass instancesRespondToSelector:@selector(initWithSystemImageName:)]) item.icon = [[iconClass alloc] initWithSystemImageName:@"sparkles"];
    return [items ?: @[] arrayByAddingObject:item];
}

+ (void)activateShortcut:(SBSApplicationShortcutItem *)item withBundleIdentifier:(NSString *)app forIconView:(SBIconView *)iconView {
    if (![item.type isEqualToString:LintDustOff]) {
        %orig;
        return;
    }
    NSString *dusty = LintDustyApp(iconView);
    if (dusty) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC * 2 / 5), dispatch_get_main_queue(), ^{ LintWipe(dusty); });
}

%end
%end

%ctor {
    %init;
    Class iconView = NSClassFromString(@"SBIconView");
    if ([iconView instancesRespondToSelector:@selector(applicationShortcutItems)] && [iconView respondsToSelector:@selector(activateShortcut:withBundleIdentifier:forIconView:)]) %init(Menu);
}
