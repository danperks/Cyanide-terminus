//
//  CYPackageBrowserViewController.m
//  Cyanide
//

#import "CYPackageBrowserViewController.h"
#import "CYTheme.h"
#import "CYPackageUI.h"
#import "PackageCatalog.h"
#import "PackageQueue.h"
#import "../SettingsViewController.h"
#import "../Localization/CyanideLanguage.h"

static NSString * const kFilterAll = @"*all";
static NSString * const kFilterActive = @"*active";
static NSString * const kChipsKind = @"chips";

@interface CYPackageCell : UICollectionViewCell
@property (nonatomic, strong) UIView *card;
@end

@implementation CYPackageCell
- (void)setHighlighted:(BOOL)h
{
    [super setHighlighted:h];
    CYAnimate(h ? 0.15 : 0.3, ^{ self.card.transform = h ? CGAffineTransformMakeScale(0.97, 0.97) : CGAffineTransformIdentity; });
}
- (void)prepareForReuse
{
    [super prepareForReuse];
    [self.card removeFromSuperview];
    self.card = nil;
}
@end

@interface CYChipsHeader : UICollectionReusableView
@end
@implementation CYChipsHeader
@end

@interface CYPackageBrowserViewController () <UICollectionViewDataSource, UICollectionViewDelegate, UISearchResultsUpdating>
@property (nonatomic, strong) UICollectionView *grid;
@property (nonatomic, strong) UIScrollView *chips;
@property (nonatomic, strong) UIStackView *chipRow;
@property (nonatomic, strong) UISearchController *searchCtl;
@property (nonatomic, strong) CYStateView *empty;
@property (nonatomic, copy) NSArray<Package *> *all;
@property (nonatomic, copy) NSArray<Package *> *shown;
@property (nonatomic, copy) NSString *filter;
@property (nonatomic, copy) NSString *query;
@property (nonatomic, copy) NSString *chipSignature;
@property (nonatomic, strong) id observer;
@property (nonatomic) BOOL revealed;
@end

@implementation CYPackageBrowserViewController

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.title = @"Packages";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    self.view.backgroundColor = CYColorCanvas();
    self.filter = kFilterAll;
    self.query = @"";

    self.searchCtl = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchCtl.searchResultsUpdater = self;
    self.searchCtl.obscuresBackgroundDuringPresentation = NO;
    self.searchCtl.searchBar.placeholder = @"Search all tweaks";
    self.navigationItem.searchController = self.searchCtl;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;

    self.chips = [UIScrollView new];
    self.chips.showsHorizontalScrollIndicator = NO;
    self.chips.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.chips.alwaysBounceHorizontal = YES;
    self.chipRow = CYHStack(kCYSpace, nil);
    self.chipRow.translatesAutoresizingMaskIntoConstraints = NO;
    [self.chips addSubview:self.chipRow];
    UILayoutGuide *g = self.chips.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.chipRow.topAnchor constraintEqualToAnchor:g.topAnchor],
        [self.chipRow.bottomAnchor constraintEqualToAnchor:g.bottomAnchor],
        [self.chipRow.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:kCYGutter],
        [self.chipRow.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-kCYGutter],
    ]];
    [self.chipRow.heightAnchor constraintEqualToAnchor:self.chips.frameLayoutGuide.heightAnchor].active = YES;

    self.grid = [[UICollectionView alloc] initWithFrame:self.view.bounds collectionViewLayout:[self makeLayout]];
    self.grid.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.grid.backgroundColor = CYColorCanvas();
    self.grid.dataSource = self;
    self.grid.delegate = self;
    self.grid.alwaysBounceVertical = YES;
    self.grid.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.grid registerClass:CYPackageCell.class forCellWithReuseIdentifier:@"pkg"];
    [self.grid registerClass:CYChipsHeader.class forSupplementaryViewOfKind:kChipsKind withReuseIdentifier:@"chips"];
    [self.view addSubview:self.grid];

    __weak typeof(self) weakSelf = self;
    self.observer = CYObservePackages(^{ [weakSelf reload]; });
    CYObserveHinge(self.view, ^{ [weakSelf.grid.collectionViewLayout invalidateLayout]; });
    [self reload];
}

- (UICollectionViewLayout *)makeLayout
{
    __weak typeof(self) weakSelf = self;
    return [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger i, id<NSCollectionLayoutEnvironment> env) {
        CGFloat width = env.container.effectiveContentSize.width;
        BOOL regular = env.traitCollection.horizontalSizeClass == UIUserInterfaceSizeClassRegular;
        NSInteger cols = width >= 1100 ? 3 : (width >= 600 && (regular || width >= 700)) ? 2 : 1;
        NSCollectionLayoutSize *itemSize = [NSCollectionLayoutSize
            sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1.0 / cols]
                   heightDimension:[NSCollectionLayoutDimension estimatedDimension:88]];
        NSCollectionLayoutItem *item = [NSCollectionLayoutItem itemWithLayoutSize:itemSize];
        NSCollectionLayoutSize *groupSize = [NSCollectionLayoutSize
            sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                   heightDimension:[NSCollectionLayoutDimension estimatedDimension:88]];
        NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:groupSize repeatingSubitem:item count:cols];
        group.interItemSpacing = [NSCollectionLayoutSpacing fixedSpacing:kCYGap];
        // With the hinge bent, one column sits on each side of the fold.
        UIView *host = weakSelf.viewIfLoaded;
        CGRect fold = host ? CYFoldRect(host, YES) : CGRectNull;
        if (!CGRectIsNull(fold)) {
            UIEdgeInsets safe = host.safeAreaInsets;
            CGFloat start = safe.left + kCYGutter, end = host.bounds.size.width - safe.right - kCYGutter;
            CGFloat gap = MAX(fold.size.width, 24);
            CGFloat lw = floor(CGRectGetMidX(fold) - gap / 2 - start), rw = floor(end - (CGRectGetMidX(fold) + gap / 2));
            if (lw > 200 && rw > 200) {
                NSMutableArray *pair = [NSMutableArray array];
                BOOL rtl = host.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
                for (NSNumber *w in rtl ? @[ @(rw), @(lw) ] : @[ @(lw), @(rw) ])
                    [pair addObject:[NSCollectionLayoutItem itemWithLayoutSize:[NSCollectionLayoutSize
                        sizeWithWidthDimension:[NSCollectionLayoutDimension absoluteDimension:w.doubleValue]
                               heightDimension:[NSCollectionLayoutDimension estimatedDimension:88]]]];
                group = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:groupSize subitems:pair];
                group.interItemSpacing = [NSCollectionLayoutSpacing fixedSpacing:gap];
            }
        }
        NSCollectionLayoutSection *s = [NSCollectionLayoutSection sectionWithGroup:group];
        s.interGroupSpacing = kCYGap;
        s.contentInsets = NSDirectionalEdgeInsetsMake(kCYGap, kCYGutter, 28, kCYGutter);
        NSCollectionLayoutBoundarySupplementaryItem *head = [NSCollectionLayoutBoundarySupplementaryItem
            boundarySupplementaryItemWithLayoutSize:[NSCollectionLayoutSize
                sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                       heightDimension:[NSCollectionLayoutDimension absoluteDimension:44]]
                                        elementKind:kChipsKind alignment:NSRectAlignmentTop];
        // The chip strip runs edge to edge.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        s.supplementariesFollowContentInsets = NO;
#pragma clang diagnostic pop
        s.boundarySupplementaryItems = @[ head ];
        return s;
    }];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    [self reload];
}

- (void)viewIsAppearing:(BOOL)animated
{
    [super viewIsAppearing:animated];
    if (self.revealed) return;
    [self.grid layoutIfNeeded];
    self.revealed = YES;
    NSArray *cells = [self.grid.visibleCells sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return [@(a.frame.origin.y * 10000 + a.frame.origin.x) compare:@(b.frame.origin.y * 10000 + b.frame.origin.x)];
    }];
    CYReveal([cells valueForKey:@"contentView"]);
}

#pragma mark - Data

- (BOOL)isActive:(Package *)p
{
    return p.isInstalled || [[PackageQueue sharedQueue] intentForPackage:p] != PackageQueueIntentNone;
}

- (void)reload
{
    // Usable packages first; the ones this iOS can't run follow.
    NSArray *sorted = CYBrowsablePackages();
    NSMutableArray *usable = [NSMutableArray array], *blocked = [NSMutableArray array];
    for (Package *p in sorted) [(p.isInstallDisabled && !p.isInstalled ? blocked : usable) addObject:p];
    self.all = [usable arrayByAddingObjectsFromArray:blocked];
    [self rebuildChips];
    [self applyFilter];
    [self updateReapplyButton];
}

- (void)applyFilter
{
    NSStringCompareOptions opt = NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch;
    NSString *q = self.query;
    NSMutableArray *out = [NSMutableArray array];
    for (Package *p in self.all) {
        if ([self.filter isEqualToString:kFilterActive] && ![self isActive:p]) continue;
        if (![self.filter hasPrefix:@"*"] && ![p.category isEqualToString:self.filter]) continue;
        if (q.length &&
            [p.name rangeOfString:q options:opt].location == NSNotFound &&
            [p.shortDescription rangeOfString:q options:opt].location == NSNotFound &&
            [p.category rangeOfString:q options:opt].location == NSNotFound &&
            [CyanideLocalized(p.shortDescription) rangeOfString:q options:opt].location == NSNotFound) continue;
        [out addObject:p];
    }
    self.shown = out;
    [self.grid reloadData];
    [self updateEmpty];
}

- (void)updateEmpty
{
    if (self.shown.count) { self.grid.backgroundView = nil; self.empty = nil; return; }
    __weak typeof(self) weakSelf = self;
    CYStateView *v;
    if (self.query.length) {
        v = [CYStateView stateWithSymbol:@"magnifyingglass" title:@"No Matches"
                                 message:[NSString stringWithFormat:@"Nothing matches “%@”. Try another name or category.", self.query]];
        [v setActionTitle:@"Clear Search" symbol:nil action:^{ weakSelf.searchCtl.searchBar.text = @""; [weakSelf selectFilter:kFilterAll]; }];
    } else if ([self.filter isEqualToString:kFilterActive]) {
        v = [CYStateView stateWithSymbol:@"moon.zzz" title:@"Nothing Active Yet"
                                 message:@"Activate a package and it shows up here."];
        [v setActionTitle:@"Browse Packages" symbol:nil action:^{ [weakSelf selectFilter:kFilterAll]; }];
    } else {
        v = [CYStateView stateWithSymbol:@"shippingbox" title:@"No Packages" message:@"There are no packages to show."];
    }
    v.topClearance = 48;
    v.hidden = YES;
    self.empty = v;
    self.grid.backgroundView = v;
    v.hidden = NO;
}

- (void)updateSearchResultsForSearchController:(UISearchController *)c
{
    NSString *q = c.searchBar.text ?: @"";
    if ([q isEqualToString:self.query]) return;
    self.query = q;
    [self applyFilter];
}

- (void)selectFilter:(NSString *)f
{
    self.filter = f;
    self.query = self.searchCtl.searchBar.text ?: @"";
    [self rebuildChips];
    CYCrossfade(self.grid, ^{ [self applyFilter]; });
}

- (void)rebuildChips
{
    NSUInteger active = 0;
    NSMutableArray *cats = [NSMutableArray array];
    for (Package *p in self.all) {
        if ([self isActive:p]) active++;
        if (p.category && ![cats containsObject:p.category]) [cats addObject:p.category];
    }
    [cats sortUsingSelector:@selector(compare:)];
    if (![self.filter hasPrefix:@"*"] && ![cats containsObject:self.filter]) self.filter = kFilterAll;
    NSString *sig = [NSString stringWithFormat:@"%@|%lu|%lu|%@", self.filter, (unsigned long)active, (unsigned long)self.all.count, cats];
    if ([sig isEqualToString:self.chipSignature]) return;
    self.chipSignature = sig;
    for (UIView *v in self.chipRow.arrangedSubviews) [v removeFromSuperview];
    [self.chipRow addArrangedSubview:[self chip:kFilterAll title:@"All" symbol:@"square.grid.2x2" count:self.all.count]];
    [self.chipRow addArrangedSubview:[self chip:kFilterActive title:@"Active" symbol:@"checkmark.circle" count:active]];
    for (NSString *c in cats) [self.chipRow addArrangedSubview:[self chip:c title:c symbol:CYCategorySymbol(c) count:NSNotFound]];
}

- (UIView *)chip:(NSString *)key title:(NSString *)title symbol:(NSString *)symbol count:(NSUInteger)count
{
    BOOL on = [self.filter isEqualToString:key];
    UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
    c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    NSString *t = CyanideLocalized(title);
    c.title = count == NSNotFound ? t : [NSString stringWithFormat:@"%@  %lu", t, (unsigned long)count];
    c.image = CYSymbol(symbol, 12, UIFontWeightSemibold);
    c.imagePadding = 6;
    c.contentInsets = NSDirectionalEdgeInsetsMake(8, 14, 8, 14);
    c.baseBackgroundColor = on ? CYColorInverse() : CYColorSurface();
    c.baseForegroundColor = on ? CYColorOnInverse() : CYColorInk();
    if (!on) { c.background.strokeColor = CYColorHairline(); c.background.strokeWidth = 1; }
    c.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *in) {
        NSMutableDictionary *a = [in mutableCopy];
        a[NSFontAttributeName] = CYFontText(14, UIFontWeightMedium);
        return a;
    };
    __weak typeof(self) weakSelf = self;
    UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *_) {
        CYHaptic();
        [weakSelf selectFilter:key];
    }]];
    if (on) b.accessibilityTraits |= UIAccessibilityTraitSelected;
    c.titleLineBreakMode = NSLineBreakByClipping;
    b.configuration = c;
    [b setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [b setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [b.heightAnchor constraintEqualToConstant:36].active = YES;
    return b;
}

// Re-queue applied tweaks so they can be applied again without a respring.
- (void)updateReapplyButton
{
    if (settings_has_reappliable_tweaks()) {
        if (self.navigationItem.rightBarButtonItem) return;
        UIBarButtonItem *item = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.clockwise"]
                                                                 style:UIBarButtonItemStylePlain target:self action:@selector(reapply)];
        item.accessibilityLabel = @"Re-apply tweaks";
        self.navigationItem.rightBarButtonItem = item;
    } else {
        self.navigationItem.rightBarButtonItem = nil;
    }
}

- (void)reapply
{
    CYHaptic();
    settings_requeue_applied_tweaks_for_reapply();
    [self updateReapplyButton];
}

#pragma mark - Grid

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s { return self.shown.count; }

- (UICollectionReusableView *)collectionView:(UICollectionView *)cv viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)ip
{
    UICollectionReusableView *h = [cv dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:@"chips" forIndexPath:ip];
    if (self.chips.superview != h) {
        [self.chips removeFromSuperview];
        CYPin(self.chips, h, UIEdgeInsetsMake(kCYSpace, 0, 0, 0));
    }
    return h;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip
{
    CYPackageCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"pkg" forIndexPath:ip];
    [cell.card removeFromSuperview];
    Package *p = self.shown[ip.item];
    BOOL blocked = p.isInstallDisabled && !p.isInstalled;

    UILabel *name = CYLabel(p.name, CYFontTitle(16), blocked ? CYColorInkSecondary() : CYColorInk(), 2);
    UILabel *sub = CYLabel(CYPackageSubtitle(p), CYFontText(13.5, UIFontWeightRegular), CYColorInkSecondary(), 2);
    UIStackView *texts = CYVStack(3, @[ name, sub ]);
    [texts setContentHuggingPriority:1 forAxis:UILayoutConstraintAxisHorizontal];
    [name setContentHuggingPriority:1 forAxis:UILayoutConstraintAxisHorizontal];
    [sub setContentHuggingPriority:1 forAxis:UILayoutConstraintAxisHorizontal];

    UIColor *stateColor = nil;
    NSString *state = CYPackageStateText(p, &stateColor);
    if (state) {
        UIView *dot = [UIView new];
        dot.backgroundColor = stateColor;
        dot.layer.cornerRadius = 3;
        CYFixedSize(dot, 6, 6);
        UIStackView *line = CYHStack(6, @[ dot, CYEyebrow(state, stateColor), CYSpacer() ]);
        [texts setCustomSpacing:7 afterView:sub];
        [texts addArrangedSubview:line];
    }

    UIStackView *row = CYHStack(14, @[ CYIconTile(p.symbolName, CYPackageColor(p), 46), texts ]);
    __weak typeof(self) weakSelf = self;
    UIButton *quick = CYPackageQuickButton(p, self, ^{ CYOpenPackage(weakSelf, p); });
    [row addArrangedSubview:quick ?: CYSymbolView(@"chevron.forward", 12, CYColorInkTertiary())];

    CYCardView *card = [CYCardView cardWithContent:row padding:14];
    if ([[PackageQueue sharedQueue] intentForPackage:p] != PackageQueueIntentNone)
        card.strokeColor = [stateColor colorWithAlphaComponent:0.45];
    [card.heightAnchor constraintGreaterThanOrEqualToConstant:84].active = YES;
    cell.card = card;
    CYPin(card, cell.contentView, UIEdgeInsetsZero);
    return cell;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip
{
    [cv deselectItemAtIndexPath:ip animated:NO];
    if (ip.item < (NSInteger)self.shown.count) CYOpenPackage(self, self.shown[ip.item]);
}

- (UIContextMenuConfiguration *)collectionView:(UICollectionView *)cv contextMenuConfigurationForItemsAtIndexPaths:(NSArray<NSIndexPath *> *)ips point:(CGPoint)pt
{
    if (ips.count != 1 || ips[0].item >= (NSInteger)self.shown.count) return nil;
    Package *p = self.shown[ips[0].item];
    __weak typeof(self) weakSelf = self;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray *_) {
        return CYPackageMenu(p, weakSelf, ^{ CYOpenPackage(weakSelf, p); });
    }];
}

@end
