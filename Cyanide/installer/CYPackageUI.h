//
//  CYPackageUI.h
//  Cyanide
//
//  Presentation helpers shared by every screen that lists packages.
//

#import <UIKit/UIKit.h>
#import "Package.h"
#import "PackageQueue.h"

NS_ASSUME_NONNULL_BEGIN

// The built-in packages plus the tweak bundles that have no catalog entry,
// sorted by name. The extra entries exist only for display.
NSArray<Package *> *CYBrowsablePackages(void);
BOOL CYPackageIsDisplayOnly(Package *pkg);
// The settings section with the package's controls, or NSIntegerMax.
NSInteger CYPackageControlsSection(Package *pkg);
// Sections reachable through a package in the browser.
NSSet<NSNumber *> *CYSectionsCoveredByPackages(void);

UIColor *CYPackageColor(Package *pkg);
NSString *CYCategorySymbol(NSString *category);
UIColor *CYCategoryColor(NSString *category);
NSString *CYPackageSubtitle(Package *pkg);
// Short state for lists; nil when there is nothing worth saying.
NSString *_Nullable CYPackageStateText(Package *pkg, UIColor *_Nullable *_Nullable color);

// The one-tap action for a package in a list. `open` shows its page, used
// when the package needs a choice first.
UIButton *_Nullable CYPackageQuickButton(Package *pkg, UIViewController *host, void (^open)(void));
UIMenu *_Nullable CYPackageMenu(Package *pkg, UIViewController *host, void (^open)(void));

void CYOpenPackage(UIViewController *from, Package *pkg);
void CYOpenQueue(UIViewController *from);
void CYOpenQuickLoader(UIViewController *from);
BOOL CYSelectTab(UIViewController *from, NSString *englishTitle);

// Calls `block` on the main queue, coalesced, whenever package state changes.
// Observation ends with the returned token.
id CYObservePackages(void (^block)(void));

NS_ASSUME_NONNULL_END
