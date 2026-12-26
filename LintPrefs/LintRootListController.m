#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <Preferences/PSTableCell.h>
#import <UIKit/UIKit.h>
#import "../LintStore.h"
#import "LintShelf.h"

static const CGFloat LintHeaderHeight = 182;

@interface PSListController (LintScrolling)
- (void)scrollViewDidScroll:(UIScrollView *)scrollView;
@end

@interface PSListController (LintRows)
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath;
@end

@interface LintShelfCell : PSTableCell
@end

@implementation LintShelfCell
- (void)setBackgroundColor:(UIColor *)color { [super setBackgroundColor:UIColor.clearColor]; }
@end

@interface LintRootListController : PSListController
@end

static UIColor *LintAccentColor(void) {
    return [UIColor colorWithRed:253 / 255.0 green:167 / 255.0 blue:172 / 255.0 alpha:1]; // #fda7ac like the sileo page
}

static UIImage *LintRowSymbol(NSString *name) {
    UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium];
    UIImage *symbol = name.length ? [UIImage systemImageNamed:name withConfiguration:configuration] : nil;
    if (!symbol) return nil;
    CGSize box = CGSizeMake(29, 29), size = symbol.size;
    CGFloat scale = MIN(1, MIN(box.width / size.width, box.height / size.height));
    size = CGSizeMake(size.width * scale, size.height * scale);
    return [[[[UIGraphicsImageRenderer alloc] initWithSize:box] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [symbol drawInRect:CGRectMake((box.width - size.width) / 2, (box.height - size.height) / 2, size.width, size.height)];
    }] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

static UIImage *LintBlankIcon(void) {
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(29, 29)] imageWithActions:^(UIGraphicsImageRendererContext *context) {}];
}

static UIImage *LintGitHubIcon; // kept while settings is open so it is there right away next time

@implementation LintRootListController {
    UIImageView *_icon;
    UILabel *_title;           // the big one on the page
    UILabel *_navigationTitle; // and the one that takes over in the navigation bar
    LintShelf *_shelf;
}

+ (NSUserDefaults *)settings { return [[NSUserDefaults alloc] initWithSuiteName:LINT_SETTINGS]; }

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
        for (PSSpecifier *row in _specifiers) {
            UIImage *symbol = LintRowSymbol([row propertyForKey:@"symbol"]);
            if (symbol) [row setProperty:symbol forKey:@"iconImage"];
        }
        PSSpecifier *gitHub = [self specifierForID:@"GitHubCell"];
        [gitHub setProperty:LintGitHubIcon ?: LintBlankIcon() forKey:@"iconImage"];
        if (!LintGitHubIcon) [gitHub setProperty:@YES forKey:@"loading"];
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self setUpHeader];
    _shelf = [[LintShelf alloc] initWithFrame:CGRectMake(0, 0, 320, LintShelf.height)];
    _shelf.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self refreshIcon];
    [self refreshShelf];

    _navigationTitle = [UILabel new];
    _navigationTitle.text = @"Lint";
    _navigationTitle.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    _navigationTitle.alpha = 0;
    [_navigationTitle sizeToFit];
    self.navigationItem.titleView = _navigationTitle;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [UISwitch appearanceWhenContainedInInstancesOfClasses:@[LintRootListController.class]].onTintColor = LintAccentColor();
    self.view.tintColor = LintAccentColor();
    [self loadGitHubIcon];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    [super setPreferenceValue:value specifier:specifier];
    [self refreshShelf];
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [super tableView:tableView cellForRowAtIndexPath:indexPath];
    PSSpecifier *row = [self specifierAtIndexPath:indexPath];
    if ([[row propertyForKey:@"id"] isEqual:@"shelf"]) {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.userInteractionEnabled = YES;
        cell.backgroundConfiguration = UIBackgroundConfiguration.clearConfiguration;
        _shelf.frame = cell.contentView.bounds;
        [cell.contentView addSubview:_shelf];
    }
    BOOL link = [[row propertyForKey:@"id"] isEqual:@"GitHubCell"];
    if ([row propertyForKey:@"symbol"]) cell.imageView.tintColor = link ? UIColor.systemBlueColor : LintAccentColor();
    if (link) cell.textLabel.textColor = UIColor.systemBlueColor;
    [self showSpinner:[[row propertyForKey:@"loading"] boolValue] inCell:cell];
    return cell;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if ([[[self specifierAtIndexPath:indexPath] propertyForKey:@"id"] isEqual:@"shelf"]) return LintShelf.height;
    return [super tableView:tableView heightForRowAtIndexPath:indexPath];
}

#pragma mark - Header

- (void)setUpHeader {
    CGFloat width = CGRectGetWidth(self.table.bounds);
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, LintHeaderHeight)];

    _icon = [[UIImageView alloc] initWithFrame:CGRectMake((width - 100) / 2, 20, 100, 100)];
    _icon.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    _icon.layer.cornerRadius = 22;
    _icon.layer.cornerCurve = kCACornerCurveContinuous;
    _icon.clipsToBounds = YES;
    [header addSubview:_icon];

    _title = [[UILabel alloc] initWithFrame:CGRectMake(0, 130, width, 40)];
    _title.text = @"Lint";
    _title.font = [UIFont systemFontOfSize:30 weight:UIFontWeightBold];
    _title.textAlignment = NSTextAlignmentCenter;
    _title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _title.accessibilityTraits |= UIAccessibilityTraitHeader;
    [header addSubview:_title];

    self.table.tableHeaderView = header;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self followScrolling:self.table];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if ([PSListController instancesRespondToSelector:_cmd]) [super scrollViewDidScroll:scrollView];
    [self followScrolling:scrollView];
}

- (void)followScrolling:(UIScrollView *)scrollView {
    CGFloat top = scrollView.contentOffset.y + scrollView.adjustedContentInset.top;
    CGFloat alpha = top >= CGRectGetMaxY(_title.frame) ? 1 : 0;
    if (_navigationTitle.alpha != alpha) [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{ self->_navigationTitle.alpha = alpha; } completion:nil];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self refreshIcon];
}

- (void)refreshIcon {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    _icon.image = [UIImage imageNamed:dark ? @"LintIconDark" : @"LintIconLight" inBundle:[NSBundle bundleForClass:self.class] compatibleWithTraitCollection:nil];
}

- (void)refreshShelf {
    NSUserDefaults *settings = LintRootListController.settings;
    BOOL (^on)(NSString *) = ^(NSString *key) { return (BOOL)([settings objectForKey:key] ? [settings boolForKey:key] : YES); };
    NSInteger days = [settings integerForKey:@"days"];
    [_shelf showDays:days > 1 ? days : 14 look:(LintLook){[settings integerForKey:@"style"], on(@"details")} haptics:on(@"haptics") enabled:on(@"enabled")];
}

#pragma mark - GitHub

- (void)openGithub {
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"https://github.com/shalamand3r/Lint"] options:@{} completionHandler:nil];
}

- (void)loadGitHubIcon {
    if (LintGitHubIcon) {
        [self showGitHubIcon:LintGitHubIcon];
        return;
    }
    NSURL *address = [NSURL URLWithString:@"https://github.com/shalamand3r.png?size=120"];
    NSURLRequest *request = [NSURLRequest requestWithURL:address cachePolicy:NSURLRequestReturnCacheDataElseLoad timeoutInterval:15];
    __weak LintRootListController *weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        UIImage *picture = data ? [UIImage imageWithData:data] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            static NSData *shown;
            if (picture && ![data isEqualToData:shown]) {
                shown = data;
                CGRect frame = CGRectMake(0, 0, 29, 29);
                LintGitHubIcon = [[[UIGraphicsImageRenderer alloc] initWithSize:frame.size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
                    [[UIBezierPath bezierPathWithRoundedRect:frame cornerRadius:7] addClip];
                    [picture drawInRect:frame];
                }];
            }
            [weakSelf showGitHubIcon:LintGitHubIcon ?: LintRowSymbol(@"chevron.left.forwardslash.chevron.right")];
        });
    }] resume];
}

- (void)showGitHubIcon:(UIImage *)icon {
    PSSpecifier *row = [self specifierForID:@"GitHubCell"];
    if (!row || [row propertyForKey:@"iconImage"] == icon) return;
    [row setProperty:icon forKey:@"iconImage"];
    [row removePropertyForKey:@"loading"];
    [self reloadSpecifier:row];
}

- (void)showSpinner:(BOOL)loading inCell:(UITableViewCell *)cell {
    static const NSInteger tag = 1234;
    UIActivityIndicatorView *spinner = [cell.imageView viewWithTag:tag];
    if (!loading) {
        [spinner removeFromSuperview];
        return;
    }
    if (!spinner) {
        spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        spinner.tag = tag;
        spinner.translatesAutoresizingMaskIntoConstraints = NO;
        [cell.imageView addSubview:spinner];
        [NSLayoutConstraint activateConstraints:@[
            [spinner.centerXAnchor constraintEqualToAnchor:cell.imageView.centerXAnchor],
            [spinner.centerYAnchor constraintEqualToAnchor:cell.imageView.centerYAnchor],
        ]];
    }
    [spinner startAnimating];
}

@end
