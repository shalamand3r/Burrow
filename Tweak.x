#import "BurrowCover.h"
#import "BurrowStore.h"
#import "BurrowWiper.h"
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

@interface DBAppHistory : NSObject // carplay
@end

@interface SBApplication : NSObject
@property (nonatomic, readonly) NSString *bundleIdentifier;
@end

static const void *BurrowCoverKey = &BurrowCoverKey;

static NSHashTable<SBIconImageView *> *BurrowPictures(void) {
    static NSHashTable *pictures;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ pictures = [NSHashTable weakObjectsHashTable]; });
    return pictures;
}

static BOOL BurrowBelongsAt(NSString *location) {
    static NSSet *places;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        places = [NSSet setWithObjects:@"SBIconLocationRoot", @"SBIconLocationRootWithWidgets", @"SBIconLocationDock", @"SBIconLocationFloatingDock", @"SBIconLocationFolder", nil];
    });
    return location && [places containsObject:location];
}

static void BurrowPlace(BurrowCoverView *cover, UIView *picture) {
    NSArray<UIView *> *views = picture.subviews;
    UIView *badge = nil;
    for (UIView *view in views) {
        NSString *name = NSStringFromClass(view.class);
        if (![name containsString:@"Badge"] && ![name containsString:@"CloseBox"]) continue;
        badge = view;
        break;
    }
    if (!badge) {
        if (views.lastObject != cover) [picture addSubview:cover];
    } else if (cover.superview != picture || [views indexOfObject:cover] + 1 != [views indexOfObject:badge]) {
        [picture insertSubview:cover belowSubview:badge];
    }
}

static NSSet<NSString *> *BurrowHomeApps(void) {
    if (BurrowInCar()) { // only what is on its screen
        NSMutableSet *shown = [NSMutableSet set];
        for (SBIconImageView *picture in BurrowPictures().allObjects) {
            BurrowCoverView *cover = objc_getAssociatedObject(picture, BurrowCoverKey);
            if (cover.app) [shown addObject:cover.app];
        }
        return shown;
    }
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
    for (SBIconImageView *picture in BurrowPictures().allObjects) { // just in case one is missing
        BurrowCoverView *cover = objc_getAssociatedObject(picture, BurrowCoverKey);
        if (cover.app) [apps addObject:cover.app];
    }
    return apps;
}

static void BurrowPrepareSoon(void) {
    static BOOL waiting;
    if (waiting) return;
    waiting = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
        waiting = NO;
        [BurrowCover prepareLevels:[BurrowStore.shared levelsForApps:BurrowHomeApps()] look:BurrowStore.shared.look];
    });
}

static void BurrowUpdate(SBIconImageView *picture) {
    BurrowCoverView *cover = objc_getAssociatedObject(picture, BurrowCoverKey);
    SBIconView *iconView = picture.iconView;
    SBIcon *icon = picture.icon;
    BurrowStore *store = BurrowStore.shared;
    NSString *app = nil;
    if (iconView && (BurrowInCar() ? [icon respondsToSelector:@selector(applicationBundleID)] : [icon isApplicationIcon]) && BurrowBelongsAt(iconView.location)) {
        app = [icon applicationBundleID];
        [BurrowPictures() addObject:picture];
    }
    CGFloat level = [store levelForApp:app];
    if (!cover) {
        if (level <= 0) return;
        cover = [[BurrowCoverView alloc] initWithFrame:picture.bounds];
        cover.onClean = ^(NSString *wiped) { [BurrowStore.shared cleanApp:wiped]; };
        objc_setAssociatedObject(picture, BurrowCoverKey, cover, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BurrowPlace(cover, picture);
    if (!CGRectEqualToRect(cover.frame, picture.bounds)) cover.frame = picture.bounds;
    cover.cornerRadius = picture.continuousCornerRadius;
    [cover showApp:app level:level look:store.look];
    if (level > 0 && picture.window && [BurrowCover addShape:(BurrowShape){CGRectGetWidth(cover.bounds), picture.window.screen.scale, cover.cornerRadius}]) BurrowPrepareSoon();
}

static CFTimeInterval BurrowUpdated;

static void BurrowUpdateAll(void) {
    BurrowUpdated = CACurrentMediaTime();
    for (SBIconImageView *picture in BurrowPictures().allObjects) BurrowUpdate(picture);
    BurrowPrepareSoon();
}

%hook SBIconImageView

- (void)setIcon:(SBIcon *)icon location:(NSString *)location animated:(BOOL)animated {
    %orig;
    BurrowUpdate(self);
}

- (void)layoutSubviews {
    %orig;
    BurrowUpdate(self);
}

%end

%group Phone
%hook SpringBoard

- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[BurrowStoreDidChangeNotification, UIApplicationSignificantTimeChangeNotification]) {
        [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { BurrowUpdateAll(); }];
    }
}

- (void)frontDisplayDidChange:(id)display {
    %orig;
    static NSString *front;
    NSString *now = [display respondsToSelector:@selector(bundleIdentifier)] ? [display bundleIdentifier] : nil;
    if (now && ![now isEqualToString:front] && [BurrowStore.shared levelForApp:now] > 0) BurrowTell(BURROW_OPENED, now);
    if (front) [BurrowStore.shared cleanApp:front];
    if (now && ![now isEqualToString:front]) [BurrowStore.shared cleanApp:now];
    front = [now copy];
    if (!now && CACurrentMediaTime() - BurrowUpdated > 1800) BurrowUpdateAll(); // cover doesnt get thicker any faster
}

%end
%end

#pragma mark - Clearing it

static NSString *const BurrowClear = @"com.shalamand3r.lint.dustoff";

static NSString *BurrowCoveredApp(SBIconView *iconView) {
    if (![iconView.icon isApplicationIcon] || !BurrowBelongsAt(iconView.location)) return nil;
    NSString *app = [iconView.icon applicationBundleID];
    return [BurrowStore.shared levelForApp:app] > 0 ? app : nil;
}

static void BurrowWipe(NSString *app) {
    BOOL shown = NO;
    for (SBIconImageView *picture in BurrowPictures().allObjects) {
        BurrowCoverView *cover = objc_getAssociatedObject(picture, BurrowCoverKey);
        if (!cover.window || !cover.covered || ![cover.app isEqualToString:app] || !picture.iconView) continue;
        [BurrowWiper wipe:cover on:picture.iconView haptics:BurrowStore.shared.haptics && !BurrowInCar()];
        shown = YES;
    }
    if (!shown) [BurrowStore.shared cleanApp:app];
}

%group Car
%hook DBAppHistory

- (void)_bundleIdentifierDidBecomeVisible:(NSString *)app previousBundleIdentifier:(NSString *)previous {
    %orig;
    NSString *used = [app isKindOfClass:NSString.class] ? app : [previous isKindOfClass:NSString.class] ? previous : nil;
    if (!used) return;
    [BurrowStore.shared cleanApp:used];
    BurrowTell(BURROW_OPENED, used);
}

%end
%end

%group Menu
%hook SBIconView

- (NSArray<SBSApplicationShortcutItem *> *)applicationShortcutItems {
    NSArray *items = %orig;
    if (!BurrowCoveredApp(self)) return items;
    SBSApplicationShortcutItem *item = [NSClassFromString(@"SBSApplicationShortcutItem") new];
    if (!item) return items;
    item.type = BurrowClear;
    BurrowStyle style = BurrowStore.shared.look.style;
    item.localizedTitle = style == BurrowStyleWinter ? @"Clear Snow" : style == BurrowStyleSummer ? @"Clear Sand" : style == BurrowStyleFall ? @"Clear Leaves" : @"Clear Flowers";
    Class iconClass = NSClassFromString(@"SBSApplicationShortcutSystemIcon");
    if ([iconClass instancesRespondToSelector:@selector(initWithSystemImageName:)]) item.icon = [[iconClass alloc] initWithSystemImageName:@"sparkles"];
    return [items ?: @[] arrayByAddingObject:item];
}

+ (void)activateShortcut:(SBSApplicationShortcutItem *)item withBundleIdentifier:(NSString *)app forIconView:(SBIconView *)iconView {
    if (![item.type isEqualToString:BurrowClear]) {
        %orig;
        return;
    }
    NSString *covered = BurrowCoveredApp(iconView);
    if (covered) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC * 2 / 5), dispatch_get_main_queue(), ^{
        BurrowTell(BURROW_WIPED, covered); // so it plays in carplay as well
        BurrowWipe(covered);
    });
}

%end
%end

static void BurrowStartInCar(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[BurrowStoreDidChangeNotification, UIApplicationSignificantTimeChangeNotification]) {
        [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { BurrowUpdateAll(); }];
    }
    [center addObserverForName:UISceneWillConnectNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        static BOOL waiting;
        if (waiting) return;
        waiting = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            waiting = NO;
            [BurrowStore.shared catchUp];
        });
    }];
    BurrowListen(BURROW_WIPED, ^(NSString *app) { BurrowWipe(app); });
}

%ctor {
    %init;
    BurrowListen(BURROW_OPENED, ^(NSString *app) { [BurrowStore.shared cleanApp:app]; });
    if (BurrowInCar()) {
        BurrowStartInCar();
        Class history = NSClassFromString(@"DBAppHistory") ?: NSClassFromString(@"CARAppHistory"); // its name on ios 15
        if ([history instancesRespondToSelector:@selector(_bundleIdentifierDidBecomeVisible:previousBundleIdentifier:)]) %init(Car, DBAppHistory = history);
        return;
    }
    %init(Phone);
    Class iconView = NSClassFromString(@"SBIconView");
    if ([iconView instancesRespondToSelector:@selector(applicationShortcutItems)] && [iconView respondsToSelector:@selector(activateShortcut:withBundleIdentifier:forIconView:)]) %init(Menu);
}
