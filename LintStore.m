#import "LintStore.h"
#import "LintDust.h"
#import <objc/message.h>
#import <sqlite3.h>

NSString *const LintStoreDidChangeNotification = @"LintStoreDidChange";

static const NSTimeInterval LintDay = 86400;

@interface LintStore ()
- (void)reload;
@end

static void LintReceived(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
    [LintStore.shared reload];
}

static NSDictionary<NSString *, NSNumber *> *LintReadHistory(void) {
    NSMutableDictionary *history = [NSMutableDictionary dictionary];
    sqlite3 *database = NULL;
    sqlite3_stmt *query = NULL;
    if (sqlite3_open_v2("/var/mobile/Library/CoreDuet/Knowledge/knowledgeC.db", &database, SQLITE_OPEN_READONLY, NULL) == SQLITE_OK) {
        sqlite3_busy_timeout(database, 3000);
        if (sqlite3_prepare_v2(database, "SELECT ZVALUESTRING, MAX(ZENDDATE), MIN(ZSTARTDATE) FROM ZOBJECT WHERE ZSTREAMNAME = '/app/usage' GROUP BY ZVALUESTRING", -1, &query, NULL) == SQLITE_OK) {
            double oldest = 0;
            while (sqlite3_step(query) == SQLITE_ROW) {
                const char *app = (const char *)sqlite3_column_text(query, 0);
                double last = sqlite3_column_double(query, 1), first = sqlite3_column_double(query, 2);
                if (!app || last <= 0) continue;
                history[@(app)] = @(last + NSTimeIntervalSince1970);
                if (first > 0 && (oldest == 0 || first < oldest)) oldest = first;
            }
            if (oldest > 0) history[@""] = @(oldest + NSTimeIntervalSince1970);
        }
        sqlite3_finalize(query);
    }
    sqlite3_close(database);
    return history;
}

static NSTimeInterval LintInstallDate(NSString *app) {
    Class proxyClass = NSClassFromString(@"LSApplicationProxy");
    SEL make = NSSelectorFromString(@"applicationProxyForIdentifier:"), date = NSSelectorFromString(@"registeredDate");
    if (![proxyClass respondsToSelector:make]) return 0;
    id proxy = ((id (*)(id, SEL, id))objc_msgSend)(proxyClass, make, app);
    if (![proxy respondsToSelector:date]) return 0;
    NSDate *registered = ((id (*)(id, SEL))objc_msgSend)(proxy, date);
    return [registered isKindOfClass:NSDate.class] ? registered.timeIntervalSince1970 : 0;
}

static NSArray<NSString *> *LintInstalledApps(void) {
    Class controllerClass = NSClassFromString(@"SBApplicationController");
    SEL shared = NSSelectorFromString(@"sharedInstance"), all = NSSelectorFromString(@"allBundleIdentifiers");
    if (![controllerClass respondsToSelector:shared]) return @[];
    id controller = ((id (*)(id, SEL))objc_msgSend)(controllerClass, shared);
    id apps = [controller respondsToSelector:all] ? ((id (*)(id, SEL))objc_msgSend)(controller, all) : nil;
    return [apps isKindOfClass:NSSet.class] ? [apps allObjects] : [apps isKindOfClass:NSArray.class] ? apps : @[];
}

@implementation LintStore {
    NSInteger _days;
    NSMutableDictionary<NSString *, NSNumber *> *_clean;
    BOOL _reading, _unsaved;
    NSTimeInterval _saveAt;
}

+ (LintStore *)shared {
    static LintStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ store = [self new]; });
    return store;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    [self readSettings];
    NSDictionary *saved = [[[NSUserDefaults alloc] initWithSuiteName:LINT_APPS] dictionaryForKey:@"clean"];
    _clean = [saved mutableCopy] ?: [NSMutableDictionary dictionary];
    if (!saved) [self startFromHistory];
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, LintReceived, CFSTR(LINT_CHANGED), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    return self;
}

- (void)readSettings {
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:LINT_SETTINGS];
    BOOL (^on)(NSString *) = ^(NSString *key) { return (BOOL)([defaults objectForKey:key] ? [defaults boolForKey:key] : YES); };
    _enabled = on(@"enabled");
    _look = (LintLook){[defaults integerForKey:@"style"], on(@"details")};
    _haptics = on(@"haptics");
    NSInteger days = [defaults integerForKey:@"days"];
    _days = days > 1 ? days : 14;
}

- (void)reload {
    [self readSettings];
    [self changed];
}

- (void)changed {
    [NSNotificationCenter.defaultCenter postNotificationName:LintStoreDidChangeNotification object:nil];
}

#pragma mark - Dust

- (CGFloat)levelForApp:(NSString *)app {
    if (!_enabled || !app || _reading) return 0;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSNumber *clean = _clean[app];
    if (!clean) { // just installed
        _clean[app] = @(now);
        [self saveIn:2];
        return 0;
    }
    CGFloat level = ((now - clean.doubleValue) / LintDay - 1) / (_days - 1);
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
    BOOL dusty = [self levelForApp:app] > 0;
    _clean[app] = @(NSDate.date.timeIntervalSince1970);
    [self saveIn:dusty ? 2 : 1800];
    if (!dusty) return;
    [self changed];
}

#pragma mark - Remembering

- (void)startFromHistory {
    _reading = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSDictionary<NSString *, NSNumber *> *history = LintReadHistory();
        dispatch_async(dispatch_get_main_queue(), ^{
            NSTimeInterval now = NSDate.date.timeIntervalSince1970, oldest = [history[@""] doubleValue];
            for (NSString *app in LintInstalledApps()) {
                NSTimeInterval last = [history[app] doubleValue] ?: oldest;
                if (last <= 0 || last > now) last = now;
                if (!self->_clean[app]) self->_clean[app] = @(MAX(last, MIN(LintInstallDate(app), now)));
            }
            self->_reading = NO;
            [self saveIn:2];
            [self changed];
        });
    });
}

- (void)saveIn:(NSTimeInterval)seconds {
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
    NSArray *installed = LintInstalledApps();
    if (installed.count) { // forget apps that were deleted
        NSMutableSet *gone = [NSMutableSet setWithArray:_clean.allKeys];
        [gone minusSet:[NSSet setWithArray:installed]];
        [_clean removeObjectsForKeys:gone.allObjects];
    }
    [[[NSUserDefaults alloc] initWithSuiteName:LINT_APPS] setObject:_clean forKey:@"clean"];
}

@end
