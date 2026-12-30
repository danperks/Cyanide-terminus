//
//  CYTheme.m
//  Cyanide
//

#import "CYTheme.h"
#import "../Localization/CyanideLanguage.h"

const CGFloat kCYGutter = 20.0;
const CGFloat kCYRadiusCard = 24.0;
const CGFloat kCYRadiusInner = 16.0;
const CGFloat kCYGap = 12.0;
const CGFloat kCYCardPadding = 16.0;
const CGFloat kCYSpaceTight = 4.0;
const CGFloat kCYSpace = 8.0;
const CGFloat kCYSectionGap = 20.0;
const CGFloat kCYControlHeight = 40.0;

#pragma mark - Colour

UIColor *CYColorHex(uint32_t rgb)
{
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0 alpha:1.0];
}

UIColor *CYColorDynamic(uint32_t light, uint32_t dark)
{
    UIColor *l = CYColorHex(light), *d = CYColorHex(dark);
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
        return t.userInterfaceStyle == UIUserInterfaceStyleDark ? d : l;
    }];
}

#define CY_TOKEN(name, light, dark) \
    UIColor *name(void) { static UIColor *c; static dispatch_once_t o; \
        dispatch_once(&o, ^{ c = CYColorDynamic(light, dark); }); return c; }

CY_TOKEN(CYColorCanvas,        0xF1F2EE, 0x0A0C0D)
CY_TOKEN(CYColorSurface,       0xFFFFFF, 0x15191B)
CY_TOKEN(CYColorSurfaceRaised, 0xE7E9E4, 0x20262A)
CY_TOKEN(CYColorInk,           0x0E1214, 0xF2F5F4)
CY_TOKEN(CYColorInkSecondary,  0x5C6569, 0x9AA5A8)
CY_TOKEN(CYColorInkTertiary,   0x8D9699, 0x667175)
CY_TOKEN(CYColorAccent,        0x007C78, 0x3DF2DC)
CY_TOKEN(CYColorOnAccent,      0xFFFFFF, 0x04201D)
CY_TOKEN(CYColorPositive,      0x1B8A4B, 0x5BE38F)
CY_TOKEN(CYColorWarning,       0xB86A00, 0xFFB547)
CY_TOKEN(CYColorDanger,        0xD23A3A, 0xFF6B62)
CY_TOKEN(CYColorInfo,          0x2463D6, 0x6FA8FF)
CY_TOKEN(CYColorViolet,        0x7A4BD6, 0xB69CFF)
CY_TOKEN(CYColorInverse,       0x0E1214, 0xF2F5F4)
CY_TOKEN(CYColorOnInverse,     0xFFFFFF, 0x0E1214)

UIColor *CYColorHairline(void)
{
    static UIColor *c; static dispatch_once_t o;
    dispatch_once(&o, ^{
        c = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
            return t.userInterfaceStyle == UIUserInterfaceStyleDark
                ? [UIColor colorWithWhite:1.0 alpha:0.08] : [UIColor colorWithWhite:0.0 alpha:0.07];
        }];
    });
    return c;
}

UIColor *CYColorWash(UIColor *color)
{
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
        BOOL dark = t.userInterfaceStyle == UIUserInterfaceStyleDark;
        return [[color resolvedColorWithTraitCollection:t] colorWithAlphaComponent:dark ? 0.14 : 0.11];
    }];
}

UIColor *CYColorPalette(NSUInteger index)
{
    static NSArray<UIColor *> *colors; static dispatch_once_t o;
    dispatch_once(&o, ^{
        colors = @[
            CYColorInfo(),
            CYColorAccent(),
            CYColorPositive(),
            CYColorDynamic(0xC25E00, 0xFFA552),
            CYColorDynamic(0xC93A78, 0xFF7FB0),
            CYColorViolet(),
            CYColorDynamic(0x4B52D6, 0x8F95FF),
            CYColorDynamic(0x0B7BA8, 0x5CCBFF),
            CYColorDanger(),
            CYColorDynamic(0x5E7F00, 0xC3EE5A),
        ];
    });
    return colors[index % colors.count];
}

UIColor *CYColorForKey(NSString *key)
{
    // FNV-1a over the whole string: NSString's hash only reads a prefix.
    uint32_t h = 2166136261u;
    for (const char *p = (key ?: @"").UTF8String; *p; p++) { h ^= (uint8_t)*p; h *= 16777619u; }
    return CYColorPalette(h);
}

#pragma mark - Type

static UIFont *cy_scaled(UIFont *font, CGFloat size)
{
    UIFontTextStyle style = size >= 26 ? UIFontTextStyleTitle1 : size >= 19 ? UIFontTextStyleTitle3
        : size >= 15 ? UIFontTextStyleBody : size >= 13 ? UIFontTextStyleFootnote : UIFontTextStyleCaption1;
    return [[UIFontMetrics metricsForTextStyle:style] scaledFontForFont:font maximumPointSize:size * 1.45];
}

UIFont *CYFontDisplay(CGFloat size)
{
    return cy_scaled([UIFont systemFontOfSize:size weight:UIFontWeightBold width:UIFontWidthExpanded], size);
}

UIFont *CYFontTitle(CGFloat size) { return cy_scaled([UIFont systemFontOfSize:size weight:UIFontWeightSemibold], size); }
UIFont *CYFontText(CGFloat size, UIFontWeight weight) { return cy_scaled([UIFont systemFontOfSize:size weight:weight], size); }
UIFont *CYFontMono(CGFloat size, UIFontWeight weight) { return cy_scaled([UIFont monospacedSystemFontOfSize:size weight:weight], size); }

UIImage *CYSymbol(NSString *name, CGFloat size, UIFontWeight weight)
{
    UIImageSymbolWeight w = weight >= UIFontWeightBold ? UIImageSymbolWeightBold
        : weight >= UIFontWeightSemibold ? UIImageSymbolWeightSemibold
        : weight >= UIFontWeightMedium ? UIImageSymbolWeightMedium : UIImageSymbolWeightRegular;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:size weight:w];
    return [UIImage systemImageNamed:name ?: @"" withConfiguration:cfg]
        ?: [UIImage systemImageNamed:@"shippingbox" withConfiguration:cfg];
}

UIImageView *CYSymbolView(NSString *name, CGFloat size, UIColor *color)
{
    UIImageView *v = [[UIImageView alloc] initWithImage:CYSymbol(name, size, UIFontWeightSemibold)];
    v.contentMode = UIViewContentModeCenter;
    if (color) v.tintColor = color;
    [v setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [v setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    return v;
}

#pragma mark - Blocks

UILabel *CYLabel(NSString *text, UIFont *font, UIColor *color, NSInteger lines)
{
    UILabel *l = [UILabel new];
    l.text = text;
    l.font = font;
    l.textColor = color;
    l.numberOfLines = lines;
    l.adjustsFontForContentSizeCategory = YES;
    return l;
}

void CYSetEyebrowText(UILabel *eyebrow, NSString *text)
{
    eyebrow.attributedText = [[NSAttributedString alloc] initWithString:(CyanideLocalized(text ?: @"") ?: @"").localizedUppercaseString
                                                             attributes:@{ NSKernAttributeName: @1.1 }];
}

UILabel *CYEyebrow(NSString *text, UIColor *color)
{
    UILabel *l = CYLabel(nil, CYFontMono(11, UIFontWeightMedium), color ?: CYColorInkSecondary(), 1);
    CYSetEyebrowText(l, text);
    l.adjustsFontSizeToFitWidth = YES;
    l.minimumScaleFactor = 0.75;
    return l;
}

static UIStackView *cy_stack(UILayoutConstraintAxis axis, CGFloat spacing, NSArray *views)
{
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:views ?: @[]];
    s.axis = axis;
    s.spacing = spacing;
    s.alignment = axis == UILayoutConstraintAxisVertical ? UIStackViewAlignmentFill : UIStackViewAlignmentCenter;
    return s;
}
UIStackView *CYVStack(CGFloat spacing, NSArray<UIView *> *views) { return cy_stack(UILayoutConstraintAxisVertical, spacing, views); }
UIStackView *CYHStack(CGFloat spacing, NSArray<UIView *> *views) { return cy_stack(UILayoutConstraintAxisHorizontal, spacing, views); }

void CYPin(UIView *child, UIView *parent, UIEdgeInsets i)
{
    child.translatesAutoresizingMaskIntoConstraints = NO;
    if (child.superview != parent) [parent addSubview:child];
    NSLayoutConstraint *trailing = [child.trailingAnchor constraintEqualToAnchor:parent.trailingAnchor constant:-i.right];
    NSLayoutConstraint *bottom = [child.bottomAnchor constraintEqualToAnchor:parent.bottomAnchor constant:-i.bottom];
    trailing.priority = 999;   // quiet while a container is still zero-sized
    bottom.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        [child.topAnchor constraintEqualToAnchor:parent.topAnchor constant:i.top],
        [child.leadingAnchor constraintEqualToAnchor:parent.leadingAnchor constant:i.left],
        trailing, bottom,
    ]];
}

void CYPinInScroll(UIView *child, UIScrollView *scroll, UIEdgeInsets i)
{
    child.translatesAutoresizingMaskIntoConstraints = NO;
    if (child.superview != scroll) [scroll addSubview:child];
    UILayoutGuide *g = scroll.contentLayoutGuide;
    NSLayoutConstraint *w = [child.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-(i.left + i.right)];
    // Required: with a lower priority, multiline labels may not wrap.
    [NSLayoutConstraint activateConstraints:@[
        [child.topAnchor constraintEqualToAnchor:g.topAnchor constant:i.top],
        [child.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-i.bottom],
        [child.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:i.left],
        [child.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-i.right],
        w,
    ]];
}

UIView *CYPadded(UIView *child, UIEdgeInsets insets)
{
    UIView *v = [UIView new];
    CYPin(child, v, insets);
    return v;
}

UIView *CYSpacer(void)
{
    UIView *v = [UIView new];
    v.userInteractionEnabled = NO;
    for (NSNumber *axis in @[ @(UILayoutConstraintAxisHorizontal), @(UILayoutConstraintAxisVertical) ]) {
        [v setContentHuggingPriority:1 forAxis:axis.integerValue];
        [v setContentCompressionResistancePriority:1 forAxis:axis.integerValue];
    }
    return v;
}

UIView *CYDivider(void)
{
    UIView *v = [UIView new];
    v.backgroundColor = CYColorHairline();
    [v.heightAnchor constraintEqualToConstant:1.0].active = YES;
    return v;
}

void CYFixedSize(UIView *view, CGFloat w, CGFloat h)
{
    view.translatesAutoresizingMaskIntoConstraints = NO;
    if (w > 0) [view.widthAnchor constraintEqualToConstant:w].active = YES;
    if (h > 0) [view.heightAnchor constraintEqualToConstant:h].active = YES;
}

static void cy_round(UIView *v, CGFloat r)
{
    v.layer.cornerRadius = r;
    v.layer.cornerCurve = kCACornerCurveContinuous;
}

UIView *CYIconTile(NSString *symbol, UIColor *color, CGFloat size)
{
    UIView *tile = [UIView new];
    tile.backgroundColor = CYColorWash(color);
    cy_round(tile, round(size * 0.32));
    CYFixedSize(tile, size, size);
    UIImageView *icon = CYSymbolView(symbol, round(size * 0.42), color);
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    [tile addSubview:icon];
    [NSLayoutConstraint activateConstraints:@[
        [icon.centerXAnchor constraintEqualToAnchor:tile.centerXAnchor],
        [icon.centerYAnchor constraintEqualToAnchor:tile.centerYAnchor],
    ]];
    return tile;
}

UIView *CYPill(NSString *text, UIColor *color, NSString *symbol)
{
    UILabel *l = CYLabel(text, CYFontText(12, UIFontWeightSemibold), color, 1);
    [l setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [l setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIView *lead;
    if (symbol) lead = CYSymbolView(symbol, 10, color);
    else {
        lead = [UIView new];
        lead.backgroundColor = color;
        lead.layer.cornerRadius = 3;
        CYFixedSize(lead, 6, 6);
    }
    UIView *pill = CYPadded(CYHStack(6, @[ lead, l ]), UIEdgeInsetsMake(5, 10, 5, 10));
    pill.backgroundColor = CYColorWash(color);
    cy_round(pill, 12);
    return pill;
}

UIView *CYPillAccessory(NSString *text, UIColor *color)
{
    UILabel *pill = [UILabel new];
    pill.text = text;
    pill.font = [UIFont monospacedSystemFontOfSize:10.5 weight:UIFontWeightSemibold];
    pill.textColor = color;
    pill.backgroundColor = CYColorWash(color);
    pill.textAlignment = NSTextAlignmentCenter;
    [pill sizeToFit];
    pill.frame = CGRectMake(0, 0, ceil(pill.frame.size.width) + 18, 24);
    cy_round(pill, 12);
    pill.layer.masksToBounds = YES;
    return pill;
}

UIView *CYCallout(NSString *symbol, NSString *title, NSString *body, UIColor *color)
{
    UIStackView *texts = CYVStack(4, nil);
    if (title.length) [texts addArrangedSubview:CYLabel(title, CYFontTitle(15), CYColorInk(), 0)];
    if (body.length) [texts addArrangedSubview:CYLabel(body, CYFontText(14, UIFontWeightRegular), title.length ? CYColorInkSecondary() : CYColorInk(), 0)];
    UIImageView *icon = CYSymbolView(symbol, 17, color);
    CYFixedSize(icon, 22, 22);
    UIStackView *row = CYHStack(12, @[ icon, texts ]);
    row.alignment = UIStackViewAlignmentTop;
    CYCardView *card = [CYCardView cardWithContent:row padding:kCYCardPadding];
    card.backgroundColor = CYColorWash(color);
    card.strokeColor = [color colorWithAlphaComponent:0.28];
    cy_round(card, 20);
    return card;
}

UIView *CYSectionTitle(NSString *title, NSString *trailing)
{
    UILabel *l = CYLabel(title, CYFontDisplay(18), CYColorInk(), 1);
    l.accessibilityTraits = UIAccessibilityTraitHeader;
    l.adjustsFontSizeToFitWidth = YES;
    l.minimumScaleFactor = 0.8;
    UIStackView *row = CYHStack(8, @[ l, CYSpacer() ]);
    if (trailing.length) [row addArrangedSubview:CYEyebrow(trailing, CYColorInkTertiary())];
    return row;
}

#pragma mark - Buttons

UIButtonConfiguration *CYButtonConfiguration(NSString *title, NSString *symbol, CYButtonKind kind)
{
    UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
    c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    c.title = title ? CyanideLocalized(title) : nil;
    c.titleLineBreakMode = NSLineBreakByTruncatingTail;
    if (symbol) {
        c.image = CYSymbol(symbol, 14, UIFontWeightSemibold);
        c.imagePadding = 8;
    }
    c.contentInsets = NSDirectionalEdgeInsetsMake(12, 18, 12, 18);
    switch (kind) {
        case CYButtonKindPrimary:
            c.baseBackgroundColor = CYColorAccent(); c.baseForegroundColor = CYColorOnAccent(); break;
        case CYButtonKindSecondary:
            c.baseBackgroundColor = CYColorSurfaceRaised(); c.baseForegroundColor = CYColorInk(); break;
        case CYButtonKindDestructive:
            c.baseBackgroundColor = CYColorWash(CYColorDanger()); c.baseForegroundColor = CYColorDanger(); break;
        case CYButtonKindQuiet:
            c.baseBackgroundColor = CYColorWash(CYColorAccent()); c.baseForegroundColor = CYColorAccent(); break;
    }
    c.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *in) {
        NSMutableDictionary *a = [in mutableCopy];
        a[NSFontAttributeName] = CYFontText(16, UIFontWeightSemibold);
        return a;
    };
    return c;
}

UIButton *CYButton(NSString *title, NSString *symbol, CYButtonKind kind, void (^action)(void))
{
    UIAction *a = action ? [UIAction actionWithHandler:^(UIAction *_) { CYHaptic(); action(); }] : nil;
    UIButton *b = [UIButton buttonWithConfiguration:CYButtonConfiguration(title, symbol, kind) primaryAction:a];
    [b.heightAnchor constraintGreaterThanOrEqualToConstant:48].active = YES;
    return b;
}

UIButton *CYCompactButton(NSString *title, CYButtonKind kind, id target, SEL action)
{
    UIButtonConfiguration *c = CYButtonConfiguration(title, nil, kind);
    c.contentInsets = NSDirectionalEdgeInsetsMake(10, 6, 10, 6);
    c.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *in) {
        NSMutableDictionary *a = [in mutableCopy];
        a[NSFontAttributeName] = CYFontText(15, UIFontWeightSemibold);
        return a;
    };
    UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:nil];
    [b addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

UIButton *CYRoundButton(NSString *symbol, UIColor *color, NSString *label, void (^action)(void))
{
    UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
    c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    c.image = CYSymbol(symbol, 14, UIFontWeightBold);
    c.baseBackgroundColor = CYColorWash(color);
    c.baseForegroundColor = color;
    c.contentInsets = NSDirectionalEdgeInsetsZero;
    UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *_) { CYHaptic(); action(); }]];
    b.accessibilityLabel = CyanideLocalized(label);
    CYFixedSize(b, 36, 36);
    return b;
}

#pragma mark - Controls

// Keeps its text clear of the rounded fill.
@interface CYInsetTextField : UITextField
@end

@implementation CYInsetTextField
static CGRect cy_field_inset(CGRect r) { return UIEdgeInsetsInsetRect(r, UIEdgeInsetsMake(0, kCYGap, 0, kCYSpace)); }
- (CGRect)textRectForBounds:(CGRect)b { return cy_field_inset([super textRectForBounds:b]); }
- (CGRect)editingRectForBounds:(CGRect)b { return cy_field_inset([super editingRectForBounds:b]); }
- (CGRect)placeholderRectForBounds:(CGRect)b { return cy_field_inset([super placeholderRectForBounds:b]); }
- (CGRect)clearButtonRectForBounds:(CGRect)b { return CGRectOffset([super clearButtonRectForBounds:b], -kCYSpace, 0); }
@end

UITextField *CYTextField(NSString *placeholder)
{
    UITextField *t = [CYInsetTextField new];
    t.font = CYFontText(15, UIFontWeightRegular);
    t.adjustsFontForContentSizeCategory = YES;
    t.textColor = CYColorInk();
    t.tintColor = CYColorAccent();
    t.backgroundColor = CYColorSurfaceRaised();
    cy_round(t, kCYRadiusInner * 0.75);
    if (placeholder) t.attributedPlaceholder = [[NSAttributedString alloc] initWithString:placeholder
        attributes:@{ NSForegroundColorAttributeName: CYColorInkTertiary() }];
    [t.heightAnchor constraintGreaterThanOrEqualToConstant:kCYControlHeight].active = YES;
    return t;
}

void CYStyleSegmentedControl(UISegmentedControl *control)
{
    [control setTitleTextAttributes:@{ NSFontAttributeName: CYFontText(13, UIFontWeightMedium),
                                       NSForegroundColorAttributeName: CYColorInkSecondary() }
                           forState:UIControlStateNormal];
    [control setTitleTextAttributes:@{ NSFontAttributeName: CYFontText(13, UIFontWeightSemibold),
                                       NSForegroundColorAttributeName: CYColorInk() }
                           forState:UIControlStateSelected];
}

#pragma mark - Cards

static void cy_stroke(UIView *v, UIColor *color)
{
    v.layer.borderWidth = color ? 1.0 : 0.0;
    v.layer.borderColor = [color resolvedColorWithTraitCollection:v.traitCollection].CGColor;
}

@implementation CYCardView

+ (instancetype)card
{
    CYCardView *v = [self new];
    v.backgroundColor = CYColorSurface();
    cy_round(v, kCYRadiusCard);
    v.strokeColor = CYColorHairline();
    [v registerForTraitChanges:@[ UITraitUserInterfaceStyle.class ] withHandler:^(CYCardView *card, UITraitCollection *_) {
        cy_stroke(card, card.strokeColor);
    }];
    return v;
}

+ (instancetype)cardWithContent:(UIView *)content padding:(CGFloat)p
{
    CYCardView *v = [self card];
    CYPin(content, v, UIEdgeInsetsMake(p, p, p, p));
    return v;
}

- (void)setStrokeColor:(UIColor *)c { _strokeColor = c; cy_stroke(self, c); }
- (void)didMoveToWindow { [super didMoveToWindow]; cy_stroke(self, self.strokeColor); }

@end

@implementation CYPressable

+ (instancetype)pressableWithContent:(UIView *)content padding:(CGFloat)p action:(void (^)(void))action
{
    CYPressable *v = [self new];
    v.backgroundColor = CYColorSurface();
    cy_round(v, kCYRadiusCard);
    v.strokeColor = CYColorHairline();
    v.action = action;
    content.userInteractionEnabled = NO;
    CYPin(content, v, UIEdgeInsetsMake(p, p, p, p));
    [v addTarget:v action:@selector(fire) forControlEvents:UIControlEventTouchUpInside];
    [v registerForTraitChanges:@[ UITraitUserInterfaceStyle.class ] withHandler:^(CYPressable *card, UITraitCollection *_) {
        cy_stroke(card, card.strokeColor);
    }];
    v.isAccessibilityElement = YES;
    v.accessibilityTraits = UIAccessibilityTraitButton;
    NSMutableArray *words = [NSMutableArray array];
    cy_collect(content, words);
    v.accessibilityLabel = [words componentsJoinedByString:@", "];
    return v;
}

static void cy_collect(UIView *v, NSMutableArray *out)
{
    if (v.hidden) return;
    if ([v isKindOfClass:UILabel.class]) {
        NSString *t = ((UILabel *)v).text;
        if (t.length) [out addObject:t];
        return;
    }
    for (UIView *s in v.subviews) cy_collect(s, out);
}

- (void)setChromeless:(BOOL)c
{
    _chromeless = c;
    if (c) { self.backgroundColor = UIColor.clearColor; self.strokeColor = nil; }
}
- (void)setStrokeColor:(UIColor *)c { _strokeColor = c; cy_stroke(self, c); }
- (void)didMoveToWindow { [super didMoveToWindow]; cy_stroke(self, self.strokeColor); }

- (void)setEnabled:(BOOL)enabled
{
    [super setEnabled:enabled];
    self.accessibilityTraits = enabled ? UIAccessibilityTraitButton : (UIAccessibilityTraitButton | UIAccessibilityTraitNotEnabled);
}

- (void)fire { CYHaptic(); if (self.action) self.action(); }

- (BOOL)accessibilityActivate { [self fire]; return YES; }

- (void)setHighlighted:(BOOL)h
{
    [super setHighlighted:h];
    if (UIAccessibilityIsReduceMotionEnabled()) { self.alpha = h ? 0.7 : 1.0; return; }
    CYAnimate(h ? 0.18 : 0.35, ^{
        self.transform = h ? CGAffineTransformMakeScale(0.97, 0.97) : CGAffineTransformIdentity;
        self.subviews.firstObject.alpha = h ? 0.75 : 1.0;
    });
}

@end

#pragma mark - Hero

@implementation CYHeroView {
    CAGradientLayer *_glowA, *_glowB;
    CAShapeLayer *_rings;
    CAShapeLayer *_orbit;
}

static CAGradientLayer *cy_glow(void)
{
    CAGradientLayer *g = [CAGradientLayer layer];
    g.type = kCAGradientLayerRadial;
    g.startPoint = CGPointMake(0.5, 0.5);
    g.endPoint = CGPointMake(1.0, 1.0);
    return g;
}

- (instancetype)initWithFrame:(CGRect)frame
{
    if (!(self = [super initWithFrame:frame])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.backgroundColor = CYColorHex(0x0C1113);
    cy_round(self, 30);
    self.clipsToBounds = YES;
    self.layer.borderWidth = 1;
    self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.10].CGColor;
    _focus = CGPointMake(0.86, 0.16);
    _glowA = cy_glow();
    _glowB = cy_glow();
    _rings = [CAShapeLayer layer];
    _rings.fillColor = UIColor.clearColor.CGColor;
    _rings.strokeColor = [UIColor colorWithWhite:1 alpha:0.09].CGColor;
    _rings.lineWidth = 1;
    _orbit = [CAShapeLayer layer];
    _orbit.fillColor = UIColor.clearColor.CGColor;
    _orbit.lineWidth = 1.5;
    _orbit.lineCap = kCALineCapRound;
    _orbit.strokeEnd = 0.22;
    for (CALayer *l in @[ _glowB, _glowA, _rings, _orbit ]) [self.layer addSublayer:l];
    self.glowColor = CYColorHex(0x3DF2DC);
    return self;
}

- (void)setGlowColor:(UIColor *)glow
{
    _glowColor = glow;
    UIColor *c = [glow resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]];
    CGFloat h = 0, s = 0, b = 0, a = 0;
    [c getHue:&h saturation:&s brightness:&b alpha:&a];
    UIColor *second = [UIColor colorWithHue:fmod(h + 0.14, 1.0) saturation:MAX(s, 0.6) brightness:0.85 alpha:1];
    _glowA.colors = @[ (id)[c colorWithAlphaComponent:0.42].CGColor, (id)[c colorWithAlphaComponent:0].CGColor ];
    _glowB.colors = @[ (id)[second colorWithAlphaComponent:0.30].CGColor, (id)[second colorWithAlphaComponent:0].CGColor ];
    _orbit.strokeColor = [c colorWithAlphaComponent:0.85].CGColor;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    CGSize z = self.bounds.size;
    if (z.width < 1 || z.height < 1) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGPoint f = CGPointMake(z.width * _focus.x, z.height * _focus.y);
    CGFloat r = MAX(220, MIN(z.width, 520) * 0.75);
    _glowA.bounds = CGRectMake(0, 0, r * 1.6, r * 1.6);
    _glowA.position = f;
    _glowB.bounds = CGRectMake(0, 0, r * 1.5, r * 1.5);
    _glowB.position = CGPointMake(z.width * (1 - _focus.x), z.height * 1.05);
    UIBezierPath *p = [UIBezierPath bezierPath];
    for (int i = 1; i <= 7; i++) {
        CGFloat rr = 22 + i * 30;
        [p appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(f.x - rr, f.y - rr, rr * 2, rr * 2)]];
    }
    _rings.frame = self.bounds;
    _rings.path = p.CGPath;
    CGFloat o = 112;
    _orbit.bounds = CGRectMake(0, 0, o * 2, o * 2);
    _orbit.position = f;
    _orbit.path = [UIBezierPath bezierPathWithOvalInRect:_orbit.bounds].CGPath;
    [CATransaction commit];
}

- (void)didMoveToWindow
{
    [super didMoveToWindow];
    [_orbit removeAllAnimations];
    [_glowB removeAllAnimations];
    if (!self.window || UIAccessibilityIsReduceMotionEnabled()) return;
    CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    spin.fromValue = @0; spin.toValue = @(M_PI * 2);
    spin.duration = 14; spin.repeatCount = HUGE_VALF;
    spin.removedOnCompletion = NO;
    [_orbit addAnimation:spin forKey:@"spin"];
    CABasicAnimation *drift = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
    drift.fromValue = @(-20); drift.toValue = @60;
    drift.duration = 9; drift.autoreverses = YES; drift.repeatCount = HUGE_VALF;
    drift.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    drift.removedOnCompletion = NO;
    [_glowB addAnimation:drift forKey:@"drift"];
}

@end

#pragma mark - States

@implementation CYStateView {
    UIStackView *_stack;
    UIImageView *_icon;
    UIView *_halo;
    UILayoutGuide *_room;
    NSLayoutConstraint *_clearance;
}

+ (instancetype)stateWithSymbol:(NSString *)symbol title:(NSString *)title message:(NSString *)message
{
    CYStateView *v = [self new];
    [v buildSymbol:symbol title:title message:message];
    return v;
}

+ (instancetype)loadingWithTitle:(NSString *)title
{
    return [self stateWithSymbol:nil title:title message:nil];
}

+ (instancetype)errorWithTitle:(NSString *)title message:(NSString *)message
{
    CYStateView *v = [self stateWithSymbol:@"exclamationmark.triangle" title:title message:message];
    v.tone = CYColorDanger();
    return v;
}

- (void)buildSymbol:(NSString *)symbol title:(NSString *)title message:(NSString *)message
{
    _halo = [UIView new];
    _halo.layer.cornerRadius = 40;
    CYFixedSize(_halo, 80, 80);
    UIView *inner;
    if (symbol) {
        _icon = CYSymbolView(symbol, 30, nil);
        inner = _icon;
    } else {
        UIActivityIndicatorView *spin = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
        spin.color = CYColorAccent();
        [spin startAnimating];
        inner = spin;
    }
    inner.translatesAutoresizingMaskIntoConstraints = NO;
    [_halo addSubview:inner];
    [NSLayoutConstraint activateConstraints:@[
        [inner.centerXAnchor constraintEqualToAnchor:_halo.centerXAnchor],
        [inner.centerYAnchor constraintEqualToAnchor:_halo.centerYAnchor],
    ]];
    self.tone = CYColorAccent();

    UILabel *t = CYLabel(title, CYFontDisplay(19), CYColorInk(), 0);
    t.textAlignment = NSTextAlignmentCenter;
    _stack = CYVStack(10, @[ _halo, t ]);
    _stack.alignment = UIStackViewAlignmentCenter;
    [_stack setCustomSpacing:20 afterView:_halo];
    if (message.length) {
        UILabel *m = CYLabel(message, CYFontText(15, UIFontWeightRegular), CYColorInkSecondary(), 0);
        m.textAlignment = NSTextAlignmentCenter;
        [_stack addArrangedSubview:m];
    }
    _stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_stack];
    UILayoutGuide *g = self.safeAreaLayoutGuide;
    // Centred in what the keyboard leaves free.
    _room = [UILayoutGuide new];
    [self addLayoutGuide:_room];
    UIView *probe = [UIView new];   // makes a moving keyboard relayout this view
    probe.translatesAutoresizingMaskIntoConstraints = NO;
    probe.userInteractionEnabled = NO;
    [self addSubview:probe];
    [NSLayoutConstraint activateConstraints:@[
        [probe.topAnchor constraintEqualToAnchor:_room.topAnchor],
        [probe.bottomAnchor constraintEqualToAnchor:_room.bottomAnchor],
        [probe.leadingAnchor constraintEqualToAnchor:_room.leadingAnchor],
        [probe.widthAnchor constraintEqualToConstant:0],
    ]];
    NSLayoutConstraint *top = [_stack.topAnchor constraintGreaterThanOrEqualToAnchor:_room.topAnchor constant:16];
    NSLayoutConstraint *bottom = [_stack.bottomAnchor constraintLessThanOrEqualToAnchor:_room.bottomAnchor constant:-16];
    NSLayoutConstraint *mid = [_stack.centerYAnchor constraintEqualToAnchor:_room.centerYAnchor];
    _clearance = [_room.topAnchor constraintEqualToAnchor:g.topAnchor];
    top.priority = 760; bottom.priority = 750; mid.priority = 700;
    [NSLayoutConstraint activateConstraints:@[
        _clearance,
        [_room.bottomAnchor constraintEqualToAnchor:self.keyboardLayoutGuide.topAnchor],
        [_room.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],
        [_room.trailingAnchor constraintEqualToAnchor:g.trailingAnchor],
        [_stack.centerXAnchor constraintEqualToAnchor:g.centerXAnchor],
        [_stack.widthAnchor constraintLessThanOrEqualToConstant:320],
        [_stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:g.leadingAnchor constant:28],
        top, bottom, mid,
    ]];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    CGFloat room = _room.layoutFrame.size.height;
    BOOL cramped = room > 1 && room < 320;
    if (_halo.hidden != cramped) {
        _halo.hidden = cramped;
        [super layoutSubviews];
    }
}

- (void)setTopClearance:(CGFloat)c { _topClearance = c; _clearance.constant = c; }

- (void)setTone:(UIColor *)tone
{
    _tone = tone;
    _icon.tintColor = tone;
    _halo.backgroundColor = CYColorWash(tone);
}

- (void)setActionTitle:(NSString *)title symbol:(NSString *)symbol action:(void (^)(void))action
{
    [_stack setCustomSpacing:22 afterView:_stack.arrangedSubviews.lastObject];
    [_stack addArrangedSubview:CYButton(title, symbol, CYButtonKindPrimary, action)];
}

- (void)setHidden:(BOOL)hidden
{
    BOOL appearing = self.hidden && !hidden;
    [super setHidden:hidden];
    if (appearing && self.window) {
        CYReveal(@[ _stack ]);
        [_icon addSymbolEffect:[NSSymbolBounceEffect effect]];
    }
}

@end

#pragma mark - Motion

void CYAnimate(NSTimeInterval duration, void (^changes)(void))
{
    if (UIAccessibilityIsReduceMotionEnabled()) { changes(); return; }
    [UIView animateWithSpringDuration:duration bounce:0.15 initialSpringVelocity:0 delay:0
                              options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                           animations:changes completion:nil];
}

void CYReveal(NSArray<UIView *> *views)
{
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    NSUInteger i = 0;
    for (UIView *v in views) {
        CGFloat target = v.alpha;
        v.alpha = 0;
        v.transform = CGAffineTransformMakeTranslation(0, 14);
        [UIView animateWithSpringDuration:0.55 bounce:0.1 initialSpringVelocity:0 delay:0.05 * MIN(i, 8)
                                  options:UIViewAnimationOptionAllowUserInteraction
                               animations:^{ v.alpha = target; v.transform = CGAffineTransformIdentity; }
                               completion:nil];
        i++;
    }
}

void CYCrossfade(UIView *view, void (^changes)(void))
{
    if (!view.window || UIAccessibilityIsReduceMotionEnabled()) { changes(); return; }
    [UIView transitionWithView:view duration:0.22
                       options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction
                    animations:changes completion:nil];
}

void CYHaptic(void)
{
    static UIImpactFeedbackGenerator *g;
    if (!g) g = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [g impactOccurred];
}

#pragma mark - Tables

void CYStyleTable(UITableView *table)
{
    table.backgroundColor = CYColorCanvas();
    table.separatorColor = CYColorHairline();
    table.cellLayoutMarginsFollowReadableWidth = YES;
    table.sectionHeaderTopPadding = 0;
}

void CYSetTableMargins(UITableView *table, CGFloat leading, CGFloat trailing)
{
    table.preservesSuperviewLayoutMargins = NO;
    table.insetsLayoutMarginsFromSafeArea = YES;
    table.cellLayoutMarginsFollowReadableWidth = NO;
    NSDirectionalEdgeInsets m = table.directionalLayoutMargins;
    if (fabs(m.leading - leading) < 0.5 && fabs(m.trailing - trailing) < 0.5) return;
    m.leading = leading; m.trailing = trailing;
    table.directionalLayoutMargins = m;
}

void CYFitTableColumn(UITableView *table)
{
    UIEdgeInsets safe = table.safeAreaInsets;
    CGFloat room = table.bounds.size.width - safe.left - safe.right;
    if (room < 1) return;
    CGFloat side = MAX(kCYGutter, floor((room - 680) / 2));
    CYSetTableMargins(table, side, side);
}

void CYStyleCell(UITableViewCell *cell)
{
    cell.backgroundColor = CYColorSurface();
}

void CYStyleListContent(UIListContentConfiguration *c)
{
    c.imageProperties.reservedLayoutSize = CGSizeMake(40, 40);
    c.imageProperties.maximumSize = CGSizeMake(40, 40);
    c.imageToTextPadding = 14;
    c.textProperties.font = CYFontTitle(16);
    c.textProperties.color = CYColorInk();
    c.secondaryTextProperties.color = CYColorInkSecondary();
    c.secondaryTextProperties.font = CYFontText(13.5, UIFontWeightRegular);
    c.textToSecondaryTextVerticalPadding = 3;
    NSDirectionalEdgeInsets m = c.directionalLayoutMargins;
    m.top = 13; m.bottom = 13;
    c.directionalLayoutMargins = m;
}

void CYFitTableEdgeView(UITableView *table, UIView *view, BOOL header)
{
    UIView *current = header ? table.tableHeaderView : table.tableFooterView;
    if (!view) {
        if (header) table.tableHeaderView = nil; else table.tableFooterView = nil;
        return;
    }
    CGFloat w = table.bounds.size.width;
    if (w < 1) w = table.window.bounds.size.width;
    if (w < 1) w = 390;
    CGFloat h = ceil([view systemLayoutSizeFittingSize:CGSizeMake(w, 0)
                         withHorizontalFittingPriority:UILayoutPriorityRequired
                               verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height);
    if (current == view && fabs(view.frame.size.height - h) < 0.5 && fabs(view.frame.size.width - w) < 0.5) return;
    view.frame = CGRectMake(0, 0, w, h);
    if (header) table.tableHeaderView = view; else table.tableFooterView = view;
}

#pragma mark - Adaptive layout

BOOL CYIsWide(UIView *view)
{
    CGRect safe = UIEdgeInsetsInsetRect(view.bounds, view.safeAreaInsets);
    UITraitCollection *t = view.traitCollection;
    if (t.horizontalSizeClass == UIUserInterfaceSizeClassRegular) return safe.size.width >= 620;
    // A compact size class can still be wide in landscape.
    return safe.size.width >= 700 && safe.size.width > safe.size.height;
}

CGRect CYFoldRect(UIView *view, BOOL activeOnly)
{
#if __has_include(<UIKit/UIViewReservedRegion.h>)
    if (@available(iOS 27.1, *)) {
        UIViewReservedRegionQueryOptions o = activeOnly ? UIViewReservedRegionQueryOptionsNone
                                                        : UIViewReservedRegionQueryOptionsIncludeInactive;
        for (UIViewReservedRegion *r in [view reservedRegionsOfKind:[UIViewReservedRegionKind divisionRegionKind] options:o]) {
            CGRect f = r.frame;
            if (f.size.height > f.size.width && f.size.height > view.bounds.size.height * 0.5) return f;
        }
    }
#endif
    return CGRectNull;
}

void CYPaneRects(UIView *view, CGRect area, CGFloat gap, CGFloat fraction, CGRect *leading, CGRect *trailing)
{
    BOOL rtl = view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat mid = CGRectGetMinX(area) + area.size.width * (rtl ? 1 - fraction : fraction);
    CGRect fold = CYFoldRect(view, NO);
    if (!CGRectIsNull(fold)) {
        CGFloat x = CGRectGetMidX(fold);
        if (x - CGRectGetMinX(area) > 260 && CGRectGetMaxX(area) - x > 260) {
            mid = x;
            if (!CGRectIsNull(CYFoldRect(view, YES))) gap = MAX(gap, fold.size.width);
        }
    }
    CGFloat leftW = floor(mid - gap / 2 - CGRectGetMinX(area));
    CGRect left = CGRectMake(CGRectGetMinX(area), area.origin.y, leftW, area.size.height);
    CGFloat rx = CGRectGetMaxX(left) + gap;
    CGRect right = CGRectMake(rx, area.origin.y, CGRectGetMaxX(area) - rx, area.size.height);
    *leading = rtl ? right : left;
    *trailing = rtl ? left : right;
}

void CYObserveHinge(UIView *view, void (^changed)(void))
{
#if __has_include(<UIKit/UIHingeInteraction.h>)
    if (@available(iOS 27.1, *)) {
        __block NSInteger last = -1;
        __weak UIView *weakView = view;
        [view addInteraction:[[UIHingeInteraction alloc] initWithUpdateHandler:^(UIHingeInteraction *_, UIHingeInteractionUpdate *u) {
            NSInteger status = u.hinge ? u.hinge.status : 0;
            if (status == last) return;
            last = status;
            [weakView setNeedsLayout];
            dispatch_async(dispatch_get_main_queue(), changed);
        }]];
    }
#endif
}
