//
//  layout_editor.m
//

#import "layout_editor.h"
#import "../SettingsViewController.h"
#import "sbcustomizer.h"
#import "darksword_layout.h"
#import "remote_objc.h"
#include <math.h>
#include <stdio.h>
#import "../LogTextView.h"

static const LayoutEditorFieldInfo kFields[LayoutEditorFieldCount] = {
    [LayoutEditorCols]           = { "Home columns",      "",   3,  7,   4 },
    [LayoutEditorRows]           = { "Home rows",         "",   4,  8,   6 },
    [LayoutEditorDockIcons]      = { "Dock icons",        "",   4,  7,   4 },
    [LayoutEditorLeft]           = { "Home extra left",   "pt", 0,  300, 0 },
    [LayoutEditorRight]          = { "Home extra right",  "pt", 0,  300, 0 },
    [LayoutEditorTop]            = { "Home extra top",    "pt", 0,  400, 0 },
    [LayoutEditorBottom]         = { "Home extra bottom", "pt", 0,  400, 0 },
    [LayoutEditorDockLeft]       = { "Dock extra left",   "pt", 0,  200, 0 },
    [LayoutEditorDockRight]      = { "Dock extra right",  "pt", 0,  200, 0 },
    [LayoutEditorHomeScale]      = { "Home icon scale",   "%",  25, 250, 100 },
    [LayoutEditorDockScale]      = { "Dock icon scale",   "%",  25, 250, 100 },
    // Kept narrow: widgets render their own content at this size.
    [LayoutEditorWidgetScale]    = { "Widget scale",      "%",  50, 120, 100 },
    [LayoutEditorLandscapeCols]  = { "Landscape columns", "",   3,  10,  6 },
    [LayoutEditorLandscapeRows]  = { "Landscape rows",    "",   3,  8,   5 },
    [LayoutEditorFirstPageIcons] = { "First page icons",  "",   12, 49,  20 },
    [LayoutEditorOtherPageIcons] = { "Other page icons",  "",   12, 49,  25 },
    [LayoutEditorBannerFontSize] = { "Font size",         "pt", kLayoutBannerFontMin, kLayoutBannerFontMax, kLayoutBannerFontStock },
    [LayoutEditorBannerTop]      = { "Distance from top", "pt", kLayoutBannerTopMin, kLayoutBannerTopMax, kLayoutBannerTopStock },
    [LayoutEditorBoxOpacity]     = { "Opacity",           "%",  kLayoutBoxOpacityMin, kLayoutBoxOpacityMax, kLayoutBoxOpacityStock },
    [LayoutEditorBoxRadius]      = { "Corner radius",     "pt", kLayoutBoxRadiusMin, kLayoutBoxRadiusMax, kLayoutBoxRadiusStock },
    [LayoutEditorBoxPadding]     = { "Padding",           "pt", kLayoutBoxPaddingMin, kLayoutBoxPaddingMax, kLayoutBoxPaddingStock },
    [LayoutEditorBadgeScale]     = { "Badge scale",       "%",  25, 250, 100 },
};

// Declared in SettingsViewController.h; only the editor uses them.
NSString * const kSettingsLayoutEditorBannerEnabled = @"LayoutEditorBannerEnabled";
NSString * const kSettingsLayoutEditorBannerText = @"LayoutEditorBannerText";
NSString * const kSettingsLayoutEditorBannerFontSize = @"LayoutEditorBannerFontSize";
NSString * const kSettingsLayoutEditorBannerTopOffset = @"LayoutEditorBannerTopOffset";
NSString * const kSettingsLayoutEditorBoxEnabled = @"LayoutEditorBoxEnabled";
NSString * const kSettingsLayoutEditorBoxOpacity = @"LayoutEditorBoxOpacity";
NSString * const kSettingsLayoutEditorBoxCornerRadius = @"LayoutEditorBoxCornerRadius";
NSString * const kSettingsLayoutEditorBoxPadding = @"LayoutEditorBoxPadding";
NSString * const kSettingsLayoutEditorBoxStyle = @"LayoutEditorBoxStyle";
NSString * const kSettingsLayoutEditorBadgeScalePct = @"LayoutEditorBadgeScalePct";
NSString * const kSettingsLayoutEditorBadgeSyncsWithAppScale = @"LayoutEditorBadgeSyncsWithAppScale";

static NSString * const kPerScreen = @"LayoutEditorPerScreen";
static NSString * const kWidgetScale = @"LayoutEditorWidgetScalePct";
static NSString * const kWidgetSize = @"LayoutEditorWidgetGridSize";

static NSString *field_key(int field)
{
    switch ((LayoutEditorField)field) {
        case LayoutEditorCols:           return kSettingsSBCCols;
        case LayoutEditorRows:           return kSettingsSBCRows;
        case LayoutEditorDockIcons:      return kSettingsSBCDockIcons;
        case LayoutEditorLeft:           return kSettingsLayoutHomeExtraLeft;
        case LayoutEditorRight:          return kSettingsLayoutHomeExtraRight;
        case LayoutEditorTop:            return kSettingsLayoutHomeExtraTop;
        case LayoutEditorBottom:         return kSettingsLayoutHomeExtraBottom;
        case LayoutEditorDockLeft:       return kSettingsLayoutDockExtraLeft;
        case LayoutEditorDockRight:      return kSettingsLayoutDockExtraRight;
        case LayoutEditorHomeScale:      return kSettingsLayoutHomeScalePct;
        case LayoutEditorDockScale:      return kSettingsLayoutDockScalePct;
        case LayoutEditorWidgetScale:    return kWidgetScale;
        case LayoutEditorLandscapeCols:  return kSettingsSBCLandscapeCols;
        case LayoutEditorLandscapeRows:  return kSettingsSBCLandscapeRows;
        case LayoutEditorFirstPageIcons: return kSettingsSBCFirstPageIcons;
        case LayoutEditorOtherPageIcons: return kSettingsSBCOtherPageIcons;
        case LayoutEditorBannerFontSize: return kSettingsLayoutEditorBannerFontSize;
        case LayoutEditorBannerTop:      return kSettingsLayoutEditorBannerTopOffset;
        case LayoutEditorBoxOpacity:     return kSettingsLayoutEditorBoxOpacity;
        case LayoutEditorBoxRadius:      return kSettingsLayoutEditorBoxCornerRadius;
        case LayoutEditorBoxPadding:     return kSettingsLayoutEditorBoxPadding;
        case LayoutEditorBadgeScale:     return kSettingsLayoutEditorBadgeScalePct;
        case LayoutEditorFieldCount: break;
    }
    return nil;
}

// Suffix of the per-screen key; nil for values both screens share.
static NSString *screen_suffix(int field)
{
    switch ((LayoutEditorField)field) {
        case LayoutEditorCols:        return @"Cols";
        case LayoutEditorRows:        return @"Rows";
        case LayoutEditorLeft:        return @"HomeExtraLeft";
        case LayoutEditorRight:       return @"HomeExtraRight";
        case LayoutEditorTop:         return @"HomeExtraTop";
        case LayoutEditorBottom:      return @"HomeExtraBottom";
        case LayoutEditorDockLeft:    return @"DockExtraLeft";
        case LayoutEditorDockRight:   return @"DockExtraRight";
        case LayoutEditorHomeScale:   return @"HomeScalePct";
        case LayoutEditorDockScale:   return @"DockScalePct";
        case LayoutEditorWidgetScale: return @"WidgetScalePct";
        default: return nil;
    }
}

static NSString *screen_key(LayoutPosture posture, int field)
{
    NSString *suffix = screen_suffix(field);
    if (!suffix) return nil;
    return [(posture == LayoutPostureUnfolded ? @"LayoutEditorUnfolded" : @"LayoutEditorFolded")
            stringByAppendingString:suffix];
}

bool layout_editor_field_per_screen(LayoutEditorField field)
{
    return screen_suffix(field) != nil;
}

const char *layout_editor_widget_size_title(LayoutWidgetSize size)
{
    switch (size) {
        case LayoutWidgetSmall:  return "2×2";
        case LayoutWidgetMedium: return "4×2";
        case LayoutWidgetLarge:  return "4×4";
        default: return "Keep";
    }
}

const char *layout_editor_box_style_title(LayoutBoxStyle style)
{
    switch (style) {
        case LayoutBoxFrosted: return "Frosted Glass";
        case LayoutBoxLiquid:  return "Liquid Glass";
        default: return "Fixed";
    }
}

static int clamp_field(int field, double value)
{
    LayoutEditorFieldInfo info = kFields[field];
    if (!isfinite(value)) return info.stock;
    return (int)lround(fmin(fmax(value, info.min), info.max));
}

LayoutEditorFieldInfo layout_editor_field_info(LayoutEditorField field)
{
    return kFields[(field >= 0 && field < LayoutEditorFieldCount) ? field : 0];
}

int layout_editor_badge_scale(LayoutEditorConfig c)
{
    return c.value[c.badgeSync ? LayoutEditorHomeScale : LayoutEditorBadgeScale];
}

LayoutEditorConfig layout_editor_stock_config(void)
{
    LayoutEditorConfig c = {0};
    for (int i = 0; i < LayoutEditorFieldCount; i++) c.value[i] = kFields[i].stock;
    c.autoDock = true;   // SBCustomizer's default
    c.badgeSync = true;
    return c;
}

LayoutEditorConfig layout_editor_clamped(LayoutEditorConfig c)
{
    for (int i = 0; i < LayoutEditorFieldCount; i++) c.value[i] = clamp_field(i, c.value[i]);
    // Same rule as the SBCustomizer page: hiding labels turns Dock labels off.
    if (c.hideLabels) c.dockLabels = false;
    if (c.boxStyle < LayoutBoxFixed || c.boxStyle >= LayoutBoxStyleCount) c.boxStyle = LayoutBoxFixed;
    if (c.widgetSize < LayoutWidgetKeep || c.widgetSize >= LayoutWidgetSizeCount) c.widgetSize = LayoutWidgetKeep;
    return c;
}

LayoutEditorConfig layout_editor_load(void)
{
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    LayoutEditorConfig c = {0};
    for (int i = 0; i < LayoutEditorFieldCount; i++) {
        NSInteger v = [d integerForKey:field_key(i)];
        // Home Layout Extras reads a scale of 0 as 100%; other unset values
        // whose range starts above 0 take their default too.
        if (v <= 0 && kFields[i].min > 0) v = kFields[i].stock;
        // Banner and box values accept 0, so only a missing one is unset.
        if (i >= LayoutEditorBannerFontSize && ![d objectForKey:field_key(i)]) v = kFields[i].stock;
        c.value[i] = clamp_field(i, (double)v);
    }
    c.hideLabels = [d boolForKey:kSettingsSBCHideLabels];
    c.dockLabels = [d boolForKey:kSettingsSBCDockLabels] && !c.hideLabels;
    c.landscape = [d boolForKey:kSettingsSBCLandscapeEnabled];
    c.arrangePages = [d boolForKey:kSettingsSBCArrangePages];
    c.autoDock = [d boolForKey:kSettingsSBCAutoDockApp];
    c.badgeSync = ![d objectForKey:kSettingsLayoutEditorBadgeSyncsWithAppScale] ||
                  [d boolForKey:kSettingsLayoutEditorBadgeSyncsWithAppScale];
    c.banner = [d boolForKey:kSettingsLayoutEditorBannerEnabled];
    c.box = [d boolForKey:kSettingsLayoutEditorBoxEnabled];
    NSInteger style = [d integerForKey:kSettingsLayoutEditorBoxStyle];
    c.boxStyle = style >= 0 && style < LayoutBoxStyleCount ? (LayoutBoxStyle)style : LayoutBoxFixed;
    c.widgetSize = (LayoutWidgetSize)[d integerForKey:kWidgetSize];
    return layout_editor_clamped(c);
}

void layout_editor_save(LayoutEditorConfig c)
{
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    c = layout_editor_clamped(c);
    for (int i = 0; i < LayoutEditorFieldCount; i++) [d setInteger:c.value[i] forKey:field_key(i)];
    [d setBool:c.hideLabels forKey:kSettingsSBCHideLabels];
    [d setBool:c.dockLabels forKey:kSettingsSBCDockLabels];
    [d setBool:c.landscape forKey:kSettingsSBCLandscapeEnabled];
    [d setBool:c.arrangePages forKey:kSettingsSBCArrangePages];
    [d setBool:c.autoDock forKey:kSettingsSBCAutoDockApp];
    [d setBool:c.badgeSync forKey:kSettingsLayoutEditorBadgeSyncsWithAppScale];
    [d setBool:c.banner forKey:kSettingsLayoutEditorBannerEnabled];
    [d setBool:c.box forKey:kSettingsLayoutEditorBoxEnabled];
    [d setInteger:c.boxStyle forKey:kSettingsLayoutEditorBoxStyle];
    [d setInteger:c.widgetSize forKey:kWidgetSize];
}

bool layout_editor_per_screen(void)
{
    return [NSUserDefaults.standardUserDefaults boolForKey:kPerScreen];
}

void layout_editor_set_per_screen(bool on)
{
    [NSUserDefaults.standardUserDefaults setBool:on forKey:kPerScreen];
}

LayoutEditorConfig layout_editor_load_screen(LayoutPosture posture)
{
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    LayoutEditorConfig c = layout_editor_load();
    for (int i = 0; i < LayoutEditorFieldCount; i++) {
        NSString *key = screen_key(posture, i);
        if (key && [d objectForKey:key]) c.value[i] = clamp_field(i, (double)[d integerForKey:key]);
    }
    return c;
}

void layout_editor_save_screen(LayoutPosture posture, LayoutEditorConfig c)
{
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    c = layout_editor_clamped(c);
    for (int i = 0; i < LayoutEditorFieldCount; i++) {
        NSString *key = screen_key(posture, i);
        if (key) [d setInteger:c.value[i] forKey:key];
    }
}

NSString *layout_editor_default_dock_app(void)
{
    return @"com.fouadraheb.watusi";
}

NSString *layout_editor_dock_app(void)
{
    return [NSUserDefaults.standardUserDefaults stringForKey:kSettingsSBCDockAppBundleID] ?: @"";
}

void layout_editor_set_dock_app(NSString *bundleID)
{
    NSString *clean = [bundleID stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    [NSUserDefaults.standardUserDefaults setObject:clean ?: @"" forKey:kSettingsSBCDockAppBundleID];
}

NSString *layout_editor_default_banner_text(void)
{
    return @"Welcome";
}

NSString *layout_editor_clean_banner_text(NSString *text)
{
    NSString *line = [[(text ?: @"") componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]
                      componentsJoinedByString:@" "];
    line = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (line.length > kLayoutBannerMaxLength) {
        // Whole characters only: half a surrogate pair has no UTF-8 form.
        NSRange cut = [line rangeOfComposedCharacterSequenceAtIndex:kLayoutBannerMaxLength];
        line = [line substringToIndex:cut.location];
    }
    return line;
}

NSString *layout_editor_banner_text(void)
{
    NSString *saved = [NSUserDefaults.standardUserDefaults stringForKey:kSettingsLayoutEditorBannerText];
    return saved ? layout_editor_clean_banner_text(saved) : layout_editor_default_banner_text();
}

void layout_editor_set_banner_text(NSString *text)
{
    [NSUserDefaults.standardUserDefaults setObject:layout_editor_clean_banner_text(text)
                                            forKey:kSettingsLayoutEditorBannerText];
}

#pragma mark - Apply

static LayoutScreenValues screen_values(LayoutEditorConfig c)
{
    const int *v = c.value;
    return (LayoutScreenValues){
        .cols = v[LayoutEditorCols], .rows = v[LayoutEditorRows],
        .left = v[LayoutEditorLeft], .right = v[LayoutEditorRight],
        .top = v[LayoutEditorTop], .bottom = v[LayoutEditorBottom],
        .dockLeft = v[LayoutEditorDockLeft], .dockRight = v[LayoutEditorDockRight],
        .homeScale = v[LayoutEditorHomeScale] / 100.0,
        .dockScale = v[LayoutEditorDockScale] / 100.0,
        .widgetScale = v[LayoutEditorWidgetScale] / 100.0,
        .badgeScale = layout_editor_badge_scale(c) / 100.0,
    };
}

static bool apply_grid(LayoutEditorConfig c, int landscapeCols, int landscapeRows)
{
    const int *v = c.value;
    return sbcustomizer_apply_in_session(v[LayoutEditorDockIcons],
                                         v[LayoutEditorCols],
                                         v[LayoutEditorRows],
                                         landscapeCols, landscapeRows,
                                         c.hideLabels,
                                         c.arrangePages,
                                         v[LayoutEditorFirstPageIcons],
                                         v[LayoutEditorOtherPageIcons],
                                         c.autoDock,
                                         layout_editor_dock_app().UTF8String);
}

// Widget resizing rewrites the saved Home Screen, so it runs once per request.
static void resize_widgets_once(const LayoutScreens *screens, LayoutEditorConfig c)
{
    if (c.widgetSize == LayoutWidgetKeep) return;
    [NSUserDefaults.standardUserDefaults setInteger:LayoutWidgetKeep forKey:kWidgetSize];
    uint32_t settle = r_settle_us(0);
    layout_screens_resize_widgets(screens, c.widgetSize, c.value[LayoutEditorCols], c.value[LayoutEditorRows]);
    r_settle_us(settle);
}

// Last, once the pages have their final geometry. Decoration only: a failure
// here never fails the apply. After a failed apply the editor isn't marked
// applied, so turning it off wouldn't clean up; leave nothing behind then.
static void apply_decorations(const LayoutScreens *screens, LayoutEditorConfig c, bool layoutOK)
{
    const int *v = c.value;
    NSString *text = layout_editor_banner_text();
    LayoutBannerBox values = {
        .banner = layoutOK && c.banner, .box = layoutOK && c.box,
        .text = text.UTF8String,
        .fontSize = v[LayoutEditorBannerFontSize], .top = v[LayoutEditorBannerTop],
        .style = c.boxStyle, .opacity = v[LayoutEditorBoxOpacity] / 100.0,
        .radius = v[LayoutEditorBoxRadius], .padding = v[LayoutEditorBoxPadding],
        .labels = !c.hideLabels,
    };
    if (!layoutOK && (c.banner || c.box))
        log_user("[LAYOUT-EDITOR] Skipped the banner and background box because the layout didn't apply.\n");
    uint32_t settle = r_settle_us(0);
    bool ok = layout_banner_box_apply(screens, &values);
    r_settle_us(settle);
    if (!ok) log_user("[LAYOUT-EDITOR] The banner or background box couldn't be updated on every page.\n");
}

// After the rebuild, so the Dock has its final transform. Like the
// decorations, a failure here never fails the apply and nothing is left
// behind when the layout itself failed.
static void apply_badges(const LayoutScreens *screens, const LayoutScreenValues *values, bool layoutOK)
{
    if (!screens) {
        if (fabs(values[0].badgeScale - 1.0) > 0.001)
            log_user("[LAYOUT-EDITOR] Badge scale was skipped because the Home Screen layout wasn't found.\n");
        return;
    }
    LayoutScreenValues v[LayoutPostureCount] = { values[0], values[1] };
    if (!layoutOK) for (int i = 0; i < LayoutPostureCount; i++) v[i].badgeScale = v[i].dockScale = 1.0;
    uint32_t settle = r_settle_us(0);
    bool ok = layout_screens_scale_badges(screens, v);
    r_settle_us(settle);
    if (!ok) log_user("[LAYOUT-EDITOR] Badge scale couldn't be updated everywhere.\n");
}

// values[0] and values[1] are the folded and unfolded sets.
static bool apply_configs(LayoutEditorConfig configs[LayoutPostureCount], bool perScreen)
{
    if (settings_tweak_is_applied(kSettingsSBCHideLabels)) layout_screens_note_labels_hidden();
    uint32_t settle = r_settle_us(0);
    LayoutScreens screens;
    bool found = layout_screens_discover(&screens);
    r_settle_us(settle);

    LayoutPosture active = found ? screens.active : LayoutPostureFolded;
    LayoutEditorConfig c = configs[active];
    LayoutScreenValues values[LayoutPostureCount] = { screen_values(configs[0]), screen_values(configs[1]) };
    if (perScreen)
        log_user("[LAYOUT-EDITOR] Using the %s layout.\n", active == LayoutPostureUnfolded ? "unfolded" : "folded");
    // Before the grid changes, while every page still uses the main layout.
    if (found) resize_widgets_once(&screens, c);

    if (found && screens.count == 2) {
        // Dock size, Dock app, shared page capacity and arrangement. The Duo
        // uses the same grid in both orientations.
        bool gridOK = apply_grid(c, c.value[LayoutEditorCols], c.value[LayoutEditorRows]);
        r_settle_us(0);
        bool extrasOK = layout_screens_apply(&screens, values, c.hideLabels);
        r_settle_us(settle);
        printf("[LAYOUT-EDITOR] two screens grid=%d extras=%d hideLabels=%d\n", gridOK, extrasOK, c.hideLabels);
        apply_badges(&screens, values, gridOK && extrasOK);
        apply_decorations(&screens, c, gridOK && extrasOK);
        return gridOK && extrasOK;
    }

    BOOL landscape = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad && c.landscape;
    bool gridOK = apply_grid(c, landscape ? c.value[LayoutEditorLandscapeCols] : 0,
                                landscape ? c.value[LayoutEditorLandscapeRows] : 0);
    LayoutScreenValues one[LayoutPostureCount] = { values[active], values[active] };
    NSInteger major = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
    // Before the spacing step, whose rebuild makes these changes visible.
    if (found) {
        r_settle_us(0);
        layout_screens_set_labels(&screens, c.hideLabels);
        layout_screens_sync_widget_pages(&screens);
        layout_screens_scale_widgets(&screens, one);
        r_settle_us(settle);
    }
    // Spacing is derived from the final grid, so it goes second.
    bool extrasOK = darksword_layout_apply_in_session(one[0].left, one[0].right, one[0].top, one[0].bottom,
                                                      one[0].dockLeft, one[0].dockRight,
                                                      one[0].homeScale, one[0].dockScale);
    if (c.hideLabels) {
        r_settle_us(0);
        if (found && extrasOK && major >= 26) layout_screens_finish_labels(&screens, true);
        else sbcustomizer_hide_home_labels_in_session();
        r_settle_us(settle);
    }
    printf("[LAYOUT-EDITOR] grid=%d extras=%d hideLabels=%d\n", gridOK, extrasOK, c.hideLabels);
    apply_badges(found ? &screens : NULL, one, gridOK && extrasOK);
    apply_decorations(found ? &screens : NULL, c, gridOK && extrasOK);
    return gridOK && extrasOK;
}

bool layout_editor_apply_in_session(int cols, int rows, int dockIcons,
                                    double left, double right, double top, double bottom,
                                    double dockLeft, double dockRight,
                                    double homeScalePct, double dockScalePct,
                                    bool hideLabels)
{
    @synchronized (settings_layout_editor_rc_lock()) {
        if (!settings_layout_editor_session_ready()) return false;

        LayoutEditorConfig c = layout_editor_load();
        c.value[LayoutEditorCols] = cols;
        c.value[LayoutEditorRows] = rows;
        c.value[LayoutEditorDockIcons] = dockIcons;
        c.value[LayoutEditorLeft] = clamp_field(LayoutEditorLeft, left);
        c.value[LayoutEditorRight] = clamp_field(LayoutEditorRight, right);
        c.value[LayoutEditorTop] = clamp_field(LayoutEditorTop, top);
        c.value[LayoutEditorBottom] = clamp_field(LayoutEditorBottom, bottom);
        c.value[LayoutEditorDockLeft] = clamp_field(LayoutEditorDockLeft, dockLeft);
        c.value[LayoutEditorDockRight] = clamp_field(LayoutEditorDockRight, dockRight);
        c.value[LayoutEditorHomeScale] = clamp_field(LayoutEditorHomeScale, homeScalePct);
        c.value[LayoutEditorDockScale] = clamp_field(LayoutEditorDockScale, dockScalePct);
        c.hideLabels = hideLabels;
        c = layout_editor_clamped(c);
        LayoutEditorConfig both[LayoutPostureCount] = { c, c };
        return apply_configs(both, false);
    }
}

bool layout_editor_apply_saved_in_session(void)
{
    if (layout_editor_per_screen()) {
        @synchronized (settings_layout_editor_rc_lock()) {
            if (!settings_layout_editor_session_ready()) return false;
            LayoutEditorConfig both[LayoutPostureCount] = {
                layout_editor_load_screen(LayoutPostureFolded),
                layout_editor_load_screen(LayoutPostureUnfolded),
            };
            return apply_configs(both, true);
        }
    }
    LayoutEditorConfig c = layout_editor_load();
    const int *v = c.value;
    return layout_editor_apply_in_session(v[LayoutEditorCols], v[LayoutEditorRows], v[LayoutEditorDockIcons],
                                          v[LayoutEditorLeft], v[LayoutEditorRight],
                                          v[LayoutEditorTop], v[LayoutEditorBottom],
                                          v[LayoutEditorDockLeft], v[LayoutEditorDockRight],
                                          v[LayoutEditorHomeScale], v[LayoutEditorDockScale],
                                          c.hideLabels);
}

bool layout_editor_restore_in_session(void)
{
    uint32_t settle = r_settle_us(0);
    bool removed = layout_banner_box_remove();
    bool ok = layout_screens_restore() && removed;
    r_settle_us(settle);
    return ok;
}

void layout_editor_remove_decorations_in_session(void)
{
    uint32_t settle = r_settle_us(0);
    if (!layout_banner_box_remove()) printf("[LAYOUT-EDITOR] couldn't remove the banner and box\n");
    if (!layout_screens_restore_badges()) printf("[LAYOUT-EDITOR] couldn't restore the badge scale\n");
    r_settle_us(settle);
}

void layout_editor_verify_decorations_in_session(void)
{
    uint32_t settle = r_settle_us(0);
    if (!layout_banner_box_verify()) printf("[LAYOUT-EDITOR] the banner or box is still missing on some pages\n");
    r_settle_us(settle);
}
