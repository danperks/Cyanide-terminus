//
//  CYPackageUI.m
//  Cyanide
//

#import "CYPackageUI.h"
#import "CYTheme.h"
#import "PackageCatalog.h"
#import "PackageDetailViewController.h"
#import "QueueReviewViewController.h"
#import "../SettingsViewController.h"
#import "../Localization/CyanideLanguage.h"
#import "../ios27_availability.h"
#import "../tweaks/RepoTweaks.h"
#import "../LogTextView.h"

static NSString * const kDisplayOnlyPrefix = @"ui.bundle.";

static Package *cy_display_package(NSString *key, NSString *name, NSString *summary, NSString *category,
                                   NSString *symbol, NSInteger section)
{
    Package *p = [[Package alloc] initWithIdentifier:[kDisplayOnlyPrefix stringByAppendingString:key]
                                                name:name shortDescription:summary longDescription:@""
                                             version:@"1.0" author:@"Cyanide" category:category
                                          symbolName:symbol kind:PackageInstallKindDirectTool
                                          enabledKey:nil isNew:NO];
    p.settingsSection = section;
    NSString *reason = ios27_unavailable_section(section);
    if (reason) { p.installDisabledReason = reason; p.unstableWarning = reason; }
    return p;
}

static NSArray<Package *> *cy_display_packages(void)
{
    static NSArray *list; static dispatch_once_t once;
    dispatch_once(&once, ^{
        list = @[
            cy_display_package(@"layout-editor", @"Layout Editor", @"Edit the Home Screen layout with a live preview",
                               @"Home Screen", @"slider.horizontal.below.rectangle", SectionLayoutEditor),
            cy_display_package(@"gravity-lite", @"Gravity Lite", @"Physics for your Home Screen icons",
                               @"Home Screen", @"arrow.down.circle.fill", SectionGravityLite),
        ];
    });
    return list;
}

BOOL CYPackageIsDisplayOnly(Package *pkg) { return [pkg.identifier hasPrefix:kDisplayOnlyPrefix]; }

NSArray<Package *> *CYBrowsablePackages(void)
{
    NSMutableArray<Package *> *out = [NSMutableArray array];
    NSMutableSet *covered = [NSMutableSet set];
    for (Package *p in [PackageCatalog allPackages]) {
        // Source-imported JavaScript tweaks live in the Sources tab.
        if ([p.category isEqualToString:@"JavaScript Tweaks"]) continue;
        [out addObject:p];
        [covered addObject:@(p.settingsSection)];
    }
    for (Package *p in cy_display_packages())
        if (![covered containsObject:@(p.settingsSection)]) [out addObject:p];
    return [out sortedArrayUsingComparator:^NSComparisonResult(Package *a, Package *b) {
        return [a.name caseInsensitiveCompare:b.name];
    }];
}

NSInteger CYPackageControlsSection(Package *pkg)
{
    if (pkg.settingsSection == NSIntegerMax || pkg.isInstallDisabled) return NSIntegerMax;
    if (ios27_unavailable_section(pkg.settingsSection)) return NSIntegerMax;
    return pkg.settingsSection;
}

NSSet<NSNumber *> *CYSectionsCoveredByPackages(void)
{
    NSMutableSet *set = [NSMutableSet set];
    for (Package *p in CYBrowsablePackages()) {
        if (p.settingsSection == NSIntegerMax) continue;
        // Only when the page shows the controls, or when neither place can.
        if (CYPackageControlsSection(p) != NSIntegerMax || ios27_unavailable_section(p.settingsSection))
            [set addObject:@(p.settingsSection)];
    }
    // Its single row only switches to the Sources tab.
    [set addObject:@(SectionRepoTweaks)];
    return set;
}

UIColor *CYPackageColor(Package *pkg)
{
    if (pkg.isInstallDisabled && !pkg.isInstalled) return CYColorInkTertiary();
    return CYColorForKey(pkg.identifier);
}

NSString *CYCategorySymbol(NSString *cat)
{
    return @{ @"Status Bar": @"chart.bar.fill", @"Home Screen": @"square.grid.2x2.fill",
              @"Theming": @"paintbrush.fill", @"SpringBoard": @"sparkles", @"System": @"cpu",
              @"Beta": @"flask.fill", @"Experimental": @"flask.fill", @"In Development": @"hammer.fill",
              @"JavaScript Tweaks": @"curlybraces" }[cat ?: @""] ?: @"shippingbox.fill";
}

UIColor *CYCategoryColor(NSString *cat)
{
    NSDictionary *map = @{ @"Status Bar": @1, @"Home Screen": @0, @"Theming": @4, @"SpringBoard": @7,
                           @"System": @9, @"Beta": @5, @"Experimental": @8, @"In Development": @5,
                           @"JavaScript Tweaks": @3 };
    NSNumber *i = map[cat ?: @""];
    return i ? CYColorPalette(i.unsignedIntegerValue) : CYColorForKey(cat);
}

NSString *CYPackageSubtitle(Package *pkg)
{
    NSString *reason = pkg.isInstallDisabled ? pkg.installDisabledReason : nil;
    NSString *desc = pkg.shortDescription ?: @"";
    if (!reason.length) return desc;
    if (pkg.isInstalled) return desc.length
        ? [NSString stringWithFormat:@"Installed, unsupported here · %@ · %@", reason, desc]
        : [NSString stringWithFormat:@"Installed, unsupported here · %@", reason];
    return desc.length ? [NSString stringWithFormat:@"%@ · %@", reason, desc] : reason;
}

NSString *CYPackageStateText(Package *pkg, UIColor **color)
{
    UIColor *c = nil; NSString *t = nil;
    PackageQueueIntent intent = [[PackageQueue sharedQueue] intentForPackage:pkg];
    if (intent == PackageQueueIntentInstall) { t = @"Queued"; c = CYColorAccent(); }
    else if (intent == PackageQueueIntentUninstall) { t = @"Removing"; c = CYColorDanger(); }
    else if (pkg.isInstalled) { t = @"Active"; c = CYColorPositive(); }
    else if (pkg.isInstallDisabled) {
        t = [pkg.category isEqualToString:@"In Development"] ? @"Disabled" : @"Unsupported"; c = CYColorWarning();
    }
    else if (pkg.kind == PackageInstallKindDirectTool) { t = @"Manual"; c = CYColorInkSecondary(); }
    else if ([pkg.category caseInsensitiveCompare:@"Beta"] == NSOrderedSame) { t = @"Beta"; c = CYColorViolet(); }
    if (color) *color = c;
    return t;
}

#pragma mark - Quick actions

static BOOL cy_needs_choice(Package *pkg)
{
    if (pkg.isInstalled) return NO;
    if ([pkg.identifier isEqualToString:@"com.darksword.themer"]) return !settings_themer_has_selected_theme();
    if ([pkg.identifier isEqualToString:@"com.darksword.snowboardlite"]) return !settings_snowboardlite_has_selected_theme();
    if ([pkg.identifier isEqualToString:@"com.darksword.livewp"]) return ![SettingsViewController liveWPHasSelectedVideo];
    return NO;
}

static BOOL cy_has_quick_action(Package *pkg)
{
    if (pkg.kind == PackageInstallKindDirectTool || pkg.creatorOnly) return NO;
    if (pkg.kind == PackageInstallKindRepoTweak) return NO;   // updates are decided on its page
    if ([pkg.identifier isEqualToString:@"com.darksword.livewp"] && pkg.isInstalled) return NO;
    return !pkg.isInstallDisabled || pkg.isInstalled ||
           [[PackageQueue sharedQueue] intentForPackage:pkg] != PackageQueueIntentNone;
}

static void cy_toggle(Package *pkg, UIViewController *host, void (^open)(void))
{
    PackageQueue *q = [PackageQueue sharedQueue];
    if ([q intentForPackage:pkg] != PackageQueueIntentNone) {
        log_user("[INSTALLER] Removed %s from queue\n", pkg.name.UTF8String);
        [q removePackage:pkg];
        return;
    }
    if (cy_needs_choice(pkg)) { open(); return; }
    PackageQueueIntent next = pkg.isInstalled ? PackageQueueIntentUninstall : PackageQueueIntentInstall;
    NSString *reason = nil;
    if (![q canQueueIntent:next forPackage:pkg reason:&reason]) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Cannot Queue Install"
            message:reason ?: @"This package cannot be queued yet." preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [host presentViewController:a animated:YES completion:nil];
        return;
    }
    log_user("[INSTALLER] Pending %s: %s\n", pkg.isInstalled ? "deactivation" : "activation", pkg.name.UTF8String);
    [q toggleForPackage:pkg];
}

static void cy_describe(Package *pkg, NSString **title, NSString **symbol, UIColor **color)
{
    PackageQueueIntent intent = [[PackageQueue sharedQueue] intentForPackage:pkg];
    if (intent != PackageQueueIntentNone) { *title = @"Cancel"; *symbol = @"xmark"; *color = CYColorAccent(); }
    else if (pkg.isInstalled) { *title = @"Deactivate"; *symbol = @"power"; *color = CYColorDanger(); }
    else if (cy_needs_choice(pkg)) { *title = @"Set Up"; *symbol = @"slider.horizontal.3"; *color = CYColorAccent(); }
    else { *title = @"Activate"; *symbol = @"plus"; *color = CYColorAccent(); }
}

UIButton *CYPackageQuickButton(Package *pkg, UIViewController *host, void (^open)(void))
{
    if (!cy_has_quick_action(pkg)) return nil;
    NSString *title, *symbol; UIColor *color;
    cy_describe(pkg, &title, &symbol, &color);
    __weak UIViewController *weakHost = host;
    UIButton *b = CYRoundButton(symbol, color, title, ^{ cy_toggle(pkg, weakHost, open); });
    b.accessibilityLabel = [NSString stringWithFormat:@"%@ %@", CyanideLocalized(title), pkg.name];
    return b;
}

UIMenu *CYPackageMenu(Package *pkg, UIViewController *host, void (^open)(void))
{
    NSMutableArray *items = [NSMutableArray array];
    [items addObject:[UIAction actionWithTitle:@"Open" image:[UIImage systemImageNamed:@"arrow.up.right"] identifier:nil
                                       handler:^(UIAction *_) { open(); }]];
    if (cy_has_quick_action(pkg)) {
        NSString *title, *symbol; UIColor *color;
        cy_describe(pkg, &title, &symbol, &color);
        __weak UIViewController *weakHost = host;
        UIAction *a = [UIAction actionWithTitle:title image:[UIImage systemImageNamed:symbol] identifier:nil
                                        handler:^(UIAction *_) { cy_toggle(pkg, weakHost, open); }];
        if (color == CYColorDanger()) a.attributes = UIMenuElementAttributesDestructive;
        [items addObject:a];
    }
    return [UIMenu menuWithTitle:@"" children:items];
}

#pragma mark - Navigation

static UINavigationController *cy_nav(UIViewController *from)
{
    return [from isKindOfClass:UINavigationController.class] ? (UINavigationController *)from : from.navigationController;
}

void CYOpenPackage(UIViewController *from, Package *pkg)
{
    // A display-only entry has nothing to show but its controls.
    NSInteger section = CYPackageIsDisplayOnly(pkg) ? CYPackageControlsSection(pkg) : NSIntegerMax;
    UIViewController *page = section != NSIntegerMax
        ? [[SettingsViewController alloc] initWithUnderlyingSection:section bundleTitle:pkg.name]
        : [[PackageDetailViewController alloc] initWithPackage:pkg];
    [cy_nav(from) pushViewController:page animated:YES];
}

void CYOpenQueue(UIViewController *from)
{
    UINavigationController *nav = cy_nav(from);
    if ([nav.topViewController isKindOfClass:QueueReviewViewController.class]) return;
    for (UIViewController *vc in nav.viewControllers.reverseObjectEnumerator) {
        if ([vc isKindOfClass:QueueReviewViewController.class]) { [nav popToViewController:vc animated:YES]; return; }
    }
    [nav pushViewController:[QueueReviewViewController new] animated:YES];
}

void CYOpenQuickLoader(UIViewController *from)
{
    SettingsViewController *page = [[SettingsViewController alloc] initWithUnderlyingSection:SectionQuickLoader
                                                                                 bundleTitle:@"QuickLoader"];
    page.quickLoaderStandalone = YES;
    [cy_nav(from) pushViewController:page animated:YES];
}

BOOL CYSelectTab(UIViewController *from, NSString *title)
{
    UITabBarController *tab = [from isKindOfClass:UITabBarController.class] ? (UITabBarController *)from : from.tabBarController;
    for (UIViewController *vc in tab.viewControllers) {
        if (CyanideStringMatchesEnglish(vc.tabBarItem.title, title)) { tab.selectedViewController = vc; return YES; }
    }
    return NO;
}

@interface CYPackageObserver : NSObject
@property (nonatomic, copy) void (^block)(void);
@property (nonatomic) BOOL pending;
@end

@implementation CYPackageObserver
- (void)changed:(NSNotification *)note
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.pending) return;
        self.pending = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            self.pending = NO;
            if (self.block) self.block();
        });
    });
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
@end

id CYObservePackages(void (^block)(void))
{
    CYPackageObserver *o = [CYPackageObserver new];
    o.block = block;
    for (NSString *n in @[ PackageQueueDidChangeNotification, kSettingsActionsDidCompleteNotification,
                           kSettingsRemoteCallStateDidChangeNotification, RepoTweaksDidRefreshNotification,
                           RepoSourcesEnabledDidChangeNotification, UIApplicationDidBecomeActiveNotification ])
        [NSNotificationCenter.defaultCenter addObserver:o selector:@selector(changed:) name:n object:nil];
    return o;
}
