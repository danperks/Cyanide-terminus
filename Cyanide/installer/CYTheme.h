//
//  CYTheme.h
//  Cyanide
//
//  Shared design tokens and building blocks for the app's own screens.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// Metrics
extern const CGFloat kCYGutter;        // screen edge to content
extern const CGFloat kCYRadiusCard;
extern const CGFloat kCYRadiusInner;
extern const CGFloat kCYGap;           // between neighbouring cards
extern const CGFloat kCYCardPadding;   // inside a card
extern const CGFloat kCYSpaceTight;    // between a control and its label
extern const CGFloat kCYSpace;         // between neighbouring controls
extern const CGFloat kCYSectionGap;    // between groups of controls
extern const CGFloat kCYControlHeight; // text fields and compact controls

// Palette. Every colour adapts to light and dark appearance.
UIColor *CYColorCanvas(void);
UIColor *CYColorSurface(void);
UIColor *CYColorSurfaceRaised(void);
UIColor *CYColorHairline(void);
UIColor *CYColorInk(void);
UIColor *CYColorInkSecondary(void);
UIColor *CYColorInkTertiary(void);
UIColor *CYColorAccent(void);
UIColor *CYColorOnAccent(void);
UIColor *CYColorPositive(void);
UIColor *CYColorWarning(void);
UIColor *CYColorDanger(void);
UIColor *CYColorInfo(void);
UIColor *CYColorViolet(void);
UIColor *CYColorInverse(void);         // high-contrast fill (ink in light, paper in dark)
UIColor *CYColorOnInverse(void);
UIColor *CYColorHex(uint32_t rgb);
UIColor *CYColorDynamic(uint32_t light, uint32_t dark);
UIColor *CYColorWash(UIColor *color);  // faint tinted fill
UIColor *CYColorPalette(NSUInteger index);         // one of the ten categorical colours
UIColor *CYColorForKey(NSString *_Nullable key);   // stable palette colour for a name

// Type, scaled with Dynamic Type.
UIFont *CYFontDisplay(CGFloat size);
UIFont *CYFontTitle(CGFloat size);
UIFont *CYFontText(CGFloat size, UIFontWeight weight);
UIFont *CYFontMono(CGFloat size, UIFontWeight weight);

UIImage *_Nullable CYSymbol(NSString *name, CGFloat size, UIFontWeight weight);
UIImageView *CYSymbolView(NSString *name, CGFloat size, UIColor *_Nullable color);

// Building blocks
UILabel *CYLabel(NSString *_Nullable text, UIFont *font, UIColor *color, NSInteger lines);
UILabel *CYEyebrow(NSString *_Nullable text, UIColor *_Nullable color);   // small tracked mono label
void CYSetEyebrowText(UILabel *eyebrow, NSString *_Nullable text);
UIStackView *CYVStack(CGFloat spacing, NSArray<UIView *> *_Nullable views);
UIStackView *CYHStack(CGFloat spacing, NSArray<UIView *> *_Nullable views);
void CYPin(UIView *child, UIView *parent, UIEdgeInsets insets);
// Pins `child` inside a vertical scroll view at the scroll view's width.
void CYPinInScroll(UIView *child, UIScrollView *scroll, UIEdgeInsets insets);
UIView *CYPadded(UIView *child, UIEdgeInsets insets);
UIView *CYSpacer(void);
UIView *CYDivider(void);
void CYFixedSize(UIView *view, CGFloat w, CGFloat h);

UIView *CYIconTile(NSString *symbol, UIColor *color, CGFloat size);
UIView *CYPill(NSString *text, UIColor *color, NSString *_Nullable symbol);
UIView *CYPillAccessory(NSString *text, UIColor *color);   // frame-sized, for accessoryView
UIView *CYCallout(NSString *symbol, NSString *_Nullable title, NSString *body, UIColor *color);
UIView *CYSectionTitle(NSString *title, NSString *_Nullable trailing);

typedef NS_ENUM(NSInteger, CYButtonKind) {
    CYButtonKindPrimary,
    CYButtonKindSecondary,
    CYButtonKindDestructive,
    CYButtonKindQuiet,
};
UIButtonConfiguration *CYButtonConfiguration(NSString *_Nullable title, NSString *_Nullable symbol, CYButtonKind kind);
UIButton *CYButton(NSString *_Nullable title, NSString *_Nullable symbol, CYButtonKind kind, void (^_Nullable action)(void));
// A compact button for rows that hold several side by side.
UIButton *CYCompactButton(NSString *title, CYButtonKind kind, id target, SEL action);
UIButton *CYRoundButton(NSString *symbol, UIColor *color, NSString *accessibilityLabel, void (^action)(void));

// Native controls in the theme's colours and type.
UITextField *CYTextField(NSString *_Nullable placeholder);
void CYStyleSegmentedControl(UISegmentedControl *control);

// A surface with a hairline that follows the appearance.
@interface CYCardView : UIView
+ (instancetype)card;
+ (instancetype)cardWithContent:(UIView *)content padding:(CGFloat)padding;
@property (nonatomic, strong, nullable) UIColor *strokeColor;
@end

// A tappable card that sinks slightly under the finger.
@interface CYPressable : UIControl
+ (instancetype)pressableWithContent:(UIView *)content padding:(CGFloat)padding action:(void (^)(void))action;
@property (nonatomic, copy, nullable) void (^action)(void);
@property (nonatomic, strong, nullable) UIColor *strokeColor;
@property (nonatomic, assign) BOOL chromeless;   // no fill or stroke
@end

// Always-dark panel with a slow-drifting glow and contour rings.
@interface CYHeroView : UIView
@property (nonatomic, strong) UIColor *glowColor;
@property (nonatomic, assign) CGPoint focus;     // unit point the rings centre on
@end

// Empty, loading and error placeholder.
@interface CYStateView : UIView
+ (instancetype)stateWithSymbol:(nullable NSString *)symbol title:(NSString *)title message:(nullable NSString *)message;
+ (instancetype)loadingWithTitle:(NSString *)title;
+ (instancetype)errorWithTitle:(NSString *)title message:(nullable NSString *)message;
@property (nonatomic, strong) UIColor *tone;
@property (nonatomic, assign) CGFloat topClearance;   // room kept free for content above
- (void)setActionTitle:(NSString *)title symbol:(nullable NSString *)symbol action:(void (^)(void))action;
@end

// Motion
void CYAnimate(NSTimeInterval duration, void (^changes)(void));
void CYReveal(NSArray<UIView *> *views);
void CYCrossfade(UIView *view, void (^changes)(void));
void CYHaptic(void);

// Tables
void CYStyleTable(UITableView *table);
// Fixes the inset of an inset-grouped table's cards, measured from its safe area.
void CYSetTableMargins(UITableView *table, CGFloat leading, CGFloat trailing);
// kCYGutter on each side, growing on wide screens to keep a readable column.
void CYFitTableColumn(UITableView *table);
void CYStyleCell(UITableViewCell *cell);
void CYStyleListContent(UIListContentConfiguration *config);
// Sizes a self-sizing view for tableHeaderView / tableFooterView.
void CYFitTableEdgeView(UITableView *table, UIView *_Nullable view, BOOL header);

// Adaptive layout
// YES when the view has room for two panes side by side.
BOOL CYIsWide(UIView *view);
// The fold, in the view's coordinates, when one crosses it vertically.
// CGRectNull when there is none. `activeOnly` limits it to a bent hinge.
CGRect CYFoldRect(UIView *view, BOOL activeOnly);
// Two panes inside `area` (view coordinates), split at the fold when present.
void CYPaneRects(UIView *view, CGRect area, CGFloat gap, CGFloat leadingFraction, CGRect *leading, CGRect *trailing);
// Calls back whenever the hinge opens, bends or closes.
void CYObserveHinge(UIView *view, void (^changed)(void));

NS_ASSUME_NONNULL_END
