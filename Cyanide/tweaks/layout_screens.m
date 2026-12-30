//
//  layout_screens.m
//
//  iPhone Duo: each built-in display has its own SBWindowScene, with its own
//  home screen controller, icon manager, layout provider and icon views. Both
//  show the same icon model, so margins and sizes can differ per screen while
//  the grid (how many icons a page holds) is shared. SBIconController's
//  iconManager is always the outer screen's, whichever one is in use.
//
//  Widgets (iOS 27.1, see LAYOUT-EDITOR.md):
//   - Scale: setIconImageInfo:forGridSizeClass:orientation: on the layout
//     configuration changes a widget's drawn size and keeps it centred in its
//     cells. setWidgetScaleFactor:forGridSizeClass:orientation: alone has no
//     visible effect; SpringBoard pairs it with the size on the inner screen,
//     so both are set together. additionalWidgetLayoutInsets had no effect.
//   - Grid size: -[SBHIconManager changeSizeOfWidgetIcon:toSizeClass:
//     animated:completionHandler:], the call behind the system's own resize.
//
//  Edit mode: iPhones have a second Home Screen layout configuration,
//  SBIconLocationRootWithWidgets, identical to SBIconLocationRoot when stock.
//  As soon as the two differ in portrait grid or insets, SpringBoard moves
//  pages holding widgets to the second one the next time such a page changes:
//  lifting an icon to drag it, moving or adding icons, or creating a page. That page then laid out in the stock grid
//  and showed labels again. Keeping both configurations equal leaves every
//  page on SBIconLocationRoot, as on a stock device. Nothing runs during
//  editing, so dragging is unaffected.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "layout_screens.h"
#import "darksword_layout.h"
#import "remote_objc.h"
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <sys/sysctl.h>
#import "../LogTextView.h"

typedef struct { double top, left, bottom, right; } LSInsets;
typedef struct { double width, height, scale, radius; } LSInfo;
typedef struct { double width, height; } LSSize;
typedef struct { double x, y, width, height; } LSRect;

enum { kMaxPages = 32, kMaxWidgetResizes = 24 };

static NSString * const kFoundTwoScreens = @"LayoutScreensFoundTwo";
static NSString * const kDirty = @"LayoutScreensDirty";
static NSString * const kWidgetsScaled = @"LayoutScreensWidgetsScaled";
static NSString * const kLabelsHidden = @"LayoutScreensLabelsHidden";
static NSString * const kDockMoved = @"LayoutScreensDockMoved";
static NSString * const kBadgesScaled = @"LayoutScreensBadgesScaled";

static const char * const kWidgetClasses[] = {
    "SBHIconGridSizeClassSmall", "SBHIconGridSizeClassMedium",
    "SBHIconGridSizeClassLarge", "SBHIconGridSizeClassExtraLargePortrait",
    "SBHIconGridSizeClassExtraLarge",
};
enum { kWidgetClassCount = sizeof(kWidgetClasses) / sizeof(kWidgetClasses[0]) };

#define NONE NULL, 0

static int ios_major(void)
{
    return (int)NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
}

static bool is_pad(void)
{
    return UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad;
}

#pragma mark - Remote helpers

static uint64_t get(uint64_t obj, const char *sel)
{
    if (!r_responds(obj, sel)) return 0;
    uint64_t v = r_msg2(obj, sel, 0, 0, 0, 0);
    return r_is_objc_ptr(v) ? v : 0;
}

static uint64_t get_main(uint64_t obj, const char *sel)
{
    if (!r_responds(obj, sel)) return 0;
    uint64_t v = r_msg2_main(obj, sel, 0, 0, 0, 0);
    return r_last_main_ok() && r_is_objc_ptr(v) ? v : 0;
}

static bool flag(uint64_t obj, const char *sel, uint64_t arg)
{
    if (!r_responds(obj, sel)) return false;
    uint64_t v = r_msg2(obj, sel, arg, 0, 0, 0);
    return r_last_call_ok() && (v & 0xff);
}

static bool send_main(uint64_t obj, const char *sel, uint64_t arg)
{
    if (!r_responds(obj, sel)) return false;
    r_msg2_main(obj, sel, arg, 0, 0, 0);
    return r_last_main_ok();
}

static bool read_struct(uint64_t obj, const char *sel, void *out, size_t size)
{
    return r_responds(obj, sel) &&
           r_msg2_main_struct_ret(obj, sel, out, size, NONE, NONE, NONE, NONE);
}

static bool write_struct(uint64_t obj, const char *sel, const void *in, size_t size)
{
    if (!r_responds(obj, sel)) return false;
    r_msg2_main_raw(obj, sel, in, size, NONE, NONE, NONE);
    return r_last_main_ok();
}

static uint64_t config_for(uint64_t provider, const char *location)
{
    if (!r_responds(provider, "layoutForIconLocation:")) return 0;
    uint64_t loc = r_cfstr(location);
    if (!loc) return 0;
    uint64_t layout = r_msg2_main(provider, "layoutForIconLocation:", loc, 0, 0, 0);
    return r_last_main_ok() ? get(layout, "layoutConfiguration") : 0;
}

// The second Home Screen configuration, when it should follow the main one.
// iPads and any setup whose icon model has its own widget-page grid use that
// configuration on purpose, so they are left alone.
static uint64_t twin_config(const LayoutScreen *s)
{
    if (ios_major() < 26 || is_pad() ||
        !r_responds(s->manager, "iconLocationForListsWithNonDefaultSizedIcons")) return 0;
    uint64_t folder = get(s->manager, "rootFolder");
    if (r_responds(folder, "listWithNonDefaultSizedIconsGridSize")) {
        uint32_t own = (uint32_t)r_msg2(folder, "listWithNonDefaultSizedIconsGridSize", 0, 0, 0, 0);
        if (!r_last_call_ok() || own) return 0;
    }
    uint64_t twin = config_for(s->provider, "SBIconLocationRootWithWidgets");
    return twin != s->config ? twin : 0;
}

// The screen's page list views. The controller keeps them alive.
static int pages_of(uint64_t manager, uint64_t *out, int cap)
{
    uint64_t root = get(manager, "rootFolderController");
    if (!r_responds(root, "iconListViews")) return 0;
    uint64_t list = r_msg2_main_retained(root, "iconListViews");
    if (!list) return 0;
    int n = r_array_items_of_class(list, r_class("SBIconListView"), out, cap);
    r_release(list);
    return n;
}

#pragma mark - Remembered stock values

// Same scheme and key names as darksword_layout.m, so both agree on what the
// stock value of the primary screen was.
static bool load4(NSString *key, double *out)
{
    NSArray *a = [NSUserDefaults.standardUserDefaults arrayForKey:key];
    if (a.count != 4) return false;
    for (int i = 0; i < 4; i++) {
        if (![a[i] isKindOfClass:NSNumber.class]) return false;
        out[i] = [a[i] doubleValue];
    }
    return true;
}

static void save4(NSString *key, const double *v)
{
    [NSUserDefaults.standardUserDefaults setObject:@[ @(v[0]), @(v[1]), @(v[2]), @(v[3]) ] forKey:key];
}

static bool same4(const double *a, const double *b)
{
    for (int i = 0; i < 4; i++) if (fabs(a[i] - b[i]) >= 0.01) return false;
    return true;
}

static NSString *rec(NSString *kind, NSString *what, NSString *where)
{
    return [NSString stringWithFormat:@"Layout%@%@%@", kind, what, where];
}

static void stock_of(NSString *kind, NSString *where, const void *cur, void *stock)
{
    double applied[4], prev[4], native[4];
    bool ours = (load4(rec(kind, @"Applied", where), applied) && same4(cur, applied)) ||
                (load4(rec(kind, @"AppliedPrev", where), prev) && same4(cur, prev));
    if (ours && load4(rec(kind, @"Native", where), native)) {
        memcpy(stock, native, sizeof(native));
        return;
    }
    memcpy(stock, cur, sizeof(native));
    save4(rec(kind, @"Native", where), stock);
}

static void record(NSString *kind, NSString *where, const void *value)
{
    double applied[4];
    if (load4(rec(kind, @"Applied", where), applied) && !same4(applied, value))
        save4(rec(kind, @"AppliedPrev", where), applied);
    save4(rec(kind, @"Applied", where), value);
}

#pragma mark - Discovery

static bool known_foldable(void)
{
    char machine[64] = {0};
    size_t len = sizeof(machine) - 1;
    const char *model = machine;
#if TARGET_OS_SIMULATOR
    model = getenv("SIMULATOR_MODEL_IDENTIFIER") ?: "";
    (void)len;
#else
    if (sysctlbyname("hw.machine", machine, &len, NULL, 0) != 0) return false;
#endif
    return strcmp(model, "iPhone19,4") == 0;
}

bool layout_screens_device_is_foldable(void)
{
    return known_foldable() || [NSUserDefaults.standardUserDefaults boolForKey:kFoundTwoScreens];
}

static bool fill_screen(LayoutScreen *s, uint64_t manager, uint64_t primary)
{
    s->manager = manager;
    s->provider = get(manager, "listLayoutProvider");
    s->config = config_for(s->provider, "SBIconLocationRoot");
    s->primary = manager == primary;
    return s->config != 0;
}

static bool scene_size(uint64_t scene, LSRect *out)
{
    uint64_t screen = get_main(scene, "screen");
    return read_struct(screen, "bounds", out, sizeof(*out)) && out->width > 0 && out->height > 0;
}

static uint64_t active_scene(uint64_t app)
{
    uint64_t scene = get_main(app, "activeDisplayWindowScene");
    return scene ?: get_main(get(app, "windowSceneManager"), "activeDisplayWindowScene");
}

static int find_screens(uint64_t app, uint64_t primary, LayoutScreen *found)
{
    uint64_t cls = r_class("SBWindowScene");
    if (!cls || !r_responds(app, "connectedScenes")) return 0;
    uint64_t set = r_msg2_main_retained(app, "connectedScenes");
    if (!set) return 0;
    uint64_t all = r_msg2_main_retained(set, "allObjects");
    uint64_t scenes[8];
    int n = r_array_items_of_class(all, cls, scenes, 8);
    int count = 0;
    for (int i = 0; i < n && count < LayoutPostureCount; i++) {
        if (!flag(scenes[i], "isIntegratedDisplayWindowScene", 0)) continue;
        uint64_t controller = get_main(scenes[i], "homeScreenController");
        uint64_t manager = get(controller, "iconManager");
        if (!manager || (count && found[0].manager == manager)) continue;
        found[count++] = (LayoutScreen){ .scene = scenes[i], .controller = controller, .manager = manager };
    }
    r_release(all);
    r_release(set);
    if (count < 2 && !known_foldable()) return 0;   // an ordinary iPhone
    for (int i = 0; i < count; i++) {
        LSRect r = {0};
        if (!scene_size(found[i].scene, &r) || !fill_screen(&found[i], found[i].manager, primary)) return 0;
        found[i].width = r.width;
        found[i].height = r.height;
    }
    return count;
}

bool layout_screens_discover(LayoutScreens *out)
{
    memset(out, 0, sizeof(*out));
    uint64_t controller = get(r_class("SBIconController"), "sharedInstance");
    uint64_t primary = get(controller, "iconManager");
    if (!primary) return false;

    if (ios_major() >= 27 && !is_pad()) {
        uint64_t app = get(r_class("UIApplication"), "sharedApplication");
        LayoutScreen found[LayoutPostureCount] = {0};
        int n = find_screens(app, primary, found);
        if (n == 2 && found[0].config != found[1].config) {
            int inner = found[0].width * found[0].height > found[1].width * found[1].height ? 0 : 1;
            out->screen[LayoutPostureUnfolded] = found[inner];
            out->screen[LayoutPostureFolded] = found[1 - inner];
            out->count = 2;
            [NSUserDefaults.standardUserDefaults setBool:YES forKey:kFoundTwoScreens];

            uint64_t scene = active_scene(app);
            uint64_t active = scene ? 0 : get_main(r_class("SBHomeScreenController"),
                                                   "activeDisplayHomeScreenController");
            LayoutScreen *u = &out->screen[LayoutPostureUnfolded], *f = &out->screen[LayoutPostureFolded];
            if (scene == u->scene || (active && active == u->controller)) {
                out->active = LayoutPostureUnfolded;
            } else if (scene == f->scene || (active && active == f->controller)) {
                out->active = LayoutPostureFolded;
            } else {
                // Neither matched: judge by the size of whatever is active.
                LSRect r = {0};
                if (scene && scene_size(scene, &r) && fmin(r.width, r.height) >= 600)
                    out->active = LayoutPostureUnfolded;
            }
            printf("[LAYOUT-SCREENS] two screens, active=%s\n",
                   out->active == LayoutPostureUnfolded ? "unfolded" : "folded");
            return true;
        }
        if (n == 1 && known_foldable() && fmin(found[0].width, found[0].height) >= 600) {
            // A Duo showing only its inner screen: use the unfolded values.
            out->screen[0] = found[0];
            out->count = 1;
            out->active = LayoutPostureUnfolded;
            printf("[LAYOUT-SCREENS] only the inner screen was found\n");
            return true;
        }
    }
    out->count = 1;
    return fill_screen(&out->screen[0], primary, primary);
}

#pragma mark - Pages

static bool rebuild_screen(uint64_t manager, bool disableAutofit)
{
    uint64_t pages[kMaxPages];
    int n = pages_of(manager, pages, kMaxPages);
    if (n == 0 || !r_responds(pages[0], "removeAllIconViews") || !r_responds(pages[0], "layoutIconsNow"))
        return false;
    uint64_t remove = r_sel("removeAllIconViews"), layout = r_sel("layoutIconsNow");
    uint64_t autofit = disableAutofit && r_responds(pages[0], "setAutomaticallyAdjustsLayoutMetricsToFit:")
        ? r_sel("setAutomaticallyAdjustsLayoutMetricsToFit:") : 0;
    bool ok = true;
    for (int i = 0; i < n; i++) {
        if (autofit) r_msg2_main(pages[i], "setAutomaticallyAdjustsLayoutMetricsToFit:", 0, 0, 0, 0);
        // Icon views keep the size and label state they were built with.
        r_msg_main(pages[i], remove, 0, 0, 0, 0);
        ok = r_last_main_ok() && ok;
        r_msg_main(pages[i], layout, 0, 0, 0, 0);
        ok = r_last_main_ok() && ok;
    }
    return ok;
}

#pragma mark - Labels

static void set_labels_on(uint64_t config, bool show)
{
    if (!r_responds(config, "showsLabels") || !r_responds(config, "setShowsLabels:")) return;
    uint64_t now = r_msg2(config, "showsLabels", 0, 0, 0, 0);
    if (!r_last_call_ok() || ((now & 0xff) != 0) == show) return;
    send_main(config, "setShowsLabels:", show ? 1 : 0);
}

void layout_screens_note_labels_hidden(void)
{
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:kLabelsHidden];
}

void layout_screens_set_labels(const LayoutScreens *screens, bool hide)
{
    if (ios_major() < 18) return;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    // iOS can hide labels itself (large icons), so only undo Cyanide's change.
    if (!hide && ![d boolForKey:kLabelsHidden]) return;
    for (int i = 0; i < screens->count; i++) {
        set_labels_on(screens->screen[i].config, !hide);
        set_labels_on(config_for(screens->screen[i].provider, "SBIconLocationFolder"), !hide);
        set_labels_on(twin_config(&screens->screen[i]), !hide);
    }
    [d setBool:hide forKey:kLabelsHidden];
    if (hide && ios_major() >= 26) [d setBool:YES forKey:kDirty];
}

int layout_screens_finish_labels(const LayoutScreens *screens, bool hide)
{
    if (!hide) return 0;
    uint64_t cls = r_class("SBIconView");
    if (!cls) return 0;
    uint64_t isHidden = r_sel("isLabelHidden"), update = r_sel("_updateLabel"), inv = 0;
    int changed = 0;
    for (int s = 0; s < screens->count; s++) {
        uint64_t pages[kMaxPages];
        int n = pages_of(screens->screen[s].manager, pages, kMaxPages);
        uint64_t lastConfig = 0;
        bool covered = false;
        for (int p = 0; p < n; p++) {
            uint64_t config = get(get(pages[p], "layout"), "layoutConfiguration");
            if (!config || config != lastConfig) {
                lastConfig = config;
                covered = false;
                if (ios_major() >= 18 && r_responds(config, "showsLabels")) {
                    uint64_t shows = r_msg2(config, "showsLabels", 0, 0, 0, 0);
                    covered = r_last_call_ok() && !(shows & 0xff);
                }
            }
            if (covered) continue;
            uint64_t subs = r_msg2_main_retained(pages[p], "subviews");
            if (!subs) continue;
            uint64_t views[128];
            int nv = r_array_items_of_class(subs, cls, views, 128);
            for (int i = 0; i < nv; i++) {
                if (r_msg(views[i], isHidden, 0, 0, 0, 0) & 0xff) continue;
                if (!inv) {
                    uint8_t yes = 1;
                    if (!r_responds(views[i], "setLabelHidden:")) break;
                    inv = r_invocation_retained(views[i], "setLabelHidden:", &yes, sizeof(yes));
                    if (!inv) break;
                }
                if (!r_invocation_invoke_main(inv, views[i])) continue;
                r_perform_main(views[i], update, 0, true);
                changed++;
            }
            r_release(subs);
        }
    }
    r_release(inv);
    return changed;
}

#pragma mark - Widget scale

static bool has_landscape(uint64_t config)
{
    if (!r_responds(config, "numberOfLandscapeColumns")) return false;
    // sbcustomizer fills in a landscape grid even where there is none; the
    // stock list size tells whether the screen really lays out sideways.
    LSSize size = {0};
    if (read_struct(config, "landscapeListSizeForIconSpacingCalculation", &size, sizeof(size)) &&
        size.width != 0 && size.width < 100) return false;
    uint64_t cols = r_msg2(config, "numberOfLandscapeColumns", 0, 0, 0, 0);
    return r_last_call_ok() && cols > 0 && cols <= 32;
}

static bool widget_info_ok(const LSInfo *i)
{
    return i->width >= 40 && i->width <= 1600 && i->height >= 40 && i->height <= 1600 &&
           i->scale >= 1 && i->scale <= 4 && i->radius >= 0 && i->radius <= 200;
}

static double snap(double v, double scale)
{
    return round(v * scale / 2.0) * 2.0 / scale;
}

static LSInfo scaled(LSInfo i, double k)
{
    if (k == 1.0) return i;
    LSInfo o = { snap(i.width * k, i.scale), snap(i.height * k, i.scale), i.scale, 0 };
    o.radius = i.radius * o.width / i.width;
    return o;
}

static bool widget_scale_supported(uint64_t config)
{
    return r_responds(config, "iconImageInfoForGridSizeClass:orientation:") &&
           r_responds(config, "setIconImageInfo:forGridSizeClass:orientation:") &&
           r_responds(config, "supportedIconGridSizeClasses");
}

// Returns the number of widget sizes handled, -1 when unsupported.
static int scale_widgets_on(uint64_t config, double k, NSString *where, const uint64_t *classes)
{
    if (!widget_scale_supported(config)) return -1;
    uint64_t supported = get(config, "supportedIconGridSizeClasses");
    if (!r_responds(supported, "containsGridSizeClass:")) return -1;
    bool haveFactor = r_responds(config, "widgetScaleFactorForGridSizeClass:orientation:") &&
                      r_responds(config, "setWidgetScaleFactor:forGridSizeClass:orientation:");
    int orientations = has_landscape(config) ? 2 : 1;
    int done = 0;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;

    for (int c = 0; c < kWidgetClassCount; c++) {
        uint64_t cls = classes[c];
        if (!cls || !flag(supported, "containsGridSizeClass:", cls)) continue;
        // Read both orientations before writing: landscape falls back to portrait.
        int64_t orient[2] = { 1, 4 };
        LSInfo cur[2] = {0};
        double factor[2] = {0};
        bool ok[2] = {0};
        for (int o = 0; o < orientations; o++) {
            ok[o] = r_msg2_main_struct_ret(config, "iconImageInfoForGridSizeClass:orientation:",
                                           &cur[o], sizeof(LSInfo), &cls, 8, &orient[o], 8, NONE, NONE) &&
                    widget_info_ok(&cur[o]);
            if (ok[o] && haveFactor &&
                !r_msg2_main_struct_ret(config, "widgetScaleFactorForGridSizeClass:orientation:",
                                        &factor[o], 8, &cls, 8, &orient[o], 8, NONE, NONE))
                ok[o] = false;
            if (ok[o] && !(factor[o] >= 0 && factor[o] <= 4)) ok[o] = false;
        }
        for (int o = 0; o < orientations; o++) {
            if (!ok[o]) continue;
            NSString *slot = [NSString stringWithFormat:@"%@.%d.%d", where, c, o];
            NSString *factorKey = rec(@"WidgetInfo", @"Factor", slot);
            double applied[4], prev[4];
            bool ours = (load4(rec(@"WidgetInfo", @"Applied", slot), applied) && same4(applied, (double *)&cur[o])) ||
                        (load4(rec(@"WidgetInfo", @"AppliedPrev", slot), prev) && same4(prev, (double *)&cur[o]));
            LSInfo stock;
            stock_of(@"WidgetInfo", slot, &cur[o], &stock);
            double stockFactor = ours ? [d doubleForKey:factorKey] : factor[o];
            if (!ours) [d setDouble:stockFactor forKey:factorKey];

            LSInfo want = scaled(stock, k);
            // 0 means "unset", which SpringBoard treats as 1.
            double wantFactor = k == 1.0 ? stockFactor : (stockFactor > 0 ? stockFactor : 1.0) * k;
            record(@"WidgetInfo", slot, &want);
            if (!same4((double *)&want, (double *)&cur[o]))
                r_msg2_main_raw(config, "setIconImageInfo:forGridSizeClass:orientation:",
                                &want, sizeof(want), &cls, 8, &orient[o], 8, NONE);
            if (haveFactor && fabs(wantFactor - factor[o]) > 0.0001)
                r_msg2_main_raw(config, "setWidgetScaleFactor:forGridSizeClass:orientation:",
                                &wantFactor, 8, &cls, 8, &orient[o], 8, NONE);
            done++;
        }
    }
    return done;
}

static NSString *record_name(const LayoutScreen *s, int index, NSString *base)
{
    return s->primary ? base : [NSString stringWithFormat:@"%@Screen%d", base, index];
}

void layout_screens_scale_widgets(const LayoutScreens *screens, const LayoutScreenValues *values)
{
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    bool any = false;
    for (int i = 0; i < screens->count; i++) any = any || fabs(values[i].widgetScale - 1.0) > 0.001;
    if (!any && ![d boolForKey:kWidgetsScaled]) return;   // nothing to do or undo

    // Tested on iPhone only; an iPad's widget sizes follow other rules.
    if (ios_major() < 27 || is_pad() || !widget_scale_supported(screens->screen[0].config)) {
        if (any) log_user("[LAYOUT-EDITOR] Widget scale isn't available on this device or iOS version; skipped.\n");
        return;
    }
    uint64_t classes[kWidgetClassCount];
    for (int c = 0; c < kWidgetClassCount; c++) classes[c] = r_cfstr(kWidgetClasses[c]);
    if (any) {
        [d setBool:YES forKey:kWidgetsScaled];
        [d setBool:YES forKey:kDirty];
    }
    for (int i = 0; i < screens->count; i++) {
        const LayoutScreen *s = &screens->screen[i];
        double k = fmin(fmax(values[i].widgetScale, 0.5), 1.2);
        int done = scale_widgets_on(s->config, k, record_name(s, i, @"Home"), classes);
        // The same sizes on the twin configuration darksword_layout also resizes.
        uint64_t twin = config_for(s->provider, "SBIconLocationRootWithWidgets");
        if (twin && twin != s->config) scale_widgets_on(twin, k, record_name(s, i, @"HomeWidgets"), classes);
        if (done <= 0 && any) log_user("[LAYOUT-EDITOR] Widget scale found no widget sizes to change.\n");
    }
    if (!any) [d setBool:NO forKey:kWidgetsScaled];
}

#pragma mark - Widget grid size

static bool grid_fits(uint32_t want, uint32_t page)
{
    uint32_t wc = want & 0xffff, wr = want >> 16, pc = page & 0xffff, pr = page >> 16;
    return wc && wr && wc <= pc && wr <= pr;
}

static bool same_grid(uint64_t a, uint64_t b)
{
    return r_responds(a, "numberOfPortraitColumns") && r_responds(b, "numberOfPortraitColumns") &&
           r_responds(a, "numberOfPortraitRows") && r_responds(b, "numberOfPortraitRows") &&
           r_msg2(a, "numberOfPortraitColumns", 0, 0, 0, 0) == r_msg2(b, "numberOfPortraitColumns", 0, 0, 0, 0) &&
           r_msg2(a, "numberOfPortraitRows", 0, 0, 0, 0) == r_msg2(b, "numberOfPortraitRows", 0, 0, 0, 0);
}

int layout_screens_resize_widgets(const LayoutScreens *screens, LayoutWidgetSize size, int cols, int rows)
{
    if (size <= LayoutWidgetKeep || size >= LayoutWidgetSizeCount) return 0;
    static const char *kResize = "changeSizeOfWidgetIcon:toSizeClass:animated:completionHandler:";
    const LayoutScreen *s = &screens->screen[screens->count == 2 ? screens->active : 0];
    uint64_t folder = get(s->manager, "rootFolder");
    uint64_t supported = get(s->config, "supportedIconGridSizeClasses");
    if (ios_major() < 27 || is_pad() || !r_responds(s->manager, kResize) || !r_responds(folder, "listCount") ||
        !r_responds(folder, "listAtIndex:") || !r_responds(supported, "containsGridSizeClass:")) {
        log_user("[LAYOUT-EDITOR] Widget resizing isn't available on this device or iOS version; skipped.\n");
        return -1;
    }
    if (flag(s->manager, "isEditing", 0)) {
        log_user("[LAYOUT-EDITOR] Widgets weren't resized because the Home Screen is being edited.\n");
        return -1;
    }
    // A page created by overflow would be laid out in the stock grid of the
    // separate widget-page configuration if that still differs from a custom
    // grid already live. Bring it in line, or refuse where that isn't possible.
    layout_screens_sync_widget_pages(screens);
    for (int i = 0; i < screens->count; i++) {
        uint64_t twin = config_for(screens->screen[i].provider, "SBIconLocationRootWithWidgets");
        if (twin && twin != screens->screen[i].config && !same_grid(screens->screen[i].config, twin)) {
            log_user("[LAYOUT-EDITOR] Widgets weren't resized: a custom grid is already active. "
                     "Apply the 4x6 grid first, or respring, then resize again.\n");
            return -1;
        }
    }
    uint32_t next = ((uint32_t)rows << 16) | (uint32_t)cols;
    uint64_t target = r_cfstr(kWidgetClasses[size - LayoutWidgetSmall]);
    if (!target || !flag(supported, "containsGridSizeClass:", target)) {
        log_user("[LAYOUT-EDITOR] This Home Screen doesn't offer that widget size; skipped.\n");
        return -1;
    }

    uint64_t isWidget = r_sel("isWidgetIcon");
    int changed = 0, skipped = 0;
    bool stop = false;
    uint64_t tried[kMaxWidgetResizes];
    for (uint64_t p = 0; p < kMaxPages && !stop; p++) {
        // A resize can add pages and replace icons, so look everything up again.
        for (;;) {
            uint64_t count = r_msg2_main(folder, "listCount", 0, 0, 0, 0);
            if (!r_last_main_ok()) return changed;
            if (p >= count) { stop = true; break; }
            uint64_t model = r_msg2_main(folder, "listAtIndex:", p, 0, 0, 0);
            if (!r_last_main_ok() || !r_is_objc_ptr(model)) return changed;
            if (!flag(model, "hasNonDefaultSizeClassIcons", 0)) break;
            if (!r_responds(model, "gridSize") || !r_responds(model, "gridSizeForGridSizeClass:") ||
                !r_responds(model, "icons")) break;
            uint32_t page = (uint32_t)r_msg2(model, "gridSize", 0, 0, 0, 0);
            uint32_t want = (uint32_t)r_msg2(model, "gridSizeForGridSizeClass:", target, 0, 0, 0);
            if (!r_last_call_ok()) return changed;
            if (!grid_fits(want, page) || !grid_fits(want, next) ||
                (r_responds(model, "isAllowedToContainIconGridSizeClass:") &&
                 !flag(model, "isAllowedToContainIconGridSizeClass:", target))) {
                skipped++;
                break;
            }

            uint64_t icons = r_msg2_main_retained(model, "icons");
            uint64_t items[128], pick = 0;
            int n = r_array_items_of_class(icons, 0, items, 128), pass = 0;
            for (int i = 0; i < n && !pick; i++) {
                uint64_t icon = items[i];
                if (!(r_msg(icon, isWidget, 0, 0, 0, 0) & 0xff)) continue;
                bool seen = false;
                for (int t = 0; t < changed; t++) seen = seen || tried[t] == icon;
                if (seen) continue;   // SpringBoard declined it
                uint64_t now = get(icon, "gridSizeClass");
                if (!now || flag(now, "isEqualToString:", target)) continue;
                // Stacks hold several widgets; leave them to the user.
                if (flag(icon, "isWidgetStackIcon", 0) ||
                    !flag(icon, "isGridSizeClassAllowed:", target) ||
                    !flag(get(icon, "supportedGridSizeClasses"), "containsGridSizeClass:", target)) {
                    pass++;
                    continue;
                }
                pick = icon;
            }
            if (!pick || changed >= kMaxWidgetResizes) {
                skipped += pass;
                r_release(icons);
                if (pick) stop = true;
                break;
            }
            r_msg2_main(s->manager, kResize, pick, target, 0, 0);
            bool ran = r_last_main_ok();
            r_release(icons);
            if (!ran) { stop = true; break; }   // outcome unknown: don't repeat it
            tried[changed++] = pick;
        }
    }
    log_user("[LAYOUT-EDITOR] Resized %d widget(s)%s.\n", changed,
             skipped ? "; some don't support that size or it doesn't fit the grid" : "");
    return changed;
}

#pragma mark - Per-screen layout

// Shrinks the added margins together so at least `keep` points stay usable.
static void fit(double length, double keep, double stock, double *a, double *b)
{
    *a = fmax(*a, 0);
    *b = fmax(*b, 0);
    double used = *a + *b;
    if (used <= 0) return;
    double budget = fmax(length - stock - keep, 0);
    if (used > budget) {
        *a = floor(*a * budget / used);
        *b = floor(*b * budget / used);
    }
}

static bool set_grid(uint64_t config, int cols, int rows, bool landscape)
{
    const char *sc = landscape ? "setNumberOfLandscapeColumns:" : "setNumberOfPortraitColumns:";
    const char *sr = landscape ? "setNumberOfLandscapeRows:" : "setNumberOfPortraitRows:";
    const char *gc = landscape ? "numberOfLandscapeColumns" : "numberOfPortraitColumns";
    const char *gr = landscape ? "numberOfLandscapeRows" : "numberOfPortraitRows";
    if (!r_responds(config, gc) || !r_responds(config, gr)) return false;
    if (r_msg2(config, gc, 0, 0, 0, 0) != (uint64_t)cols) send_main(config, sc, cols);
    if (r_msg2(config, gr, 0, 0, 0, 0) != (uint64_t)rows) send_main(config, sr, rows);
    return r_msg2(config, gc, 0, 0, 0, 0) == (uint64_t)cols &&
           r_msg2(config, gr, 0, 0, 0, 0) == (uint64_t)rows;
}

static bool read_grid(uint64_t config, bool landscape, int *cols, int *rows)
{
    const char *gc = landscape ? "numberOfLandscapeColumns" : "numberOfPortraitColumns";
    const char *gr = landscape ? "numberOfLandscapeRows" : "numberOfPortraitRows";
    if (!r_responds(config, gc) || !r_responds(config, gr)) return false;
    uint64_t c = r_msg2(config, gc, 0, 0, 0, 0);
    if (!r_last_call_ok()) return false;
    uint64_t r = r_msg2(config, gr, 0, 0, 0, 0);
    if (!r_last_call_ok() || !c || !r || c > 32 || r > 32) return false;
    *cols = (int)c;
    *rows = (int)r;
    return true;
}

void layout_screens_sync_widget_pages(const LayoutScreens *screens)
{
    static const char *kChoose = "updateIconLocationWithNonDefaultSizedIcons";
    uint64_t twinLocation = 0;
    for (int i = 0; i < screens->count; i++) {
        const LayoutScreen *s = &screens->screen[i];
        uint64_t twin = twin_config(s);
        int cols, rows;
        if (!twin || !read_grid(s->config, false, &cols, &rows)) continue;
        bool ok = set_grid(twin, cols, rows, false);
        // Only where the screen really has a landscape grid: sbcustomizer
        // fills one in on the main configuration regardless.
        int lcols, lrows, tcols, trows;
        if (has_landscape(twin) && read_grid(twin, true, &tcols, &trows) &&
            read_grid(s->config, true, &lcols, &lrows))
            ok = set_grid(twin, lcols, lrows, true) && ok;
        if (!ok) {
            printf("[LAYOUT-SCREENS] screen %d: widget-page grid not confirmed\n", i);
            continue;
        }

        // A page that already moved over stays there until it next changes.
        if (!twinLocation) twinLocation = r_cfstr("SBIconLocationRootWithWidgets");
        if (!twinLocation) continue;
        uint64_t pages[kMaxPages];
        int n = pages_of(s->manager, pages, kMaxPages);
        for (int p = 0; p < n; p++) {
            if (flag(get(pages[p], "iconLocation"), "isEqualToString:", twinLocation))
                send_main(pages[p], kChoose, 0);
        }
    }
}

static bool apply_insets(uint64_t config, const LayoutScreenValues *v, NSString *where,
                         bool landscape, LSSize fallback)
{
    const char *getter = landscape ? "landscapeLayoutInsets" : "portraitLayoutInsets";
    const char *setter = landscape ? "setLandscapeLayoutInsets:" : "setPortraitLayoutInsets:";
    LSInsets cur = {0}, stock = {0};
    if (!read_struct(config, getter, &cur, sizeof(cur))) return false;
    NSString *slot = landscape ? [where stringByAppendingString:@"Landscape"] : where;
    stock_of(@"Insets", slot, &cur, &stock);

    LSSize size = {0};
    if (!read_struct(config, landscape ? "landscapeListSizeForIconSpacingCalculation"
                                       : "portraitListSizeForIconSpacingCalculation", &size, sizeof(size)) ||
        size.width < 100 || size.height < 100) size = fallback;
    double l = v->left, r = v->right, t = v->top, b = v->bottom;
    fit(size.width, 120, stock.left + stock.right, &l, &r);
    fit(size.height, 160, stock.top + stock.bottom, &t, &b);
    LSInsets want = { stock.top + t, stock.left + l, stock.bottom + b, stock.right + r };
    record(@"Insets", slot, &want);
    if (!same4((double *)&want, (double *)&cur)) write_struct(config, setter, &want, sizeof(want));
    return true;
}

static bool apply_icon_scale(uint64_t config, double k, NSString *where)
{
    LSInfo cur = {0}, stock = {0};
    if (!read_struct(config, "iconImageInfo", &cur, sizeof(cur)) ||
        cur.width < 10 || cur.width > 400 || cur.scale < 1 || cur.scale > 4) return false;
    stock_of(@"IconInfo", where, &cur, &stock);
    // darksword_layout reads the same record and accepts 30-140 pt.
    LSInfo want = scaled(stock, fmin(fmax(k, 30.0 / stock.width), 140.0 / stock.width));
    record(@"IconInfo", where, &want);
    if (!same4((double *)&want, (double *)&cur)) write_struct(config, "setIconImageInfo:", &want, sizeof(want));
    return true;
}

// The Duo's floating Dock undoes changes to its layout configuration's icon
// size and insets. Its platter is laid out through bounds and center, so a
// transform on it survives relayout.
static void apply_dock(const LayoutScreen *s, const LayoutScreenValues *v)
{
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    bool neutral = fabs(v->dockScale - 1.0) < 0.001 && v->dockLeft <= 0 && v->dockRight <= 0;
    if (neutral && ![d boolForKey:kDockMoved]) return;
    uint64_t dock = get_main(get(s->manager, "floatingDockViewController"), "dockView");
    uint64_t platter = get_main(dock, "mainPlatterView");
    LSRect box = {0}, pill = {0};
    if (!platter || !read_struct(dock, "bounds", &box, sizeof(box)) ||
        !read_struct(platter, "bounds", &pill, sizeof(pill)) || pill.width <= 0 || pill.height <= 0) {
        printf("[LAYOUT-SCREENS] no Dock platter on this screen\n");
        return;
    }
    bool vertical = box.height > box.width;
    double length = vertical ? box.height : box.width;
    double extent = vertical ? pill.height : pill.width;
    double lead = fmax(v->dockLeft, 0), trail = fmax(v->dockRight, 0);
    fit(length, fmin(extent, length) * 0.5, 0, &lead, &trail);
    double k = fmin(fmax(v->dockScale, 0.5), 1.5);
    double room = length - lead - trail;
    if (extent * k > room) k = fmax(room / extent, 0.5);
    double shift = (lead - trail) / 2;
    double limit = fmax((length - extent * k) / 2, 0);
    shift = fmin(fmax(shift, -limit), limit);
    double t[6] = { k, 0, 0, k, vertical ? 0 : shift, vertical ? shift : 0 };
    if (!neutral) [d setBool:YES forKey:kDockMoved];
    write_struct(platter, "setTransform:", t, sizeof(t));
    // The touch area sits beside the platter and has to follow it.
    uint64_t touch = get_main(dock, "touchReceivingView");
    if (touch && get_main(touch, "superview") == dock) write_struct(touch, "setTransform:", t, sizeof(t));
}

static bool apply_screen(const LayoutScreen *s, int index, const LayoutScreenValues *v,
                         const LayoutScreenValues *grid)
{
    bool landscape = has_landscape(s->config);
    bool ok = true;
    if (grid) {
        // The Duo keeps the same grid in both orientations.
        ok = set_grid(s->config, grid->cols, grid->rows, false);
        if (landscape) ok = set_grid(s->config, grid->cols, grid->rows, true) && ok;
    }
    LSSize fallback = { fmin(s->width, s->height), fmax(s->width, s->height) };
    // SpringBoard sends widget pages to the twin configuration when the two
    // differ in insets, so keep sizes and insets equal there, as
    // darksword_layout does. The grid follows in layout_screens_sync_widget_pages.
    uint64_t configs[2] = { s->config, config_for(s->provider, "SBIconLocationRootWithWidgets") };
    if (configs[1] == configs[0]) configs[1] = 0;
    for (int c = 0; c < 2; c++) {
        if (!configs[c]) continue;
        NSString *where = record_name(s, index, c ? @"HomeWidgets" : @"Home");
        bool done = apply_icon_scale(configs[c], v->homeScale, where);
        done = apply_insets(configs[c], v, where, false, fallback) && done;
        if (landscape) done = apply_insets(configs[c], v, where, true, fallback) && done;
        if (!c) ok = done && ok;
    }
    apply_dock(s, v);
    return ok;
}

static bool rebuild_all(const LayoutScreens *screens, bool disableAutofit)
{
    bool ok = true;
    for (int i = 0; i < screens->count; i++) {
        uint64_t manager = screens->screen[i].manager;
        bool preload = darksword_layout_renew_icon_cache(manager);
        ok = rebuild_screen(manager, disableAutofit) && ok;
        if (preload) darksword_layout_preload_icons(manager);
    }
    return ok;
}

bool layout_screens_apply(const LayoutScreens *screens, const LayoutScreenValues *values, bool hideLabels)
{
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:kDirty];
    const LayoutScreenValues *grid = &values[screens->count == 2 ? screens->active : 0];
    bool ok = true;
    for (int i = 0; i < screens->count; i++)
        ok = apply_screen(&screens->screen[i], i, &values[i], grid) && ok;
    layout_screens_set_labels(screens, hideLabels);
    layout_screens_scale_widgets(screens, values);
    layout_screens_sync_widget_pages(screens);
    ok = rebuild_all(screens, true) && ok;
    layout_screens_finish_labels(screens, hideLabels);
    return ok;
}

#pragma mark - Badge scale

// Every layout configuration carries an SBHIconAccessoryVisualConfiguration:
// the badge's size, font size and how far it overhangs the icon's corner.
// Scaling all three keeps the proportions, and reaches pages that have no
// icon views yet as well as badges that appear later.

typedef struct { double width, height, x, y; } LSBadge;   // fits the 4-value records

enum { kMaxBadgeLayouts = 24, kMaxDockLists = 6 };

typedef struct {
    uint64_t layout[kMaxBadgeLayouts], config[kMaxBadgeLayouts];
    int count;
    uint64_t fontKeys[2];
    uint64_t iconClass, accessory, update;
    uint64_t badgeClass;   // set when there is no configuration: scale each view instead
} LSBadges;

static uint64_t layout_for(uint64_t provider, const char *location)
{
    if (!r_responds(provider, "layoutForIconLocation:")) return 0;
    uint64_t loc = r_cfstr(location);
    if (!loc) return 0;
    uint64_t layout = r_msg2_main(provider, "layoutForIconLocation:", loc, 0, 0, 0);
    return r_last_main_ok() && r_is_objc_ptr(layout) ? layout : 0;
}

static uint64_t badge_config(uint64_t layout)
{
    uint64_t c = get(get(layout, "layoutConfiguration"), "iconAccessoryVisualConfiguration");
    static const char * const kNeeded[] = { "size", "setSize:", "offset", "setOffset:", "fontSize", "setFontSize:" };
    for (size_t i = 0; c && i < sizeof(kNeeded) / sizeof(kNeeded[0]); i++)
        if (!r_responds(c, kNeeded[i])) return 0;
    return c;
}

static bool read_badge(uint64_t c, LSBadge *b, double *font)
{
    return read_struct(c, "size", &b->width, 16) && read_struct(c, "offset", &b->x, 16) &&
           read_struct(c, "fontSize", font, 8) &&
           b->width >= 2 && b->width <= 400 && b->height >= 2 && b->height <= 400 &&
           fabs(b->x) <= 400 && fabs(b->y) <= 400 && *font >= 0 && *font <= 400;
}

// The layout builds its badge fonts once and keeps them. Key-value coding
// clears them on the main thread; it raises for an unknown key, so only keys
// backed by a field are used.
static uint64_t font_key(const char *key)
{
    uint64_t cls = r_class("SBIconListGridLayout");
    if (!cls || !flag(cls, "accessInstanceVariablesDirectly", 0)) return 0;
    char field[64];
    snprintf(field, sizeof(field), "_%s", key);
    uint64_t name = r_alloc_str(field);
    uint64_t ivar = name ? r_dlsym_call(R_TIMEOUT, "class_getInstanceVariable",
                                        cls, name, 0, 0, 0, 0, 0, 0) : 0;
    if (name) r_free(name);
    return ivar ? r_cfstr(key) : 0;
}

static bool drop_badge_fonts(const LSBadges *b, uint64_t layout)
{
    if (!flag(layout, "isKindOfClass:", r_class("SBIconListGridLayout"))) return true;
    bool ok = true;
    for (int i = 0; i < 2; i++) {
        if (!b->fontKeys[i]) continue;
        r_msg2_main(layout, "setValue:forKey:", 0, b->fontKeys[i], 0, 0);
        ok = r_last_main_ok() && ok;
    }
    return ok;
}

static bool write_badge(uint64_t c, double k, NSString *where)
{
    LSBadge cur = {0}, stock = {0};
    double font = 0;
    if (!read_badge(c, &cur, &font)) return false;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSString *fontKey = rec(@"Badge", @"Font", where);
    double applied[4], prev[4];
    bool ours = (load4(rec(@"Badge", @"Applied", where), applied) && same4(applied, (double *)&cur)) ||
                (load4(rec(@"Badge", @"AppliedPrev", where), prev) && same4(prev, (double *)&cur));
    if (!ours && k == 1.0) return true;   // never touched, or stock again after a respring
    stock_of(@"Badge", where, &cur, &stock);
    double stockFont = ours ? [d doubleForKey:fontKey] : font;
    if (!ours) [d setDouble:stockFont forKey:fontKey];

    LSBadge want = { stock.width * k, stock.height * k, stock.x * k, stock.y * k };
    // 0 means "unset", which SpringBoard treats as 16.
    double wantFont = k == 1.0 ? stockFont : (stockFont > 0 ? stockFont : 16.0) * k;
    record(@"Badge", where, &want);
    if (!same4((double *)&want, (double *)&cur)) {
        write_struct(c, "setSize:", &want.width, 16);
        write_struct(c, "setOffset:", &want.x, 16);
    }
    if (fabs(wantFont - font) > 0.001) write_struct(c, "setFontSize:", &wantFont, 8);
    LSBadge got = {0};
    double gotFont = 0;
    bool ok = read_badge(c, &got, &gotFont) && same4((double *)&got, (double *)&want) &&
              fabs(gotFont - wantFont) < 0.01;
    if (!ok) printf("[LAYOUT-SCREENS] %s badge size %.1f not confirmed\n", where.UTF8String, want.width);
    return ok;
}

// Each configuration is written once; the first request for it wins.
static bool scale_badges_on(LSBadges *b, uint64_t layout, double k, NSString *where)
{
    if (!layout) return true;
    for (int i = 0; i < b->count; i++) if (b->layout[i] == layout) return true;
    uint64_t c = badge_config(layout);
    if (!c) return false;
    bool seen = false;
    for (int i = 0; i < b->count; i++) seen = seen || b->config[i] == c;
    if (b->count < kMaxBadgeLayouts) {
        b->layout[b->count] = layout;
        b->config[b->count] = c;
        b->count++;
    }
    bool ok = seen || write_badge(c, k, where);
    return drop_badge_fonts(b, layout) && ok;
}

static void add_list(uint64_t *lists, int *n, uint64_t list, uint64_t cls)
{
    if (!list || *n >= kMaxDockLists || !flag(list, "isKindOfClass:", cls)) return;
    for (int i = 0; i < *n; i++) if (lists[i] == list) return;
    lists[(*n)++] = list;
}

static int dock_lists(const LayoutScreen *s, uint64_t floating, uint64_t *out)
{
    uint64_t cls = r_class("SBIconListView");
    int n = 0;
    if (!cls) return 0;
    add_list(out, &n, get_main(s->manager, "dockListView"), cls);
    add_list(out, &n, get_main(s->manager, "effectiveDockListView"), cls);
    if (floating) {
        add_list(out, &n, get_main(floating, "userIconListView"), cls);
        add_list(out, &n, get_main(floating, "recentIconListView"), cls);
        add_list(out, &n, get_main(floating, "utilitiesIconListView"), cls);
    }
    if (!n) add_list(out, &n, get_main(get_main(get(s->manager, "rootFolderController"), "rootFolderView"),
                                        "dockListView"), cls);
    if (!n && s->primary)
        add_list(out, &n, get_main(get(r_class("SBIconController"), "sharedInstance"), "dockListView"), cls);
    return n;
}

// Without a configuration: a transform on the badges that exist right now.
// `k` 0 puts them back.
static bool transform_badges(LSBadges *b, const uint64_t *views, int n, uint64_t list, double k)
{
    double t[6] = {0};
    if (k <= 0) k = 1.0;
    else if (read_struct(list, "transform", t, sizeof(t)) && t[0] >= 0.2 && t[0] <= 3) k /= t[0];
    double want[6] = { k, 0, 0, k, 0, 0 };
    uint64_t inv = 0, kind = r_sel("isKindOfClass:");
    bool ok = true;
    for (int i = 0; ok && i < n; i++) {
        uint64_t view = r_msg(views[i], b->accessory, 0, 0, 0, 0);
        if (!r_is_objc_ptr(view) || !(r_msg(view, kind, b->badgeClass, 0, 0, 0) & 0xff)) continue;
        if (!inv) inv = r_invocation_retained(view, "setTransform:", want, sizeof(want));
        ok = inv && r_invocation_invoke_main(inv, view);
    }
    r_release(inv);
    return ok;
}

// Badges on screen keep the size they were drawn with until asked to update.
static bool refresh_badges(LSBadges *b, uint64_t list, double k)
{
    uint64_t subs = r_msg2_main_retained(list, "subviews");
    if (!subs) return true;
    uint64_t views[128];
    int n = r_array_items_of_class(subs, b->iconClass, views, 128);
    bool ok = true;
    if (b->badgeClass) {
        if (n && r_responds(views[0], "accessoryView")) ok = transform_badges(b, views, n, list, k);
        r_release(subs);
        return ok;
    }
    if (n && !b->update) {
        uint8_t no = 0;
        if (r_responds(views[0], "accessoryView") && r_responds(views[0], "_updateAccessoryViewAnimated:"))
            b->update = r_invocation_retained(views[0], "_updateAccessoryViewAnimated:", &no, sizeof(no));
        ok = b->update != 0;
    }
    for (int i = 0; ok && i < n; i++) {
        if (!r_is_objc_ptr(r_msg(views[i], b->accessory, 0, 0, 0, 0))) continue;
        ok = r_invocation_invoke_main(b->update, views[i]);
    }
    r_release(subs);
    return ok;
}

static NSString *list_record(const LayoutScreen *s, int index, uint64_t list, NSString *fallback)
{
    char loc[96] = {0};
    uint64_t name = get(list, "iconLocation");
    NSString *base = name && r_read_nsstring(name, loc, sizeof(loc)) && loc[0]
        ? [@"List." stringByAppendingString:@(loc)] : fallback;
    return record_name(s, index, base);
}

static bool scale_screen_badges(LSBadges *b, const LayoutScreen *s, int index, double k)
{
    uint64_t floating = get(s->manager, "floatingDockViewController");
    uint64_t platter = 0;
    double dockK = k;
    // apply_dock scales the whole platter, badges included. Take that out so
    // Dock badges end up the same size as the others.
    if (floating && k > 0 && [NSUserDefaults.standardUserDefaults boolForKey:kDockMoved]) {
        platter = get_main(get_main(floating, "dockView"), "mainPlatterView");
        double t[6] = {0};
        if (platter && read_struct(platter, "transform", t, sizeof(t)) && t[0] >= 0.4 && t[0] <= 1.6 &&
            fabs(t[0] - 1.0) > 0.001) dockK = k / t[0];
    }
    bool restoring = k <= 0;
    if (restoring) k = dockK = 1.0;

    static const struct { const char *location; const char *name; bool dock; } kNamed[] = {
        { "SBIconLocationRoot", "Home", false },
        { "SBIconLocationRootWithWidgets", "HomeWidgets", false },
        { "SBIconLocationDock", "Dock", true },
        { "SBIconLocationFloatingDock", "FloatingDock", true },
    };
    bool ok = true;
    for (size_t i = 0; !b->badgeClass && i < sizeof(kNamed) / sizeof(kNamed[0]); i++) {
        uint64_t layout = layout_for(s->provider, kNamed[i].location);
        if (!layout) { if (!i) ok = false; continue; }
        bool done = scale_badges_on(b, layout, kNamed[i].dock ? dockK : k,
                                    record_name(s, index, @(kNamed[i].name)));
        ok = done && ok;
    }

    uint64_t lists[kMaxPages + kMaxDockLists];
    int pages = pages_of(s->manager, lists, kMaxPages);
    if (!pages) {
        uint64_t folder = get_main(get(s->manager, "rootFolderController"), "folderView");
        uint64_t all = r_responds(folder, "iconListViews") ? r_msg2_main_retained(folder, "iconListViews") : 0;
        pages = r_array_items_of_class(all, r_class("SBIconListView"), lists, kMaxPages);
        r_release(all);
    }
    int n = pages + dock_lists(s, floating, lists + pages);
    uint64_t last = 0;
    for (int i = 0; i < n; i++) {
        if (b->badgeClass) {
            ok = refresh_badges(b, lists[i], restoring ? 0 : i >= pages ? dockK : k) && ok;
            continue;
        }
        uint64_t layout = get(lists[i], "layout");
        if (layout && layout != last) {
            last = layout;
            bool known = false;
            for (int j = 0; j < b->count; j++) known = known || b->layout[j] == layout;
            if (!known) {
                bool dock = i >= pages;
                double want = dock && platter && flag(lists[i], "isDescendantOfView:", platter) ? dockK : k;
                ok = scale_badges_on(b, layout, want,
                                     list_record(s, index, lists[i], dock ? @"List.Dock" : @"List.Home")) && ok;
            }
        }
        ok = refresh_badges(b, lists[i], k) && ok;
    }
    if (!ok) printf("[LAYOUT-SCREENS] screen %d badge scale %.2f incomplete\n", index, k);
    return ok;
}

static bool run_badges(const LayoutScreens *screens, const double *scales)
{
    LSBadges b = {0};
    b.iconClass = r_class("SBIconView");
    b.accessory = r_sel("accessoryView");
    if (!b.iconClass) return false;
    if (r_responds(screens->screen[0].config, "iconAccessoryVisualConfiguration")) {
        b.fontKeys[0] = font_key("accessoryFont");
        b.fontKeys[1] = font_key("accessoryBoldFont");
    } else {
        b.badgeClass = r_class("SBIconBadgeView");
        if (!b.badgeClass) {
            log_user("[LAYOUT-EDITOR] Badge scale isn't available on this iOS version; skipped.\n");
            return true;
        }
        if (scales[0] > 0)
            log_user("[LAYOUT-EDITOR] This iOS version has no badge layout setting; only badges on loaded pages were scaled.\n");
    }
    bool ok = true;
    for (int i = 0; i < screens->count; i++) ok = scale_screen_badges(&b, &screens->screen[i], i, scales[i]) && ok;
    r_release(b.update);
    return ok;
}

bool layout_screens_scale_badges(const LayoutScreens *screens, const LayoutScreenValues *values)
{
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    double scales[LayoutPostureCount] = { 1, 1 };
    bool any = false;
    for (int i = 0; i < screens->count; i++) {
        double k = values[i].badgeScale;
        if (!(k > 0)) return true;
        scales[i] = fmin(fmax(k, 0.25), 2.5);
        if (fabs(scales[i] - 1.0) < 0.001) scales[i] = 1.0;
        any = any || scales[i] != 1.0 || (screens->count == 2 && fabs(values[i].dockScale - 1.0) > 0.001);
    }
    if (!any) return layout_screens_restore_badges();
    [d setBool:YES forKey:kBadgesScaled];
    return run_badges(screens, scales);
}

static bool restore_badges(const LayoutScreens *screens)
{
    double stock[LayoutPostureCount] = { 0, 0 };
    bool ok = run_badges(screens, stock);
    if (ok) [NSUserDefaults.standardUserDefaults setBool:NO forKey:kBadgesScaled];
    return ok;
}

bool layout_screens_restore_badges(void)
{
    if (![NSUserDefaults.standardUserDefaults boolForKey:kBadgesScaled]) return true;
    LayoutScreens screens;
    return layout_screens_discover(&screens) && restore_badges(&screens);
}

bool layout_screens_restore(void)
{
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    if (![d boolForKey:kDirty]) return layout_screens_restore_badges();
    LayoutScreens screens;
    if (!layout_screens_discover(&screens)) return false;
    LayoutScreenValues stock[LayoutPostureCount];
    for (int i = 0; i < LayoutPostureCount; i++)
        stock[i] = (LayoutScreenValues){ .homeScale = 1, .dockScale = 1, .widgetScale = 1 };
    bool ok = true;
    if (screens.count == 2) {
        for (int i = 0; i < 2; i++) ok = apply_screen(&screens.screen[i], i, &stock[i], NULL) && ok;
    }
    layout_screens_scale_widgets(&screens, stock);
    if ([d boolForKey:kBadgesScaled]) ok = restore_badges(&screens) && ok;
    if ([d boolForKey:kLabelsHidden]) layout_screens_set_labels(&screens, false);
    // The main grid stays until a respring, so the twin keeps matching it.
    layout_screens_sync_widget_pages(&screens);
    // With one screen the caller's own restore rebuilds the pages next.
    if (screens.count == 2) ok = rebuild_all(&screens, false) && ok;
    if (ok) {
        [d setBool:NO forKey:kDirty];
        [d setBool:NO forKey:kDockMoved];
    }
    return ok;
}
