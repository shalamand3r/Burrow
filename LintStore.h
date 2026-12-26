#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import "LintDust.h"

#define LINT_SETTINGS @"com.shalamand3r.lint"
#define LINT_APPS @"com.shalamand3r.lint.apps" // when each app was last clean under clean

#define LINT_CHANGED "com.shalamand3r.lint.changed" // a setting the rows in root.plist post it too

extern NSString *const LintStoreDidChangeNotification;

@interface LintStore : NSObject
@property (class, nonatomic, readonly) LintStore *shared;
@property (nonatomic, readonly) BOOL enabled, haptics;
@property (nonatomic, readonly) LintLook look;

- (CGFloat)levelForApp:(NSString *)app; // 0 is clean 1 is as dusty as it gets
- (NSDictionary<NSString *, NSNumber *> *)levelsForApps:(NSSet<NSString *> *)apps; // only those with dust on them nil is every app
- (void)cleanApp:(NSString *)app; // cheap if it has none
@end
