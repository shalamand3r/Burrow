#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import "BurrowCover.h"

#define BURROW_SETTINGS @"com.shalamand3r.lint"
#define BURROW_APPS @"com.shalamand3r.lint.apps" // when each app was last clean under clean

#define BURROW_CHANGED "com.shalamand3r.lint.changed" // a setting the rows in root.plist post it too

#define BURROW_OPENED "com.shalamand3r.lint.opened" // an app was opened on the phone or in carplay
#define BURROW_WIPED "com.shalamand3r.lint.wiped"   // an icon was cleared from its menu

extern NSString *const BurrowStoreDidChangeNotification;

@interface BurrowStore : NSObject
@property (class, nonatomic, readonly) BurrowStore *shared;
@property (nonatomic, readonly) BOOL enabled, haptics;
@property (nonatomic, readonly) BurrowLook look;
@property (nonatomic, readonly) NSArray<NSString *> *apps;

- (CGFloat)levelForApp:(NSString *)app; // 0 is clean 1 is as covered as it gets
- (NSDictionary<NSString *, NSNumber *> *)levelsForApps:(NSSet<NSString *> *)apps; // only those with cover on them nil is every app
- (void)cleanApp:(NSString *)app; // cheap if it has none
- (void)catchUp; // carplay only reads what the phone saved
@end

BOOL BurrowInCar(void); // running in carplay instead of the home screen
void BurrowTell(const char *what, NSString *app);
void BurrowListen(const char *what, void (^heard)(NSString *app));
