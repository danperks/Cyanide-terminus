//
//  LayoutEditorViewController.m
//  Cyanide
//

#import "LayoutEditorViewController.h"
#import "tweaks/layout_editor.h"
#import "installer/MainTabBarController.h"
#import "installer/CYTheme.h"
#import "Localization/CyanideLanguage.h"

#pragma mark - Preview geometry

// Virtual screen sizes in points: a 9:19.5 phone and the iPhone Duo's inner
// screen held open.
static const CGSize kFoldedSize = { 390, 845 };
static const CGSize kDuoFoldedSize = { 466, 678 };
static const CGSize kUnfoldedSize = { 951, 669 };
static const CGFloat kStockIcon = 60;

// Shrinks both margins together when they leave less than `minimum`.
static void LEFitMargins(CGFloat length, CGFloat minimum, CGFloat *lead, CGFloat *trail)
{
    CGFloat budget = MAX(length - minimum, 0);
    CGFloat used = *lead + *trail;
    if (used > budget && used > 0) {
        *lead *= budget / used;
        *trail *= budget / used;
    }
}

// Centre of slot `index` of `count`, with the outer slots flush to the edges.
static CGFloat LESlotCenter(CGFloat start, CGFloat length, NSInteger index, NSInteger count)
{
    if (count <= 1) return start + length / 2;
    CGFloat travel = MAX(length - kStockIcon, 0);
    return start + (length - travel) / 2 + travel * index / (count - 1);
}

// The preview is a dark screen in both appearances, so it takes the dark
// variant of each theme colour.
static UIColor *LETone(UIColor *color)
{
    return [color resolvedColorWithTraitCollection:
            [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]];
}

static UIColor *LEMix(UIColor *a, UIColor *b, CGFloat t)
{
    CGFloat ar = 0, ag = 0, ab = 0, br = 0, bg = 0, bb = 0;
    [a getRed:&ar green:&ag blue:&ab alpha:NULL];
    [b getRed:&br green:&bg blue:&bb alpha:NULL];
    return [UIColor colorWithRed:ar + (br - ar) * t green:ag + (bg - ag) * t blue:ab + (bb - ab) * t alpha:1];
}

// Ink on the preview's dark screen.
static UIColor *LEInk(CGFloat alpha) { return [LETone(CYColorInk()) colorWithAlphaComponent:alpha]; }

static void LEFillRounded(CGRect r, CGFloat radius, UIColor *color)
{
    [color setFill];
    [[UIBezierPath bezierPathWithRoundedRect:r cornerRadius:radius] fill];
}

static void LEDrawIcon(CGPoint c, CGFloat side, UIColor *color)
{
    LEFillRounded(CGRectMake(c.x - side / 2, c.y - side / 2, side, side), side * 0.225, color);
}

// SpringBoard's stock badge: 26 pt with a 16 pt font, overhanging the icon's
// top right corner by 11 pt. The text keeps a fixed 12 pt of padding.
static void LEDrawBadge(CGPoint c, CGFloat side, CGFloat k, NSString *text)
{
    NSDictionary *attrs = @{ NSFontAttributeName: [UIFont systemFontOfSize:16 * k],
                             NSForegroundColorAttributeName: UIColor.whiteColor };
    CGSize t = [text sizeWithAttributes:attrs];
    CGFloat h = 26 * k, w = MAX(h, t.width + 12), over = 11 * k;
    CGRect r = CGRectMake(c.x + side / 2 + over - w, c.y - side / 2 - over, w, h);
    LEFillRounded(r, h / 2, [UIColor colorWithRed:1 green:0.23 blue:0.19 alpha:1]);
    [text drawAtPoint:CGPointMake(CGRectGetMidX(r) - t.width / 2, CGRectGetMidY(r) - t.height / 2)
       withAttributes:attrs];
}

static LayoutBBRect LEBBRect(CGRect r)
{
    return (LayoutBBRect){ r.origin.x, r.origin.y, r.size.width, r.size.height };
}

static CGRect LECGRect(LayoutBBRect r)
{
    return CGRectMake(r.x, r.y, r.width, r.height);
}

// One line, shrunk to fit the way the injected label does.
static void LEDrawBanner(NSString *text, CGRect r, CGFloat size)
{
    UIFont *font = [UIFont systemFontOfSize:size weight:kLayoutBBBannerWeight];
    CGFloat width = [text sizeWithAttributes:@{ NSFontAttributeName: font }].width;
    if (width > r.size.width)
        font = [font fontWithSize:size * MAX(r.size.width / width, 0.6)];
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    style.alignment = NSTextAlignmentLeft;
    NSShadow *shadow = [NSShadow new];
    shadow.shadowColor = [UIColor colorWithWhite:0 alpha:0.35];
    shadow.shadowOffset = CGSizeMake(0, 1);
    r.origin.y += (r.size.height - font.lineHeight) / 2;
    r.size.height = ceil(font.lineHeight);
    [text drawInRect:r withAttributes:@{
        NSFontAttributeName: font, NSForegroundColorAttributeName: UIColor.whiteColor,
        NSParagraphStyleAttributeName: style, NSShadowAttributeName: shadow }];
}

static void LEGradient(CGContextRef ctx, NSArray<UIColor *> *colors, CGPoint from, CGPoint to)
{
    NSMutableArray *cg = [NSMutableArray array];
    for (UIColor *c in colors) [cg addObject:(__bridge id)c.CGColor];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGGradientRef g = CGGradientCreateWithColors(space, (__bridge CFArrayRef)cg, NULL);
    CGContextDrawLinearGradient(ctx, g, from, to,
                                kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(g);
    CGColorSpaceRelease(space);
}

static void LEBlob(CGContextRef ctx, CGPoint c, CGFloat radius, CGFloat softness, UIColor *color)
{
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    NSArray *cg = @[ (__bridge id)color.CGColor, (__bridge id)color.CGColor,
                     (__bridge id)[color colorWithAlphaComponent:0].CGColor ];
    CGFloat outer = radius + softness;
    CGFloat stops[] = { 0, MAX(radius - softness, 0) / outer, 1 };
    CGGradientRef g = CGGradientCreateWithColors(space, (__bridge CFArrayRef)cg, stops);
    CGContextDrawRadialGradient(ctx, g, c, 0, c, outer, 0);
    CGGradientRelease(g);
    CGColorSpaceRelease(space);
}

// Something for the glass styles to blur. `softness` widens the edges.
static void LEDrawWallpaper(CGContextRef ctx, CGSize s, CGFloat softness)
{
    UIColor *base = LETone(CYColorCanvas()), *accent = LETone(CYColorAccent());
    UIColor *info = LETone(CYColorInfo()), *violet = LETone(CYColorViolet());
    LEGradient(ctx, @[ LEMix(base, info, 0.25), LEMix(base, violet, 0.28) ],
               CGPointZero, CGPointMake(s.width, s.height));
    CGFloat u = MIN(s.width, s.height);
    LEBlob(ctx, CGPointMake(s.width * 0.30, s.height * 0.28), u * 0.26, softness, LEMix(base, accent, 0.6));
    LEBlob(ctx, CGPointMake(s.width * 0.72, s.height * 0.55), u * 0.28, softness, LEMix(base, info, 0.75));
    LEBlob(ctx, CGPointMake(s.width * 0.45, s.height * 0.85), u * 0.24, softness, LEMix(base, violet, 0.7));
}

static void LEDrawGlass(CGContextRef ctx, CGSize screen, CGRect box, CGFloat radius, LayoutBoxStyle style, CGFloat alpha)
{
    BOOL liquid = style == LayoutBoxLiquid;
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:box cornerRadius:radius];
    CGContextSaveGState(ctx);
    CGContextSetAlpha(ctx, alpha);
    CGContextBeginTransparencyLayer(ctx, NULL);
    CGContextSaveGState(ctx);
    [path addClip];
    if (liquid) {
        // A slight magnification stands in for refraction.
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx, CGRectGetMidX(box), CGRectGetMidY(box));
        CGContextScaleCTM(ctx, 1.12, 1.12);
        CGContextTranslateCTM(ctx, -CGRectGetMidX(box), -CGRectGetMidY(box));
        LEDrawWallpaper(ctx, screen, 30);
        CGContextRestoreGState(ctx);
        LEGradient(ctx, @[ [UIColor colorWithWhite:1 alpha:0.30], [UIColor colorWithWhite:1 alpha:0.06],
                           [UIColor colorWithWhite:1 alpha:0.16] ],
                   box.origin, CGPointMake(CGRectGetMaxX(box), CGRectGetMaxY(box)));
    } else {
        LEDrawWallpaper(ctx, screen, 140);
        [LEInk(0.62) setFill];
        UIRectFillUsingBlendMode(box, kCGBlendModeNormal);
    }
    // Inner half of a stroke along the edge.
    CGContextAddPath(ctx, path.CGPath);
    CGContextSetLineWidth(ctx, liquid ? 10 : 3);
    CGContextReplacePathWithStrokedPath(ctx);
    CGContextClip(ctx);
    LEGradient(ctx, liquid ? @[ [UIColor colorWithWhite:1 alpha:0.95], [UIColor colorWithWhite:1 alpha:0.15],
                                [UIColor colorWithWhite:1 alpha:0.7] ]
                           : @[ [UIColor colorWithWhite:1 alpha:0.5], [UIColor colorWithWhite:1 alpha:0.3] ],
               box.origin, CGPointMake(CGRectGetMaxX(box), CGRectGetMaxY(box)));
    CGContextRestoreGState(ctx);
    CGContextEndTransparencyLayer(ctx);
    CGContextRestoreGState(ctx);
}

@interface LEPreviewView : UIView
@property (nonatomic, assign) LayoutEditorConfig config;
@property (nonatomic, copy) NSString *bannerText;
@property (nonatomic, assign) BOOL unfolded;
@property (nonatomic, assign) BOOL duo;   // side Dock
@end

@implementation LEPreviewView

- (instancetype)initWithFrame:(CGRect)frame
{
    if ((self = [super initWithFrame:frame])) {
        self.opaque = NO;
        self.contentMode = UIViewContentModeRedraw;
        [self registerForTraitChanges:@[ UITraitUserInterfaceStyle.class ] withHandler:^(LEPreviewView *v, UITraitCollection *_) {
            [v setNeedsDisplay];   // the bezel follows the appearance
        }];
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitImage;
    }
    return self;
}

- (void)setConfig:(LayoutEditorConfig)config
{
    _config = config;
    [self refresh];
}

- (void)setUnfolded:(BOOL)unfolded
{
    _unfolded = unfolded;
    [self refresh];
}

- (void)setBannerText:(NSString *)bannerText
{
    _bannerText = [bannerText copy];
    [self refresh];
}

- (void)refresh
{
    NSString *banner = _config.banner && _bannerText.length
        ? [NSString stringWithFormat:@", banner “%@”", _bannerText] : @"";
    self.accessibilityLabel = [NSString stringWithFormat:@"%@ layout preview, %d columns, %d rows, %d Dock icons, badges at %d%%%@%@",
                               _unfolded ? @"Unfolded" : @"Folded",
                               _config.value[LayoutEditorCols], _config.value[LayoutEditorRows],
                               _config.value[LayoutEditorDockIcons],
                               layout_editor_badge_scale(_config), banner,
                               _config.box ? [NSString stringWithFormat:@", background box, %s",
                                              layout_editor_box_style_title(_config.boxStyle)] : @""];
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect
{
    CGSize screen = _unfolded ? kUnfoldedSize : _duo ? kDuoFoldedSize : kFoldedSize;
    CGRect area = CGRectInset(self.bounds, kCYSpaceTight, kCYSpaceTight);
    if (area.size.width <= 0 || area.size.height <= 0) return;
    CGFloat k = MIN(area.size.width / screen.width, area.size.height / screen.height);

    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, CGRectGetMidX(area) - screen.width * k / 2,
                          CGRectGetMidY(area) - screen.height * k / 2);
    CGContextScaleCTM(ctx, k, k);

    CGRect frame = CGRectMake(0, 0, screen.width, screen.height);
    UIBezierPath *bezel = [UIBezierPath bezierPathWithRoundedRect:frame cornerRadius:48];
    [LETone(CYColorSurfaceRaised()) setFill];
    [bezel fill];
    CGContextSaveGState(ctx);
    [bezel addClip];
    BOOL glass = _config.box && _config.boxStyle != LayoutBoxFixed;
    if (glass) LEDrawWallpaper(ctx, screen, 12);

    const int *v = _config.value;
    int cols = v[LayoutEditorCols], rows = v[LayoutEditorRows], dock = v[LayoutEditorDockIcons];
    CGFloat side = _unfolded ? 70 : 27;
    CGFloat left = side + v[LayoutEditorLeft], right = side + v[LayoutEditorRight];
    CGFloat top = (_unfolded ? 50 : 70) + v[LayoutEditorTop];
    CGFloat bottom = 140 + v[LayoutEditorBottom];
    if (_duo) {
        left = (_unfolded ? 520 : 27) + v[LayoutEditorLeft];
        right = 115 + v[LayoutEditorRight];
        top = 54 + v[LayoutEditorTop];
        bottom = 70 + v[LayoutEditorBottom];
    }
    LEFitMargins(screen.width, kStockIcon, &left, &right);
    LEFitMargins(screen.height, kStockIcon, &top, &bottom);
    CGRect grid = CGRectMake(left, top, screen.width - left - right, screen.height - top - bottom);

    // Outline of the area the margins leave for the grid.
    UIBezierPath *outline = [UIBezierPath bezierPathWithRect:grid];
    CGFloat dash[] = { 10, 10 };
    [outline setLineDash:dash count:2 phase:0];
    outline.lineWidth = 2;
    [[LETone(CYColorAccent()) colorWithAlphaComponent:0.4] setStroke];
    [outline stroke];

    CGFloat icon = kStockIcon * v[LayoutEditorHomeScale] / 100.0;
    CGFloat gridH = MAX(grid.size.height - 16, kStockIcon);

    // Behind the icons, with the geometry used on the Home Screen.
    if (_config.box) {
        CGFloat x0 = LESlotCenter(grid.origin.x, grid.size.width, 0, cols) - icon / 2;
        CGFloat x1 = LESlotCenter(grid.origin.x, grid.size.width, cols - 1, cols) + icon / 2;
        CGFloat y0 = LESlotCenter(grid.origin.y, gridH, 0, rows) - icon / 2;
        CGFloat y1 = LESlotCenter(grid.origin.y, gridH, rows - 1, rows) + icon / 2 +
                     (_config.hideLabels ? 0 : kLayoutBBLabelRoom);
        LayoutBBRect box = layout_bb_box_rect((LayoutBBRect){ x0, y0, x1 - x0, y1 - y0 }, v[LayoutEditorBoxPadding]);
        box = layout_bb_fit_box(box, LEBBRect(frame), true);
        CGFloat radius = layout_bb_radius(box, v[LayoutEditorBoxRadius]), alpha = v[LayoutEditorBoxOpacity] / 100.0;
        if (glass) LEDrawGlass(ctx, screen, LECGRect(box), radius, _config.boxStyle, alpha);
        else LEFillRounded(LECGRect(box), radius, [UIColor colorWithWhite:kLayoutBBBoxWhite alpha:alpha]);
    }
    if (_config.banner && _bannerText.length) {
        CGFloat size = v[LayoutEditorBannerFontSize];
        LEDrawBanner(_bannerText, LECGRect(layout_bb_banner_rect(LEBBRect(grid), screen.height,
                                                                 v[LayoutEditorBannerTop], size)), size);
    }

    // One sample widget, shown once a widget setting is in use.
    int wc = 0, wr = 0;
    if (_config.widgetSize != LayoutWidgetKeep || v[LayoutEditorWidgetScale] != 100) {
        wc = _config.widgetSize == LayoutWidgetSmall ? 2 : 4;
        wr = _config.widgetSize == LayoutWidgetLarge ? 4 : 2;
        wc = MIN(wc, cols);
        wr = MIN(wr, rows);
        CGPoint a = CGPointMake(LESlotCenter(grid.origin.x, grid.size.width, 0, cols),
                                LESlotCenter(grid.origin.y, gridH, 0, rows));
        CGPoint z = CGPointMake(LESlotCenter(grid.origin.x, grid.size.width, wc - 1, cols),
                                LESlotCenter(grid.origin.y, gridH, wr - 1, rows));
        CGFloat k2 = v[LayoutEditorWidgetScale] / 100.0;
        CGFloat ww = (z.x - a.x + kStockIcon) * k2, wh = (z.y - a.y + kStockIcon) * k2;
        CGRect box = CGRectMake((a.x + z.x - ww) / 2, (a.y + z.y - wh) / 2, ww, wh);
        LEFillRounded(box, 26 * k2, LETone(CYColorWarning()));
        LEFillRounded(CGRectMake(box.origin.x + 18 * k2, box.origin.y + 20 * k2, ww * 0.45, 14 * k2), 7 * k2,
                      LEInk(0.8));
        LEFillRounded(CGRectMake(box.origin.x + 18 * k2, box.origin.y + 46 * k2, ww * 0.3, 10 * k2), 5 * k2,
                      LEInk(0.5));
    }

    // A few sample badges, drawn after the icons so neighbours don't cover them.
    CGFloat badge = layout_editor_badge_scale(_config) / 100.0;
    static const int kBadgeSlots[] = { 1, 6, 8 };
    NSArray<NSString *> *badgeTexts = @[ @"3", @"12", @"1" ];
    CGPoint badgeAt[3];
    int shown = 0, badges = 0;

    for (int r = 0; r < rows; r++) {
        for (int c = 0; c < cols; c++) {
            if (r < wr && c < wc) continue;
            CGPoint p = CGPointMake(LESlotCenter(grid.origin.x, grid.size.width, c, cols),
                                    LESlotCenter(grid.origin.y, gridH, r, rows));
            // A stride of 3 keeps neighbours apart in the ten-colour palette.
            LEDrawIcon(p, icon, LETone(CYColorPalette((r * cols + c) * 3 + 1)));
            if (!_config.hideLabels) {
                CGFloat w = MIN(icon * 0.8, 48);
                LEFillRounded(CGRectMake(p.x - w / 2, p.y + icon / 2 + 7, w, 8), 4,
                              LEInk(0.7));
            }
            if (badges < 3 && shown == kBadgeSlots[badges]) badgeAt[badges++] = p;
            shown++;
        }
    }
    for (int i = 0; i < badges; i++) LEDrawBadge(badgeAt[i], icon, badge, badgeTexts[i]);

    if (_duo) {
        // Same arithmetic as apply_dock in layout_screens.m.
        CGFloat length = screen.height, extent = dock * 64 + 8;
        CGFloat lead = v[LayoutEditorDockLeft], trail = v[LayoutEditorDockRight];
        LEFitMargins(length, MIN(extent, length) * 0.5, &lead, &trail);
        CGFloat k2 = MIN(MAX(v[LayoutEditorDockScale] / 100.0, 0.5), 1.5);
        CGFloat room = length - lead - trail;
        if (extent * k2 > room) k2 = MAX(room / extent, 0.5);
        CGFloat limit = MAX((length - extent * k2) / 2, 0);
        CGFloat cy = length / 2 + MIN(MAX((lead - trail) / 2, -limit), limit);
        CGFloat cx = screen.width - 48;
        LEFillRounded(CGRectMake(cx - 36 * k2, cy - extent * k2 / 2, 72 * k2, extent * k2), 28 * k2,
                      LEInk(0.18));
        for (int i = 0; i < dock; i++)
            LEDrawIcon(CGPointMake(cx, cy + (i - (dock - 1) / 2.0) * 64 * k2), 48 * k2,
                       LEInk(0.9));
        if (dock > 1) LEDrawBadge(CGPointMake(cx, cy + (1 - (dock - 1) / 2.0) * 64 * k2), 48 * k2, badge, @"5");
    } else {
        CGFloat dockWidth = _unfolded ? MIN(screen.width - 24, 560) : screen.width - 24;
        CGRect platter = CGRectMake((screen.width - dockWidth) / 2, screen.height - 112, dockWidth, 96);
        LEFillRounded(platter, 32, LEInk(0.18));
        CGFloat dockLeft = 16 + v[LayoutEditorDockLeft], dockRight = 16 + v[LayoutEditorDockRight];
        LEFitMargins(dockWidth, kStockIcon, &dockLeft, &dockRight);
        CGFloat dockIcon = kStockIcon * v[LayoutEditorDockScale] / 100.0;
        CGPoint dockBadge = CGPointZero;
        for (int i = 0; i < dock; i++) {
            CGPoint p = CGPointMake(LESlotCenter(platter.origin.x + dockLeft, dockWidth - dockLeft - dockRight, i, dock),
                                    CGRectGetMidY(platter) - (_config.dockLabels ? 6 : 0));
            if (i == 1) dockBadge = p;
            LEDrawIcon(p, dockIcon, LEInk(0.9));
            if (_config.dockLabels) {
                CGFloat w = MIN(dockIcon * 0.8, 48);
                LEFillRounded(CGRectMake(p.x - w / 2, p.y + dockIcon / 2 + 5, w, 7), 3.5,
                              LEInk(0.7));
            }
        }
        if (dock > 1) LEDrawBadge(dockBadge, dockIcon, badge, @"5");
    }

    CGContextRestoreGState(ctx);
    [[CYColorInkTertiary() resolvedColorWithTraitCollection:self.traitCollection] setStroke];
    bezel.lineWidth = 2 / k;
    [bezel stroke];
    CGContextRestoreGState(ctx);
}

@end

#pragma mark - Editor

typedef NS_ENUM(NSInteger, LEToggle) {
    LETogglePerScreen, LEToggleHideLabels, LEToggleDockLabels,
    LEToggleLandscape, LEToggleArrange, LEToggleAutoDock,
    LEToggleBanner, LEToggleBox, LEToggleBadgeSync, LEToggleCount,
};

static bool *LEToggleValue(LayoutEditorConfig *c, NSInteger t)
{
    switch ((LEToggle)t) {
        case LEToggleHideLabels: return &c->hideLabels;
        case LEToggleDockLabels: return &c->dockLabels;
        case LEToggleLandscape:  return &c->landscape;
        case LEToggleArrange:    return &c->arrangePages;
        case LEToggleAutoDock:   return &c->autoDock;
        case LEToggleBanner:     return &c->banner;
        case LEToggleBox:        return &c->box;
        case LEToggleBadgeSync:  return &c->badgeSync;
        default: return NULL;
    }
}

// Copies the values that can differ per screen.
static void LECopyScreen(LayoutEditorConfig *to, const LayoutEditorConfig *from)
{
    for (int f = 0; f < LayoutEditorFieldCount; f++)
        if (layout_editor_field_per_screen(f)) to->value[f] = from->value[f];
}

@interface LayoutEditorViewController () <UITextFieldDelegate> {
    LayoutEditorConfig _config;   // what the controls show
    LayoutEditorConfig _shared;
    LayoutEditorConfig _screens[LayoutPostureCount];
    BOOL _perScreen, _duo;
    LayoutPosture _posture;
    UISlider *_sliders[LayoutEditorFieldCount];
    UIStepper *_steppers[LayoutEditorFieldCount];
    UILabel *_values[LayoutEditorFieldCount];
    UIView *_rows[LayoutEditorFieldCount];
    UISwitch *_toggles[LEToggleCount];
}
@property (nonatomic, copy) NSString *(^onApply)(UIViewController *);
@property (nonatomic, strong) UIView *previewPane;
@property (nonatomic, strong) LEPreviewView *preview;
@property (nonatomic, strong) UISegmentedControl *shape;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIView *actionBar;
@property (nonatomic, strong) UILabel *status;
@property (nonatomic, strong) UITextField *dockApp;
@property (nonatomic, strong) UIView *dockAppRow;
@property (nonatomic, strong) UITextField *bannerField;
@property (nonatomic, strong) UIView *bannerRow;
@property (nonatomic, strong) UILabel *bannerNote;
@property (nonatomic, strong) UILabel *boxNote;
@property (nonatomic, strong) UISegmentedControl *boxStyle;
@property (nonatomic, strong) UIView *boxStyleRow;
@property (nonatomic, strong) UILabel *boxStyleNote;
@property (nonatomic, strong) UILabel *badgeNote;
@property (nonatomic, strong) UISegmentedControl *widgetSize;
@property (nonatomic, strong) UILabel *modeNote;
@property (nonatomic, strong) UILabel *screenNote;
@property (nonatomic, strong) NSMutableArray<UILabel *> *screenHeaders;
@property (nonatomic, strong) NSMutableArray<NSString *> *screenTitles;
@end

@implementation LayoutEditorViewController

- (instancetype)initWithApplyHandler:(NSString *(^)(UIViewController *))onApply
{
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _onApply = [onApply copy];
        _shared = layout_editor_load();
        _screens[LayoutPostureFolded] = layout_editor_load_screen(LayoutPostureFolded);
        _screens[LayoutPostureUnfolded] = layout_editor_load_screen(LayoutPostureUnfolded);
        _perScreen = layout_editor_per_screen();
        _duo = layout_screens_device_is_foldable();
        _config = _shared;
        self.title = @"Edit Layout";
        self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    }
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = CYColorCanvas();
    self.view.tintColor = CYColorAccent();

    self.previewPane = [UIView new];
    [self.view addSubview:self.previewPane];
    self.preview = [[LEPreviewView alloc] initWithFrame:CGRectZero];
    self.preview.duo = _duo;
    [self.previewPane addSubview:self.preview];
    self.shape = [[UISegmentedControl alloc] initWithItems:@[ @"Folded", @"Unfolded" ]];
    CYStyleSegmentedControl(self.shape);
    [self.shape addTarget:self action:@selector(shapeChanged) forControlEvents:UIControlEventValueChanged];
    [self.previewPane addSubview:self.shape];

    // Start on the screen in use. UIScreen.mainScreen stays on the outer one.
    CGSize size = UIScreen.mainScreen.bounds.size;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] ||
            scene.activationState != UISceneActivationStateForegroundActive) continue;
        size = ((UIWindowScene *)scene).screen.bounds.size;
    }
    if (_duo && MIN(size.width, size.height) >= 600) _posture = LayoutPostureUnfolded;
    self.shape.selectedSegmentIndex = _posture;
    self.preview.unfolded = _posture == LayoutPostureUnfolded;
    if (_perScreen) LECopyScreen(&_config, &_screens[_posture]);

    self.scroll = [UIScrollView new];
    self.scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.scroll.delaysContentTouches = NO;
    self.scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [self.view addSubview:self.scroll];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboardChanged:)
                                               name:UIKeyboardWillChangeFrameNotification object:nil];
    [self buildControls];
    [self buildActionBar];
    [self syncControls];
}

- (void)keyboardChanged:(NSNotification *)note
{
    CGRect kb = [self.view convertRect:[note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue] fromView:nil];
    CGRect overlap = CGRectIntersection(kb, self.scroll.frame);
    CGFloat inset = CGRectIsNull(overlap) ? 0 : overlap.size.height;
    self.scroll.contentInset = UIEdgeInsetsMake(0, 0, inset, 0);
    UITextField *field = self.bannerField.isFirstResponder ? self.bannerField : self.dockApp;
    if (inset > 0 && field.isFirstResponder)
        [self.scroll scrollRectToVisible:CGRectInset([field convertRect:field.bounds toView:self.scroll], 0, -kCYCardPadding)
                                animated:YES];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    [self suppressQueueBar:YES];   // it would cover the action bar
}

- (void)viewWillDisappear:(BOOL)animated
{
    [super viewWillDisappear:animated];
    [self suppressQueueBar:NO];
}

- (void)suppressQueueBar:(BOOL)suppress
{
    UITabBarController *tabs = self.tabBarController;
    if ([tabs isKindOfClass:MainTabBarController.class])
        [(MainTabBarController *)tabs setPopupBarSuppressed:suppress];
}

// Preview above the controls; beside them when the screen is wide.
- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    CGRect safe = self.view.safeAreaLayoutGuide.layoutFrame;
    CGFloat w = safe.size.width, h = safe.size.height;
    BOOL wide = w > h && w >= 560;

    CGRect pane, column;
    if (wide) {
        CGRectDivide(safe, &pane, &column, floor(w * 0.45), CGRectMinXEdge);
    } else {
        CGRectDivide(safe, &pane, &column, floor(MIN(MAX(h * 0.38, 180), 400)), CGRectMinYEdge);
    }
    self.previewPane.frame = pane;

    CGFloat shapeW = MIN(pane.size.width - 2 * kCYGutter, 260), shapeH = 32;
    CGFloat shapeY = pane.size.height - shapeH - kCYGap;
    self.shape.frame = CGRectMake((pane.size.width - shapeW) / 2, shapeY, shapeW, shapeH);
    self.preview.frame = CGRectMake(kCYGap, kCYSpaceTight, pane.size.width - 2 * kCYGap,
                                    MAX(shapeY - kCYSpace - kCYSpaceTight, 0));

    CGFloat barW = column.size.width;
    CGFloat barH = ceil([self.actionBar systemLayoutSizeFittingSize:CGSizeMake(barW, 0)
                                      withHorizontalFittingPriority:UILayoutPriorityRequired
                                            verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height);
    self.actionBar.frame = CGRectMake(column.origin.x, CGRectGetMaxY(column) - barH, barW, barH);
    self.scroll.frame = CGRectMake(column.origin.x, column.origin.y, barW, MAX(column.size.height - barH, 0));
}

#pragma mark Building

static UILabel *LELabel(NSString *text)
{
    return CYLabel(text, CYFontText(15, UIFontWeightMedium), CYColorInk(), 0);
}

- (UIView *)rowForField:(int)field
{
    LayoutEditorFieldInfo info = layout_editor_field_info(field);
    NSString *title = @(info.title);
    if (_duo && field == LayoutEditorDockLeft) title = @"Dock extra top";
    if (_duo && field == LayoutEditorDockRight) title = @"Dock extra bottom";

    UILabel *name = LELabel(title);
    UILabel *value = CYLabel(@"", CYFontMono(14, UIFontWeightMedium), CYColorAccent(), 1);
    [value setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [value setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    if (field == LayoutEditorBadgeScale) {
        // The synced text is long: it gives way before the title wraps.
        [name setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [value setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        value.adjustsFontSizeToFitWidth = YES;
        value.minimumScaleFactor = 0.6;
        value.textAlignment = NSTextAlignmentRight;
    }

    UISlider *slider = [UISlider new];
    slider.minimumValue = info.min;
    slider.maximumValue = info.max;
    slider.continuous = YES;
    slider.minimumTrackTintColor = CYColorAccent();
    slider.maximumTrackTintColor = CYColorSurfaceRaised();
    slider.tag = field;
    slider.accessibilityLabel = title;
    [slider addTarget:self action:@selector(sliderMoved:) forControlEvents:UIControlEventValueChanged];
    [slider addTarget:self action:@selector(syncControls)
     forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];

    UIStepper *stepper = [UIStepper new];
    stepper.minimumValue = info.min;
    stepper.maximumValue = info.max;
    stepper.stepValue = 1;
    stepper.tag = field;
    stepper.accessibilityLabel = title;
    [stepper addTarget:self action:@selector(stepperChanged:) forControlEvents:UIControlEventValueChanged];

    _sliders[field] = slider;
    _steppers[field] = stepper;
    _values[field] = value;
    _rows[field] = CYVStack(kCYSpaceTight, @[
        CYHStack(kCYSpace, @[ name, value ]),
        CYHStack(kCYGap, @[ slider, stepper ]),
    ]);
    return _rows[field];
}

- (UIView *)rowForToggle:(LEToggle)toggle title:(NSString *)title
{
    UISwitch *sw = [UISwitch new];
    sw.tag = toggle;
    sw.onTintColor = CYColorAccent();
    sw.accessibilityLabel = title;
    [sw setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [sw setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [sw addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
    _toggles[toggle] = sw;
    return CYHStack(kCYSpace, @[
        LELabel(title), sw ]);
}

static UILabel *LENote(NSString *text)
{
    return CYLabel(text, CYFontText(13, UIFontWeightRegular), CYColorInkSecondary(), 0);
}

- (void)addScreenGroup:(NSString *)title rows:(NSArray<UIView *> *)rows to:(UIStackView *)stack
{
    [self.screenHeaders addObject:[self addGroup:title rows:rows to:stack]];
    [self.screenTitles addObject:title];
}

- (UILabel *)addGroup:(NSString *)title rows:(NSArray<UIView *> *)rows to:(UIStackView *)stack
{
    CYCardView *card = [CYCardView cardWithContent:CYVStack(kCYCardPadding, rows) padding:kCYCardPadding];
    UILabel *header = CYEyebrow(title, CYColorInkSecondary());
    header.accessibilityTraits = UIAccessibilityTraitHeader;
    UIView *inset = CYPadded(header, UIEdgeInsetsMake(0, kCYSpace, 0, kCYSpace));
    [stack addArrangedSubview:CYVStack(kCYSpace, @[ inset, card ])];
    return header;
}

- (NSArray<UIView *> *)rowsFrom:(int)first to:(int)last
{
    NSMutableArray *rows = [NSMutableArray array];
    for (int f = first; f <= last; f++) [rows addObject:[self rowForField:f]];
    return rows;
}

- (void)buildControls
{
    BOOL pad = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad;
    UIStackView *stack = CYVStack(kCYSectionGap, nil);
    self.screenHeaders = [NSMutableArray array];
    self.screenTitles = [NSMutableArray array];

    if (_duo || _perScreen) {
        self.modeNote = LENote(@"");
        [self addGroup:@"Screens" rows:@[
            [self rowForToggle:LETogglePerScreen title:@"Configure per screen"], self.modeNote ] to:stack];
    }

    self.screenNote = LENote(@"Both screens hold the same icons, so the grid of the screen in use when you apply is used for both.");
    [self addScreenGroup:@"Grid" rows:@[
        [self rowForField:LayoutEditorCols], [self rowForField:LayoutEditorRows], self.screenNote ] to:stack];

    // An iPad's Dock sizes itself.
    if (!pad) {
        self.dockApp = CYTextField(layout_editor_default_dock_app());
        self.dockApp.text = layout_editor_dock_app();
        self.dockApp.autocapitalizationType = UITextAutocapitalizationTypeNone;
        self.dockApp.autocorrectionType = UITextAutocorrectionTypeNo;
        self.dockApp.spellCheckingType = UITextSpellCheckingTypeNo;
        self.dockApp.keyboardType = UIKeyboardTypeASCIICapable;
        self.dockApp.returnKeyType = UIReturnKeyDone;
        self.dockApp.clearButtonMode = UITextFieldViewModeWhileEditing;
        self.dockApp.accessibilityLabel = @"Dock app bundle ID";
        self.dockApp.delegate = self;
        [self.dockApp addTarget:self action:@selector(markChanged) forControlEvents:UIControlEventEditingChanged];
        self.dockAppRow = CYVStack(kCYSpace, @[
            LELabel(@"Dock app bundle ID"), self.dockApp,
            LENote(@"Moved into the Dock when it has more than four slots.") ]);
        [self addGroup:@"Dock" rows:@[
            [self rowForField:LayoutEditorDockIcons],
            [self rowForToggle:LEToggleAutoDock title:@"Auto-add app to Dock"],
            self.dockAppRow ] to:stack];
    }

    // Only an iPad has a separate landscape grid.
    if (pad) {
        [self addGroup:@"Landscape" rows:@[
            [self rowForToggle:LEToggleLandscape title:@"Separate landscape grid"],
            [self rowForField:LayoutEditorLandscapeCols], [self rowForField:LayoutEditorLandscapeRows],
            LENote(@"Off: landscape uses the portrait grid turned around.") ] to:stack];
    }

    [self addGroup:@"Pages" rows:@[
        [self rowForToggle:LEToggleArrange title:@"Arrange icons by page"],
        [self rowForField:LayoutEditorFirstPageIcons], [self rowForField:LayoutEditorOtherPageIcons] ] to:stack];

    NSMutableArray *labels = [NSMutableArray arrayWithObject:[self rowForToggle:LEToggleHideLabels title:@"Hide labels"]];
    // The Duo's side Dock has no room for labels.
    if (!_duo) [labels addObject:[self rowForToggle:LEToggleDockLabels title:@"Show Dock labels"]];
    [self addGroup:@"Labels" rows:labels to:stack];

    [self addScreenGroup:@"Icon scale" rows:[self rowsFrom:LayoutEditorHomeScale to:LayoutEditorDockScale] to:stack];
    self.badgeNote = LENote(@"");
    [self addGroup:@"Badge scale" rows:@[
        [self rowForToggle:LEToggleBadgeSync title:@"Sync with app scale"],
        [self rowForField:LayoutEditorBadgeScale], self.badgeNote ] to:stack];
    [self addScreenGroup:@"Home margins" rows:[self rowsFrom:LayoutEditorLeft to:LayoutEditorBottom] to:stack];

    self.bannerField = CYTextField(layout_editor_default_banner_text());
    self.bannerField.text = layout_editor_banner_text();
    self.bannerField.autocapitalizationType = UITextAutocapitalizationTypeSentences;
    self.bannerField.returnKeyType = UIReturnKeyDone;
    self.bannerField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.bannerField.accessibilityLabel = @"Banner text";
    self.bannerField.delegate = self;
    [self.bannerField addTarget:self action:@selector(bannerTextChanged) forControlEvents:UIControlEventEditingChanged];
    self.bannerRow = CYVStack(kCYSpace, @[
        LELabel(@"Text"), self.bannerField ]);
    self.bannerNote = LENote(@"Sits behind the icons on every page. Increase Home extra top to make room for it.");
    NSMutableArray *bannerRows = [NSMutableArray arrayWithObjects:
        [self rowForToggle:LEToggleBanner title:@"Show banner"], self.bannerRow, nil];
    [bannerRows addObjectsFromArray:[self rowsFrom:LayoutEditorBannerFontSize to:LayoutEditorBannerTop]];
    [bannerRows addObject:self.bannerNote];
    [self addGroup:@"Banner" rows:bannerRows to:stack];

    self.boxNote = LENote(@"Surrounds the rows in use on each page. Negative padding pulls it inside the icons. Apply again after moving icons or adding pages.");
    NSMutableArray *boxRows = [NSMutableArray arrayWithObject:[self rowForToggle:LEToggleBox title:@"Show background box"]];
    NSMutableArray *styles = [NSMutableArray array];
    for (int i = 0; i < LayoutBoxStyleCount; i++) [styles addObject:@(layout_editor_box_style_title(i))];
    self.boxStyle = [[UISegmentedControl alloc] initWithItems:styles];
    CYStyleSegmentedControl(self.boxStyle);
    self.boxStyle.apportionsSegmentWidthsByContent = YES;
    self.boxStyle.accessibilityLabel = @"Box style";
    [self.boxStyle addTarget:self action:@selector(boxStyleChanged) forControlEvents:UIControlEventValueChanged];
    self.boxStyleNote = LENote(@"");
    self.boxStyleRow = CYVStack(kCYSpace, @[
        LELabel(@"Box style"), self.boxStyle, self.boxStyleNote ]);
    [boxRows addObject:self.boxStyleRow];
    [boxRows addObjectsFromArray:[self rowsFrom:LayoutEditorBoxOpacity to:LayoutEditorBoxPadding]];
    [boxRows addObject:self.boxNote];
    [self addGroup:@"Background box" rows:boxRows to:stack];

    NSArray *dockRows = [self rowsFrom:LayoutEditorDockLeft to:LayoutEditorDockRight];
    if (_duo) dockRows = [dockRows arrayByAddingObject:LENote(@"Moves the side Dock along its edge. Dock scale works from 50% to 150%.")];
    [self addScreenGroup:@"Dock margins" rows:dockRows to:stack];

    // Widget sizing is only supported on iPhones with iOS 27.
    if (!pad && NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27) {
        NSMutableArray *sizes = [NSMutableArray array];
        for (int i = 0; i < LayoutWidgetSizeCount; i++) [sizes addObject:@(layout_editor_widget_size_title(i))];
        self.widgetSize = [[UISegmentedControl alloc] initWithItems:sizes];
        CYStyleSegmentedControl(self.widgetSize);
        self.widgetSize.accessibilityLabel = @"Widget grid size";
        [self.widgetSize addTarget:self action:@selector(widgetSizeChanged) forControlEvents:UIControlEventValueChanged];
        [self addScreenGroup:@"Widgets" rows:@[
            [self rowForField:LayoutEditorWidgetScale],
            CYVStack(kCYSpace, @[
                LELabel(@"Resize all widgets to"), self.widgetSize ]),
            LENote(@"Resizing happens once, on the next apply, and stays after a respring. Widgets that don't support the size and widget stacks are skipped. Icons that no longer fit move to the next page.") ] to:stack];
    }

    [stack addArrangedSubview:CYPadded(LENote(@"The preview is a sketch."), UIEdgeInsetsMake(0, kCYSpace, 0, kCYSpace))];

    CYPinInScroll(stack, self.scroll, UIEdgeInsetsMake(kCYSpace, kCYGutter, kCYCardPadding, kCYGutter));
}

- (void)buildActionBar
{
    self.actionBar = [UIView new];
    self.actionBar.backgroundColor = CYColorSurface();
    [self.view addSubview:self.actionBar];
    UIView *edge = CYDivider();
    edge.translatesAutoresizingMaskIntoConstraints = NO;
    [self.actionBar addSubview:edge];
    [NSLayoutConstraint activateConstraints:@[
        [edge.topAnchor constraintEqualToAnchor:self.actionBar.topAnchor],
        [edge.leadingAnchor constraintEqualToAnchor:self.actionBar.leadingAnchor],
        [edge.trailingAnchor constraintEqualToAnchor:self.actionBar.trailingAnchor],
    ]];

    self.status = LENote(@"Changes stay in the preview until you tap Apply.");
    self.status.textAlignment = NSTextAlignmentCenter;

    UIButton *dismiss = CYCompactButton(@"Dismiss", CYButtonKindSecondary, self, @selector(dismissTapped));
    dismiss.accessibilityHint = @"Closes the editor and discards changes you haven't applied.";
    UIStackView *buttons = CYHStack(kCYSpace, @[
        dismiss,
        CYCompactButton(@"Reset", CYButtonKindDestructive, self, @selector(resetTapped)),
        CYCompactButton(@"Apply", CYButtonKindPrimary, self, @selector(applyTapped)),
    ]);
    buttons.distribution = UIStackViewDistributionFillEqually;
    CYPin(CYVStack(kCYSpace, @[ self.status, buttons ]),
          self.actionBar, UIEdgeInsetsMake(kCYGap, kCYGutter, kCYGap, kCYGutter));
}

#pragma mark Editing

- (void)showValueForField:(int)field
{
    if (!_sliders[field]) return;
    LayoutEditorFieldInfo info = layout_editor_field_info(field);
    int v = _config.value[field];
    NSString *text = info.unit[0] ? [NSString stringWithFormat:@"%d%s%s", v, info.unit[0] == '%' ? "" : " ", info.unit]
                                  : [NSString stringWithFormat:@"%d", v];
    if (field == LayoutEditorBadgeScale && _config.badgeSync) {
        v = layout_editor_badge_scale(_config);
        text = [NSString stringWithFormat:@"Follows app scale · %d%%", v];
        _sliders[field].value = v;
    }
    _values[field].text = text;
    if (field == LayoutEditorBadgeScale)
        _values[field].textColor = _config.badgeSync ? CYColorInkSecondary() : CYColorAccent();
    _sliders[field].accessibilityValue = text;
    _steppers[field].value = v;
}

- (void)syncControls
{
    _config = layout_editor_clamped(_config);
    for (int f = 0; f < LayoutEditorFieldCount; f++) {
        _sliders[f].value = _config.value[f];
        [self showValueForField:f];
    }
    for (NSInteger t = 0; t < LEToggleCount; t++) {
        bool *value = LEToggleValue(&_config, t);
        _toggles[t].on = value ? *value : _perScreen;
    }
    _toggles[LEToggleDockLabels].enabled = !_config.hideLabels;
    _sliders[LayoutEditorBadgeScale].enabled = _steppers[LayoutEditorBadgeScale].enabled = !_config.badgeSync;
    NSString *badgeScope = @"Applies to every Home Screen page and the Dock. The remove buttons in edit mode change size too.";
    if (_perScreen) badgeScope = [badgeScope stringByAppendingString:_config.badgeSync
        ? @" Each screen follows its own Home icon scale." : @" Both screens share this value."];
    self.badgeNote.text = badgeScope;
    _rows[LayoutEditorLandscapeCols].hidden = _rows[LayoutEditorLandscapeRows].hidden = !_config.landscape;
    _rows[LayoutEditorFirstPageIcons].hidden = _rows[LayoutEditorOtherPageIcons].hidden = !_config.arrangePages;
    self.dockAppRow.hidden = !_config.autoDock;
    for (int f = LayoutEditorBannerFontSize; f <= LayoutEditorBannerTop; f++) _rows[f].hidden = !_config.banner;
    for (int f = LayoutEditorBoxOpacity; f <= LayoutEditorBoxPadding; f++) _rows[f].hidden = !_config.box;
    self.bannerRow.hidden = self.bannerNote.hidden = !_config.banner;
    self.boxNote.hidden = self.boxStyleRow.hidden = !_config.box;
    self.boxStyle.selectedSegmentIndex = _config.boxStyle;
    self.boxStyleNote.hidden = _config.boxStyle == LayoutBoxFixed;
    BOOL noGlass = _config.boxStyle == LayoutBoxLiquid &&
                   NSProcessInfo.processInfo.operatingSystemVersion.majorVersion < 26;
    self.boxStyleNote.text = noGlass ? @"Liquid Glass needs iOS 26 or later. This device uses Frosted Glass instead."
                                     : @"Opacity sets how strong the glass looks.";
    self.preview.bannerText = layout_editor_clean_banner_text(self.bannerField.text);
    self.widgetSize.selectedSegmentIndex = _config.widgetSize;

    NSString *screen = _posture == LayoutPostureUnfolded ? @"Unfolded" : @"Folded";
    self.shape.accessibilityLabel = _perScreen ? @"Screen to configure" : @"Preview shape";
    self.modeNote.text = _perScreen
        ? @"Use the Folded and Unfolded tabs to edit each screen. Margins and sizes apply to both at once."
        : @"Both screens use the same layout.";
    self.screenNote.hidden = !_perScreen;
    for (NSUInteger i = 0; i < self.screenHeaders.count; i++)
        CYSetEyebrowText(self.screenHeaders[i], _perScreen
            ? [NSString stringWithFormat:@"%@ · %@", CyanideLocalized(self.screenTitles[i]), CyanideLocalized(screen)]
            : self.screenTitles[i]);
    self.preview.config = _config;
}

- (void)setStatusText:(NSString *)text
{
    if ([self.status.text isEqualToString:text]) return;
    self.status.text = text;
    [self.view setNeedsLayout];
}

- (void)showStatus:(NSString *)status
{
    [self setStatusText:status];
    // A finished run consumes the one-shot widget resize.
    if (_config.widgetSize != LayoutWidgetKeep && layout_editor_load().widgetSize == LayoutWidgetKeep) {
        _config.widgetSize = LayoutWidgetKeep;
        [self syncControls];
    }
}

- (void)markChanged
{
    [self setStatusText:@"Unapplied changes."];
}

- (void)setField:(int)field to:(double)value
{
    int v = (int)lround(value);
    if (v == _config.value[field]) return;
    _config.value[field] = v;
    _config = layout_editor_clamped(_config);
    [self showValueForField:field];
    if (field == LayoutEditorHomeScale) [self showValueForField:LayoutEditorBadgeScale];
    self.preview.config = _config;
    [self markChanged];
}

- (void)sliderMoved:(UISlider *)slider
{
    [self setField:(int)slider.tag to:slider.value];
}

- (void)stepperChanged:(UIStepper *)stepper
{
    [self setField:(int)stepper.tag to:stepper.value];
    _sliders[stepper.tag].value = _config.value[stepper.tag];
}

// Puts the values on screen back where they belong.
- (void)stash
{
    LECopyScreen(_perScreen ? &_screens[_posture] : &_shared, &_config);
}

- (void)unstash
{
    LECopyScreen(&_config, _perScreen ? &_screens[_posture] : &_shared);
    [self syncControls];
}

- (void)toggleChanged:(UISwitch *)sw
{
    [self.view endEditing:YES];
    if (sw.tag == LETogglePerScreen) {
        [self stash];
        _perScreen = sw.on;
        [self unstash];
    } else {
        *LEToggleValue(&_config, sw.tag) = sw.on;
        [self syncControls];
    }
    [self markChanged];
}

- (void)widgetSizeChanged
{
    _config.widgetSize = (LayoutWidgetSize)self.widgetSize.selectedSegmentIndex;
    [self syncControls];
    [self markChanged];
}

- (void)boxStyleChanged
{
    _config.boxStyle = (LayoutBoxStyle)self.boxStyle.selectedSegmentIndex;
    [self syncControls];
    [self markChanged];
}

- (void)bannerTextChanged
{
    NSString *text = self.bannerField.text;
    if (text.length > kLayoutBannerMaxLength && !self.bannerField.markedTextRange) {
        NSRange cut = [text rangeOfComposedCharacterSequenceAtIndex:kLayoutBannerMaxLength];
        self.bannerField.text = [text substringToIndex:cut.location];
    }
    self.preview.bannerText = layout_editor_clean_banner_text(self.bannerField.text);
    [self markChanged];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField
{
    [textField resignFirstResponder];
    return YES;
}

- (void)shapeChanged
{
    [self stash];
    _posture = self.shape.selectedSegmentIndex == 1 ? LayoutPostureUnfolded : LayoutPostureFolded;
    self.preview.unfolded = _posture == LayoutPostureUnfolded;
    [self unstash];
}

- (void)resetTapped
{
    _config = _shared = layout_editor_stock_config();
    _screens[LayoutPostureFolded] = _screens[LayoutPostureUnfolded] = _config;
    self.dockApp.text = layout_editor_default_dock_app();
    self.bannerField.text = layout_editor_default_banner_text();
    [self syncControls];
    [self setStatusText:@"Reset to stock. Tap Apply to keep it."];
}

- (void)applyTapped
{
    [self.view endEditing:YES];
    [self stash];
    LayoutEditorConfig shared = _config;
    LECopyScreen(&shared, &_shared);
    layout_editor_save(shared);
    if (_perScreen) {
        layout_editor_save_screen(LayoutPostureFolded, _screens[LayoutPostureFolded]);
        layout_editor_save_screen(LayoutPostureUnfolded, _screens[LayoutPostureUnfolded]);
    }
    if (_toggles[LETogglePerScreen]) layout_editor_set_per_screen(_perScreen);
    if (self.dockApp) layout_editor_set_dock_app(self.dockApp.text);
    layout_editor_set_banner_text(self.bannerField.text);
    NSString *result = self.onApply ? self.onApply(self) : @"Saved.";
    [self setStatusText:result];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, result);
}

- (void)dismissTapped
{
    if (self.navigationController.viewControllers.count > 1) {
        [self.navigationController popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

@end
