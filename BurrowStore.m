#import "BurrowStore.h"
#import "BurrowCover.h"
#import <notify.h>
#import <objc/message.h>
#import <sqlite3.h>

NSString *const BurrowStoreDidChangeNotification = @"BurrowStoreDidChange";

static const NSTimeInterval BurrowDay = 86400;

@interface BurrowStore ()
- (void)reload;
@end

static void BurrowReceived(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
    [BurrowStore.shared reload];
}

BOOL BurrowInCar(void) {
    static BOOL car;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ car = [NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.CarPlayApp"]; });
    return car;
}

#pragma mark - Between the phone and CarPlay

static uint64_t BurrowNumber(NSString *app) { // a notification only has room for a number
    uint64_t number = 14695981039346656037u;
    for (const char *letter = app.UTF8String; *letter; letter++) number = (number ^ (uint8_t)*letter) * 1099511628211u;
    return number;
}

void BurrowTell(const char *what, NSString *app) {
    int token;
    if (!app || notify_register_check(what, &token) != NOTIFY_STATUS_OK) return;
    notify_set_state(token, BurrowNumber(app));
    notify_post(what);
    notify_cancel(token);
}

void BurrowListen(const char *what, void (^heard)(NSString *app)) {
    int token;
    notify_register_dispatch(what, &token, dispatch_get_main_queue(), ^(int current) {
        uint64_t number = 0;
        notify_get_state(current, &number);
        for (NSString *app in BurrowStore.shared.apps) {
            if (BurrowNumber(app) != number) continue;
            heard(app);
            return;
        }
    });
}

static NSDictionary<NSString *, NSNumber *> *BurrowReadHistory(void) { // nil if it cannot be read right now
    NSMutableDictionary *history = [NSMutableDictionary dictionary];
    BOOL finished = NO;
    sqlite3 *database = NULL;
    sqlite3_stmt *query = NULL;
    if (sqlite3_open_v2("/var/mobile/Library/CoreDuet/Knowledge/knowledgeC.db", &database, SQLITE_OPEN_READONLY, NULL) == SQLITE_OK) {
        sqlite3_busy_timeout(database, 3000);
        if (sqlite3_prepare_v2(database, "SELECT ZVALUESTRING, MAX(ZENDDATE), MIN(ZSTARTDATE) FROM ZOBJECT WHERE ZSTREAMNAME = '/app/usage' GROUP BY ZVALUESTRING", -1, &query, NULL) == SQLITE_OK) {
            double oldest = 0;
            int step;
            while ((step = sqlite3_step(query)) == SQLITE_ROW) {
                const char *app = (const char *)sqlite3_column_text(query, 0);
                double last = sqlite3_column_double(query, 1), first = sqlite3_column_double(query, 2);
                if (!app || last <= 0) continue;
                history[@(app)] = @(last + NSTimeIntervalSince1970);
                if (first > 0 && (oldest == 0 || first < oldest)) oldest = first;
            }
            finished = step == SQLITE_DONE;
            if (oldest > 0) history[@""] = @(oldest + NSTimeIntervalSince1970);
        }
        sqlite3_finalize(query);
    }
    sqlite3_close(database);
    return finished ? history : nil;
}

static NSTimeInterval BurrowInstallDate(NSString *app) {
    Class proxyClass = NSClassFromString(@"LSApplicationProxy");
    SEL make = NSSelectorFromString(@"applicationProxyForIdentifier:"), date = NSSelectorFromString(@"registeredDate");
    if (![proxyClass respondsToSelector:make]) return 0;
    id proxy = ((id (*)(id, SEL, id))objc_msgSend)(proxyClass, make, app);
    if (![proxy respondsToSelector:date]) return 0;
    NSDate *registered = ((id (*)(id, SEL))objc_msgSend)(proxy, date);
    return [registered isKindOfClass:NSDate.class] ? registered.timeIntervalSince1970 : 0;
}

static NSArray<NSString *> *BurrowInstalledApps(void) {
    Class controllerClass = NSClassFromString(@"SBApplicationController");
    SEL shared = NSSelectorFromString(@"sharedInstance"), all = NSSelectorFromString(@"allBundleIdentifiers");
    if (![controllerClass respondsToSelector:shared]) return @[];
    id controller = ((id (*)(id, SEL))objc_msgSend)(controllerClass, shared);
    id apps = [controller respondsToSelector:all] ? ((id (*)(id, SEL))objc_msgSend)(controller, all) : nil;
    return [apps isKindOfClass:NSSet.class] ? [apps allObjects] : [apps isKindOfClass:NSArray.class] ? apps : @[];
}

@implementation BurrowStore {
    NSInteger _days;
    NSMutableDictionary<NSString *, NSNumber *> *_clean;
    BOOL _enabled, _reading, _unsaved;
    NSTimeInterval _saveAt;
}

+ (BurrowStore *)shared {
    static BurrowStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ store = [self new]; });
    return store;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    [self readSettings];
    NSDictionary *saved = [[[NSUserDefaults alloc] initWithSuiteName:BURROW_APPS] dictionaryForKey:@"clean"];
    _clean = [saved mutableCopy] ?: [NSMutableDictionary dictionary];
    if (!saved && !BurrowInCar()) [self startFromHistory:20];
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, BurrowReceived, CFSTR(BURROW_CHANGED), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    return self;
}

- (void)readSettings {
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:BURROW_SETTINGS];
    BOOL (^on)(NSString *) = ^(NSString *key) { return (BOOL)([defaults objectForKey:key] ? [defaults boolForKey:key] : YES); };
    _enabled = on(@"enabled");
    _look = (BurrowLook){.style = [defaults integerForKey:@"style"], .details = on(@"details")};
    _haptics = on(@"haptics");
    NSInteger days = [defaults integerForKey:@"days"];
    _days = days > 1 ? days : 14;
}

- (void)reload {
    [self readSettings];
    [self changed];
}

- (NSArray<NSString *> *)apps { return _clean.allKeys; }

- (void)catchUp {
    NSDictionary<NSString *, NSNumber *> *saved = [[[NSUserDefaults alloc] initWithSuiteName:BURROW_APPS] dictionaryForKey:@"clean"];
    for (NSString *app in saved) if (saved[app].doubleValue > _clean[app].doubleValue) _clean[app] = saved[app];
    [self reload];
}

- (void)changed {
    [NSNotificationCenter.defaultCenter postNotificationName:BurrowStoreDidChangeNotification object:nil];
}

#pragma mark - Levels

- (CGFloat)levelForApp:(NSString *)app {
    if (!_enabled || !app || _reading) return 0;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSNumber *clean = _clean[app];
    if (!clean && BurrowInCar()) return 0; // the phone has not seen it yet
    if (!clean) { // just installed
        _clean[app] = @(now);
        [self saveIn:2];
        return 0;
    }
    CGFloat level = ((now - clean.doubleValue) / BurrowDay - 1) / (_days - 1);
    return MIN(MAX(level, 0), 1);
}

- (NSDictionary<NSString *, NSNumber *> *)levelsForApps:(NSSet<NSString *> *)apps {
    NSMutableDictionary *levels = [NSMutableDictionary dictionary];
    for (NSString *app in apps.allObjects ?: _clean.allKeys) {
        CGFloat level = [self levelForApp:app];
        if (level > 0) levels[app] = @(level);
    }
    return levels;
}

- (void)cleanApp:(NSString *)app {
    if (!app) return;
    BOOL covered = [self levelForApp:app] > 0;
    _clean[app] = @(NSDate.date.timeIntervalSince1970);
    [self saveIn:covered ? 2 : 1800];
    if (!covered) return;
    [self changed];
}

#pragma mark - Remembering

- (void)startFromHistory:(NSInteger)tries { // it is locked until the phone was unlocked once
    _reading = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSDictionary<NSString *, NSNumber *> *history = BurrowReadHistory();
        if (!history && tries > 1) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self startFromHistory:tries - 1]; });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            NSTimeInterval now = NSDate.date.timeIntervalSince1970, oldest = [history[@""] doubleValue];
            for (NSString *app in BurrowInstalledApps()) {
                NSTimeInterval last = [history[app] doubleValue] ?: oldest;
                if (last <= 0 || last > now) last = now;
                if (!self->_clean[app]) self->_clean[app] = @(MAX(last, MIN(BurrowInstallDate(app), now)));
            }
            self->_reading = NO;
            [self saveIn:2];
            [self changed];
        });
    });
}

- (void)saveIn:(NSTimeInterval)seconds {
    if (BurrowInCar()) return; // only the phone writes
    NSTimeInterval at = NSProcessInfo.processInfo.systemUptime + seconds;
    if (_unsaved && at >= _saveAt) return;
    _unsaved = YES;
    _saveAt = at;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_unsaved && self->_saveAt == at) [self save];
    });
}

- (void)save {
    _unsaved = NO;
    NSArray *installed = BurrowInstalledApps();
    if (installed.count) { // forget apps that were deleted
        NSMutableSet *gone = [NSMutableSet setWithArray:_clean.allKeys];
        [gone minusSet:[NSSet setWithArray:installed]];
        [_clean removeObjectsForKeys:gone.allObjects];
    }
    [[[NSUserDefaults alloc] initWithSuiteName:BURROW_APPS] setObject:_clean forKey:@"clean"];
}

@end
