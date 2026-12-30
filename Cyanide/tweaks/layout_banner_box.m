//
//  layout_banner_box.m
//
//  Each injected view carries a string identifier (its accessibilityIdentifier)
//  and a numeric tag derived from it, so viewWithTag: finds it in one call.
//  The views are also listed in an array kept on SpringBoard's application
//  object, which reaches pages that are hidden or no longer listed.
//
//  Geometry comes from the page's layout metrics, because pages that are off
//  screen have no icon views to measure.
//
//  A Duo session holds SpringBoard's main thread, and iOS 27 has been seen to
//  drop a new view size set meanwhile. So the run loop gets time before the
//  pages are read, every view's size and parent are read back, and a second
//  pass after another run of the loop repairs whatever didn't hold.
//

#import <Foundation/Foundation.h>
#import "layout_banner_box.h"
#import "remote_objc.h"
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#import "../LogTextView.h"

#define NONE NULL, 0
#define TAG "[LAYOUT-BANNER] "

enum { kMaxPages = 32, kMaxGrid = 32, kMaxRegistered = 256, kMaxWidgets = 12, kMaxManagers = 10,
       kMaxPlaced = 128, kMaxPauses = 6 };
enum { kBlurMaterial = 8, kGlassRegular = 0, kGlassClear = 1 };   // UIBlurEffectStyleSystemMaterial, UIGlassEffectStyle
// Share of the user's opacity that goes into the glass tint. Clear glass lifts
// a dark wallpaper by itself, and a stronger tint turns it into a white sheet.
#define kGlassTintScale 0.25
// Least alpha of the blur that stands in for missing Liquid Glass.
#define kFallbackBlurAlpha 0.6

static NSString * const kDirty = @"LayoutBannerBoxDirty";
static const char * const kBannerID = "com.cyanide.layouteditor.banner";
static const char * const kBoxID = "com.cyanide.layouteditor.box";
static const char * const kRegistryKey = "com.cyanide.layouteditor.views";

typedef struct { double width, height; } BBSize;

typedef struct {
    uint64_t bannerID, boxID, registry, registryKey;
    uint64_t text, font, textColor, shadowColor, fill;
    uint64_t effect, corners, rootPrefix;   // corners: UICornerConfiguration for cornersRadius
    double cornersRadius, opacity, radius;
    double blurAlpha;                       // alpha of a frosted view
    LayoutBoxStyle style;                   // the style in use, after any fallback
    int removed, pauses;
} BBContext;

// What one apply put on each page, for the passes that check it.
typedef struct {
    uint64_t page, box, banner;
    LayoutBBRect boxFrame, bannerFrame;
    bool boxWanted, bannerWanted;
    bool clipped;                  // Liquid Glass rounded by clipping its layer
    int screen, index;             // for the log
} BBPlaced;

#pragma mark - Remote helpers

static uint64_t ptr(uint64_t v) { return r_is_objc_ptr(v) ? v : 0; }

static uint64_t get(uint64_t obj, const char *sel)
{
    return r_responds(obj, sel) ? ptr(r_msg2(obj, sel, 0, 0, 0, 0)) : 0;
}

static uint64_t get_main(uint64_t obj, const char *sel)
{
    if (!r_responds(obj, sel)) return 0;
    uint64_t v = r_msg2_main(obj, sel, 0, 0, 0, 0);
    return r_last_main_ok() ? ptr(v) : 0;
}

static uint64_t get_retained(uint64_t obj, const char *sel)
{
    return r_responds(obj, sel) ? r_msg2_main_retained(obj, sel) : 0;
}

static bool send_main(uint64_t obj, const char *sel, uint64_t a, uint64_t b)
{
    if (!r_responds(obj, sel)) {
        printf(TAG "%s unavailable\n", sel);
        return false;
    }
    r_msg2_main(obj, sel, a, b, 0, 0);
    return r_last_main_ok();
}

static bool write_raw(uint64_t obj, const char *sel, const void *in, size_t size)
{
    if (!r_responds(obj, sel)) {
        printf(TAG "%s unavailable\n", sel);
        return false;
    }
    r_msg2_main_raw(obj, sel, in, size, NONE, NONE, NONE);
    return r_last_main_ok();
}

static bool write_double(uint64_t obj, const char *sel, double v) { return write_raw(obj, sel, &v, sizeof(v)); }

static bool read_struct(uint64_t obj, const char *sel, void *out, size_t size)
{
    return r_responds(obj, sel) && r_msg2_main_struct_ret(obj, sel, out, size, NONE, NONE, NONE, NONE);
}

static int64_t integer(uint64_t obj, const char *sel, uint64_t arg, int64_t fallback)
{
    if (!r_responds(obj, sel)) return fallback;
    uint64_t v = r_msg2(obj, sel, arg, 0, 0, 0);
    return r_last_call_ok() ? (int64_t)v : fallback;
}

// 1, 0, or -1 when unknown.
static int flag(uint64_t obj, const char *sel)
{
    int64_t v = integer(obj, sel, 0, -1);
    return v == -1 ? -1 : (v & 0xff) != 0;
}

static uint64_t make(uint64_t cls, const char *sel, double a, double b)
{
    if (!r_responds(cls, sel)) {
        printf(TAG "%s unavailable\n", sel);
        return 0;
    }
    uint64_t v = r_msg2_main_raw(cls, sel, &a, 8, &b, 8, NONE, NONE);
    v = r_last_main_ok() ? ptr(v) : 0;
    // Shared by every page, longer than the invocation cache may hold it.
    return v ? ptr(r_msg2(v, "retain", 0, 0, 0, 0)) : 0;
}

static uint64_t make_with(uint64_t cls, const char *sel, uint64_t arg)
{
    if (!r_responds(cls, sel)) return 0;
    uint64_t v = ptr(r_msg2_main(cls, sel, arg, 0, 0, 0));
    v = r_last_main_ok() ? v : 0;
    return v ? ptr(r_msg2(v, "retain", 0, 0, 0, 0)) : 0;
}

// Gives SpringBoard's run loop time to finish pending work.
static void let_run(unsigned ms)
{
    if (remote_call_duo_session_active()) remote_call_run_main_loop(ms);
    else usleep(ms * 1000);
}

// A view's last reference has to go on the main thread.
static void release_view(uint64_t view)
{
    if (view) r_perform_main(view, r_sel("release"), 0, true);
}

static uint64_t numeric_tag(const char *id)
{
    uint32_t h = 2166136261u;   // FNV-1a
    for (; *id; id++) h = (h ^ (uint8_t)*id) * 16777619u;
    return 0x43590000u + (h & 0xffff);
}

#pragma mark - Finding and removing

static bool is_ours(BBContext *c, uint64_t view)
{
    uint64_t id = get_main(view, "accessibilityIdentifier");
    if (!r_responds(id, "isEqualToString:")) return false;
    return (r_msg2(id, "isEqualToString:", c->bannerID, 0, 0, 0) & 0xff) ||
           (r_msg2(id, "isEqualToString:", c->boxID, 0, 0, 0) & 0xff);
}

static bool remove_view(BBContext *c, uint64_t view)
{
    if (!send_main(view, "removeFromSuperview", 0, 0)) return false;
    c->removed++;
    return true;
}

static bool open_context(BBContext *c, bool create)
{
    memset(c, 0, sizeof(*c));
    c->bannerID = r_nsstr_retained(kBannerID);
    c->boxID = r_nsstr_retained(kBoxID);
    c->registryKey = r_sel(kRegistryKey);
    if (!ptr(c->bannerID) || !ptr(c->boxID) || !c->registryKey) return false;
    uint64_t app = get(r_class("UIApplication"), "sharedApplication");
    if (!app) return false;
    c->registry = ptr(r_dlsym_call(R_TIMEOUT, "objc_getAssociatedObject", app, c->registryKey, 0, 0, 0, 0, 0, 0));
    if (!c->registry && create) {
        uint64_t list = get_main(r_class("NSMutableArray"), "new");
        if (!list) return false;
        r_dlsym_call(R_TIMEOUT, "objc_setAssociatedObject", app, c->registryKey, list, 1, 0, 0, 0, 0);
        bool kept = r_dlsym_call(R_TIMEOUT, "objc_getAssociatedObject", app, c->registryKey, 0, 0, 0, 0, 0, 0) == list;
        r_release(list);
        if (!kept) return false;
        c->registry = list;
    }
    return true;
}

static void close_context(BBContext *c)
{
    r_release(c->bannerID);
    r_release(c->boxID);
    r_release(c->text);
    r_release(c->font);
    r_release(c->textColor);
    r_release(c->shadowColor);
    r_release(c->fill);
    r_release(c->effect);
    r_release(c->corners);
    r_release(c->rootPrefix);
}

static bool remove_registered(BBContext *c)
{
    if (!c->registry) return true;
    uint64_t views[kMaxRegistered];
    int n = r_array_items_of_class(c->registry, r_class("UIView"), views, kMaxRegistered);
    bool ok = true;
    for (int i = 0; i < n; i++)
        if (is_ours(c, views[i])) ok = remove_view(c, views[i]) && ok;
    // Keep the list when something is left, so the next attempt finds it.
    return ok && send_main(c->registry, "removeAllObjects", 0, 0);
}

static bool remove_from_page(BBContext *c, uint64_t page)
{
    if (!r_responds(page, "viewWithTag:")) return false;
    const char *ids[2] = { kBannerID, kBoxID };
    for (int k = 0; k < 2; k++) {
        for (int tries = 0; tries < 4; tries++) {
            uint64_t view = r_msg2_main(page, "viewWithTag:", numeric_tag(ids[k]), 0, 0, 0);
            if (!r_last_main_ok()) return false;
            if (!ptr(view) || view == page || !is_ours(c, view)) break;
            if (!remove_view(c, view)) return false;
        }
    }
    return true;
}

// The page list views of one screen. Each one found is retained.
typedef struct {
    uint64_t page[kMaxPages];
    int count;
    uint64_t cls, scroll;
} BBPages;

static bool add_page(BBPages *p, uint64_t page)
{
    if (!ptr(page) || p->count >= kMaxPages) return false;
    for (int i = 0; i < p->count; i++) if (p->page[i] == page) return false;
    if (!(r_msg2(page, "isKindOfClass:", p->cls, 0, 0, 0) & 0xff)) return false;
    if (!ptr(r_msg2(page, "retain", 0, 0, 0, 0))) return false;
    p->page[p->count++] = page;
    return true;
}

static void add_pages(BBPages *p, uint64_t owner, const char *sel)
{
    uint64_t list = get_retained(owner, sel);
    uint64_t items[kMaxPages];
    int n = r_array_items_of_class(list, p->cls, items, kMaxPages);
    for (int i = 0; i < n; i++) add_page(p, items[i]);
    r_release(list);
}

static void add_indexed_pages(BBPages *p, uint64_t owner)
{
    if (!r_responds(owner, "iconListViewCount") || !r_responds(owner, "iconListViewAtIndex:")) return;
    uint64_t n = r_msg2_main(owner, "iconListViewCount", 0, 0, 0, 0);
    if (!r_last_main_ok() || n <= (uint64_t)p->count) return;   // nothing more than already found
    for (uint64_t i = 0; i < n && i < kMaxPages; i++) {
        uint64_t page = r_msg2_main(owner, "iconListViewAtIndex:", i, 0, 0, 0);
        if (r_last_main_ok()) add_page(p, page);
    }
}

// Every source of pages is read, so one that is short or stale leaves no page
// out. `listed` is how many came from the lists themselves; the rest were
// only found in the scroll view. `all` adds the Dock, for cleaning up.
static int pages_of(uint64_t manager, bool all, BBPages *p)
{
    memset(p, 0, sizeof(*p));
    p->cls = r_class("SBIconListView");
    if (!p->cls) return 0;
    uint64_t root = get(manager, "rootFolderController") ?: get(manager, "_rootFolderController");
    uint64_t folder = get_main(root, "folderView") ?: get_main(root, "rootFolderView") ?: get_main(root, "contentView");
    add_pages(p, root, "iconListViews");
    add_pages(p, folder, "iconListViews");
    add_indexed_pages(p, root);
    add_indexed_pages(p, folder);
    int listed = p->count;
    p->scroll = get_main(folder, "scrollView");
    if (!p->scroll && listed) p->scroll = get_main(p->page[0], "superview");
    add_pages(p, p->scroll, "subviews");
    if (all) add_pages(p, folder, "allIconListViews");
    return listed;
}

static void release_pages(BBPages *p)
{
    for (int i = 0; i < p->count; i++) release_view(p->page[i]);
    p->count = 0;
}

// Every Home Screen manager: the discovered ones, plus any other built-in
// scene's, so both of a Duo's screens are covered even when discovery found one.
static int managers_of(const LayoutScreens *screens, uint64_t *out, int cap)
{
    int n = 0;
    for (int i = 0; screens && i < screens->count && i < LayoutPostureCount; i++)
        if (screens->screen[i].manager) out[n++] = screens->screen[i].manager;

    uint64_t found[9] = { get(get(r_class("SBIconController"), "sharedInstance"), "iconManager") };
    int nf = 1;
    uint64_t cls = r_class("SBWindowScene");
    uint64_t set = cls ? get_retained(get(r_class("UIApplication"), "sharedApplication"), "connectedScenes") : 0;
    uint64_t scenesArr = get_retained(set, "allObjects");
    uint64_t scenes[8];
    int ns = r_array_items_of_class(scenesArr, cls, scenes, 8);
    for (int i = 0; i < ns; i++) {
        if (flag(scenes[i], "isIntegratedDisplayWindowScene") == 0) continue;
        found[nf++] = get(get_main(scenes[i], "homeScreenController"), "iconManager");
    }
    r_release(scenesArr);
    r_release(set);
    for (int i = 0; i < nf && n < cap; i++) {
        bool seen = !found[i];
        for (int j = 0; j < n; j++) seen = seen || out[j] == found[i];
        if (!seen) out[n++] = found[i];
    }
    return n;
}

static bool remove_all(BBContext *c, const LayoutScreens *screens)
{
    bool ok = remove_registered(c);
    uint64_t managers[kMaxManagers];
    int nm = managers_of(screens, managers, kMaxManagers);
    if (!nm) ok = false;
    for (int m = 0; m < nm; m++) {
        BBPages pages;
        pages_of(managers[m], true, &pages);
        for (int i = 0; i < pages.count; i++) ok = remove_from_page(c, pages.page[i]) && ok;
        release_pages(&pages);
    }
    printf(TAG "removed %d view(s) from %d screen(s)%s\n", c->removed, nm, ok ? "" : ", some failed");
    return ok;
}

static void forget_applied(void);

bool layout_banner_box_remove(void)
{
    forget_applied();
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    if (![d boolForKey:kDirty]) return true;
    BBContext c;
    bool ok = open_context(&c, false) && remove_all(&c, NULL);
    close_context(&c);
    if (ok) [d setBool:NO forKey:kDirty];
    return ok;
}

#pragma mark - Geometry

typedef struct {
    LayoutBBRect page, grid, content;
    bool empty;
} BBGeometry;

static bool sane(LayoutBBRect r)
{
    return isfinite(r.x) && isfinite(r.y) && isfinite(r.width) && isfinite(r.height) &&
           r.width >= 10 && r.height >= 10 && r.width <= 4000 && r.height <= 4000 &&
           fabs(r.x) <= 4000 && fabs(r.y) <= 4000;
}

// A page from the root folder's own lists is a Home Screen page unless it
// says it is something else. One found only in the scroll view has to say it
// is a Home Screen page.
static bool is_home_page(BBContext *c, uint64_t page, bool listed)
{
    if (flag(page, "isDock") == 1) return false;
    uint64_t loc = get(page, "iconLocation");
    if (!loc || !c->rootPrefix || !r_responds(loc, "hasPrefix:")) return listed;
    uint64_t root = r_msg2(loc, "hasPrefix:", c->rootPrefix, 0, 0, 0);
    if (!r_last_call_ok()) return listed;
    if (root & 0xff) return true;
    if (!listed) return false;
    char name[96] = "";
    bool known = r_read_nsstring(loc, name, sizeof(name));
    return !(known && (strstr(name, "Dock") || strstr(name, "Today") ||
                       strstr(name, "Library") || strstr(name, "Folder")));
}

// isEmpty follows what the page displays, which can lag behind its model.
static bool page_is_empty(uint64_t page)
{
    if (flag(page, "isEmpty") != 1) return false;
    uint64_t model = get(page, "model");
    return flag(model, "isEmpty") != 0;
}

// Rows holding icons, from the metrics' cell map. False when unknown.
static bool used_rows(uint64_t cells, int rows, int *first, int *last)
{
    int64_t end = integer(cells, "lastUsedRow", 0, -1);
    if (end < 0 || end >= rows) return false;
    *last = (int)end;
    *first = 0;
    if (!r_responds(cells, "numberOfUsedGridCellsInRow:")) return true;
    uint64_t sel = r_sel("numberOfUsedGridCellsInRow:");
    for (int r = 0; r < end; r++) {
        int64_t used = (int64_t)r_msg(cells, sel, r, 0, 0, 0);
        if (!r_last_call_ok()) return false;
        if (used > 0) break;
        *first = r + 1;
    }
    return true;
}

// Without metrics: the union of the icon views that exist.
static bool content_from_views(uint64_t page, LayoutBBRect *out)
{
    uint64_t cls = r_class("SBIconView");
    uint64_t subs = cls ? get_retained(page, "subviews") : 0;
    uint64_t views[64];
    int n = r_array_items_of_class(subs, cls, views, 64);
    double x0 = INFINITY, y0 = INFINITY, x1 = -INFINITY, y1 = -INFINITY;
    for (int i = 0; i < n; i++) {
        LayoutBBRect f;
        if (!read_struct(views[i], "frame", &f, sizeof(f)) || !sane(f)) continue;
        x0 = fmin(x0, f.x); y0 = fmin(y0, f.y);
        x1 = fmax(x1, f.x + f.width); y1 = fmax(y1, f.y + f.height);
    }
    r_release(subs);
    if (x1 <= x0) return false;
    *out = (LayoutBBRect){ x0, y0, x1 - x0, y1 - y0 };
    return true;
}

// Widgets keep their size when the grid is squeezed or icons shrink, so they
// can reach past their cells. Grows `content` to take them in.
static void include_widgets(uint64_t page, double labelRoom, LayoutBBRect *content)
{
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion < 27) return;
    if (flag(page, "modelHasNonDefaultSizedIcons") != 1 || !r_responds(page, "rectForIcon:")) return;
    uint64_t list = get_retained(page, "icons");
    uint64_t icons[64];
    int n = r_array_items_of_class(list, 0, icons, 64);
    if (n && r_responds(icons[0], "isWidgetIcon")) {
        uint64_t isWidget = r_sel("isWidgetIcon");
        double x0 = content->x, y0 = content->y, x1 = x0 + content->width, y1 = y0 + content->height;
        for (int i = 0, seen = 0; i < n && seen < kMaxWidgets; i++) {
            if (!(r_msg(icons[i], isWidget, 0, 0, 0, 0) & 0xff)) continue;
            seen++;
            LayoutBBRect r = {0};
            if (!r_msg2_main_struct_ret(page, "rectForIcon:", &r, sizeof(r), &icons[i], sizeof(icons[i]), NONE, NONE, NONE)) break;
            if (!sane(r)) continue;
            x0 = fmin(x0, r.x); y0 = fmin(y0, r.y);
            x1 = fmax(x1, r.x + r.width); y1 = fmax(y1, r.y + r.height + labelRoom);
        }
        *content = (LayoutBBRect){ x0, y0, x1 - x0, y1 - y0 };
    }
    r_release(list);
}

// `sibling`: the size of another page on the same screen, for one not laid out yet.
static bool page_geometry(uint64_t page, bool labels, bool needContent, LayoutBBRect sibling, BBGeometry *g)
{
    memset(g, 0, sizeof(*g));
    if (page_is_empty(page)) { g->empty = true; return true; }
    if (!read_struct(page, "bounds", &g->page, sizeof(g->page)) || !sane(g->page)) {
        if (!sane(sibling)) {
            printf(TAG "page has no usable size\n");
            return false;
        }
        g->page = (LayoutBBRect){ 0, 0, sibling.width, sibling.height };
    }
    bool haveGrid = read_struct(page, "iconLayoutRect", &g->grid, sizeof(g->grid)) && sane(g->grid);
    if (haveGrid && !needContent) return true;

    uint64_t metrics = haveGrid ? get_retained(page, "layoutMetrics") : 0;
    int cols = (int)integer(metrics, "columns", 0, 0), rows = (int)integer(metrics, "rows", 0, 0);
    BBSize icon = {0}, gap = {0};
    int first = 0, last = 0;
    bool known = cols > 0 && cols <= kMaxGrid && rows > 0 && rows <= kMaxGrid &&
        read_struct(metrics, "iconSize", &icon, sizeof(icon)) &&
        read_struct(metrics, "iconSpacing", &gap, sizeof(gap)) &&
        icon.width >= 10 && icon.height >= 10 && isfinite(gap.width) && isfinite(gap.height) &&
        used_rows(get(metrics, "gridCellInfo"), rows, &first, &last);
    r_release(metrics);
    if (known) {
        double w = cols * icon.width + (cols - 1) * gap.width;
        double h = rows * icon.height + (rows - 1) * gap.height;
        // The arithmetic only holds where the cells fill the layout rect.
        if (fabs(w - g->grid.width) <= 4 && fabs(h - g->grid.height) <= 4) {
            double step = icon.height + gap.height;
            g->content = (LayoutBBRect){ g->grid.x, g->grid.y + first * step, g->grid.width,
                                         (last - first) * step + icon.height + (labels ? kLayoutBBLabelRoom : 0) };
            include_widgets(page, labels ? kLayoutBBLabelRoom : 0, &g->content);
            return true;
        }
    }
    if (haveGrid) {
        g->content = g->grid;
        if (labels) g->content.height += kLayoutBBLabelRoom;
        return true;
    }
    if (!content_from_views(page, &g->content)) {
        printf(TAG "no grid geometry on this page, using its middle\n");
        double mx = fmin(30, g->page.width / 10), my = g->page.height / 8;
        g->content = (LayoutBBRect){ g->page.x + mx, g->page.y + my, g->page.width - 2 * mx, g->page.height - 2 * my };
    }
    g->grid = g->content;
    return true;
}

#pragma mark - Views

static bool near_rect(LayoutBBRect a, LayoutBBRect b)
{
    return fabs(a.x - b.x) < 1 && fabs(a.y - b.y) < 1 &&
           fabs(a.width - b.width) < 1 && fabs(a.height - b.height) < 1;
}

static bool has_frame(uint64_t view, LayoutBBRect frame)
{
    LayoutBBRect now = {0};
    return read_struct(view, "frame", &now, sizeof(now)) && near_rect(now, frame);
}

static bool try_frame(uint64_t view, LayoutBBRect frame, bool byCenter)
{
    if (byCenter) {
        LayoutBBRect size = { 0, 0, frame.width, frame.height };
        double center[2] = { frame.x + frame.width / 2, frame.y + frame.height / 2 };
        write_raw(view, "setBounds:", &size, sizeof(size));
        write_raw(view, "setCenter:", center, sizeof(center));
    } else {
        write_raw(view, "setFrame:", &frame, sizeof(frame));
    }
    return has_frame(view, frame);
}

// The read-back decides. Pauses are rationed so a stubborn view can't stall
// the whole apply.
static bool set_frame(BBContext *c, uint64_t view, LayoutBBRect frame)
{
    if (try_frame(view, frame, false) || try_frame(view, frame, true)) return true;
    static const unsigned pauses[] = { 250, 1000 };
    for (int i = 0; i < 2 && c->pauses < kMaxPauses; i++) {
        if (remote_call_duo_session_lost(NULL)) return false;
        c->pauses++;
        let_run(pauses[i]);
        if (try_frame(view, frame, i == 0) || try_frame(view, frame, i != 0)) return true;
    }
    printf(TAG "couldn't size a view to %.0fx%.0f\n", frame.width, frame.height);
    return false;
}

static bool is_registered(BBContext *c, uint64_t view)
{
    return (r_msg2(c->registry, "containsObject:", view, 0, 0, 0) & 0xff) != 0;
}

static uint64_t fresh_view(BBContext *c, const char *cls)
{
    uint64_t klass = r_class(cls);
    uint64_t view = get_main(klass, "new");
    if (view && !is_registered(c, view)) return view;
    // Another way to the same thing, in case the first answer was stale.
    uint64_t raw = get_main(klass, "alloc");
    view = raw ? get_main(raw, "init") : 0;
    return view && !is_registered(c, view) ? view : 0;
}

static void discard(BBContext *c, uint64_t view)
{
    r_msg2_main(view, "removeFromSuperview", 0, 0, 0, 0);
    r_msg2_main(c->registry, "removeObject:", view, 0, 0, 0);
}

static uint64_t new_view_from(BBContext *c, uint64_t view, const char *name, uint64_t id, LayoutBBRect frame)
{
    if (!view) {
        printf(TAG "couldn't create %s\n", name);
        return 0;
    }
    if (!send_main(view, "setAccessibilityIdentifier:", id, 0) ||
        !send_main(view, "setTag:", numeric_tag(name), 0) ||
        !send_main(view, "setUserInteractionEnabled:", 0, 0) ||
        !set_frame(c, view, frame) ||
        !send_main(c->registry, "addObject:", view, 0)) {
        release_view(view);
        return 0;
    }
    return view;
}

static uint64_t new_view(BBContext *c, const char *cls, const char *name, uint64_t id, LayoutBBRect frame)
{
    return new_view_from(c, fresh_view(c, cls), name, id, frame);
}

// Liquid Glass must be initialized with its effect; setting it later can leave
// it as a plain blur on some iOS builds. The effect already carries the tint.
static uint64_t fresh_liquid_view(BBContext *c)
{
    uint64_t raw = get_main(r_class("UIVisualEffectView"), "alloc");
    uint64_t view = 0;
    if (raw && r_responds(raw, "initWithEffect:")) {
        view = ptr(r_msg2_main(raw, "initWithEffect:", c->effect, 0, 0, 0));
        if (!r_last_main_ok()) view = 0;
    }
    return view && !is_registered(c, view) ? view : 0;
}

static uint64_t new_liquid_view(BBContext *c, LayoutBBRect frame)
{
    return new_view_from(c, fresh_liquid_view(c), kBoxID, c->boxID, frame);
}

// 1, 0, or -1 when unknown.
static int is_in(uint64_t view, uint64_t page)
{
    uint64_t parent = r_msg2_main(view, "superview", 0, 0, 0, 0);
    if (!r_last_main_ok()) return -1;
    return parent == page;
}

static bool attach(uint64_t page, uint64_t view, int index)
{
    for (int tries = 0; tries < 2; tries++) {
        r_msg2_main(page, "insertSubview:atIndex:", view, index, 0, 0);
        int in = is_in(view, page);
        if (in == 1) return true;
        if (in < 0) break;
    }
    r_msg2_main(view, "removeFromSuperview", 0, 0, 0, 0);
    printf(TAG "couldn't add a view to the page\n");
    return false;
}

// Hands the view over to the page and the registry.
static uint64_t place(BBContext *c, uint64_t page, uint64_t view, bool ok, int index)
{
    ok = ok && attach(page, view, index);
    if (!ok) discard(c, view);
    release_view(view);
    return ok ? view : 0;
}

#pragma mark Box styles

// UIGlassEffect is the Liquid Glass material of iOS 26 and later. Its regular
// style renders as a milky sheet on the Home Screen; the clear style is the
// see-through glass with lit edges. Only public API is used: the private
// _UIViewGlass tuning and interactive glass stay off.
static uint64_t make_liquid_effect(BBContext *c)
{
    NSInteger ios = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
    uint64_t cls = ios >= 26 ? r_class("UIGlassEffect") : 0;
    if (!cls) return 0;
    uint64_t effect = make_with(cls, "effectWithStyle:", kGlassClear);
    if (!effect) {
        printf(TAG "clear UIGlassEffect failed, trying regular\n");
        effect = make_with(cls, "effectWithStyle:", kGlassRegular);
    }
    if (!effect) {
        printf(TAG "couldn't create a UIGlassEffect\n");
        return 0;
    }
    // UIVisualEffectView alpha must stay at 1 for glass to render; use the
    // effect's tint color to carry the user's opacity instead.
    double alpha = c->opacity * kGlassTintScale;
    bool tinted = false;
    if (alpha > 0) {
        uint64_t tint = make(r_class("UIColor"), "colorWithWhite:alpha:", 1.0, alpha);
        if (tint) {
            tinted = send_main(effect, "setTintColor:", tint, 0);
            r_release(tint);
        }
        if (!tinted) printf(TAG "glass tint unavailable, using untinted glass\n");
    }
    return effect;
}

static void choose_style(BBContext *c, LayoutBoxStyle want)
{
    c->style = LayoutBoxFixed;
    c->blurAlpha = c->opacity;
    if (want == LayoutBoxFixed) return;
    uint64_t views = r_class("UIVisualEffectView");
    if (want == LayoutBoxLiquid) {
        if (views) c->effect = make_liquid_effect(c);
        if (c->effect) {
            c->style = LayoutBoxLiquid;
            return;
        }
        // A faint blur disappears over a dark wallpaper.
        c->blurAlpha = fmax(c->opacity, kFallbackBlurAlpha);
        log_user("[LAYOUT-EDITOR] Liquid Glass isn't available on this iOS version, so the box uses Frosted Glass.\n");
    }
    if (views) c->effect = make_with(r_class("UIBlurEffect"), "effectWithStyle:", kBlurMaterial);
    if (c->effect) {
        c->style = LayoutBoxFrosted;
        return;
    }
    log_user("[LAYOUT-EDITOR] Blur isn't available, so the box uses the fixed fill.\n");
}

#pragma mark Box corners

enum { kTopLeft = 1, kBottomRight = 8 };   // UIRectCorner

static bool read_double(uint64_t obj, const char *sel, uint64_t arg, double *out)
{
    if (!r_responds(obj, sel)) return false;
    uint64_t bits = r_msg2_main(obj, sel, arg, 0, 0, 0);
    if (!r_last_main_ok()) return false;
    memcpy(out, &bits, sizeof(*out));
    return isfinite(*out);
}

static bool same_radius(double a, double b) { return fabs(a - b) < 0.5; }

// Glass takes its shape from a corner configuration.
static bool round_glass(BBContext *c, uint64_t view, double radius)
{
    if (!r_responds(view, "setCornerConfiguration:")) return false;
    if (!c->corners || c->cornersRadius != radius) {
        r_release(c->corners);
        uint64_t r = make(r_class("UICornerRadius"), "fixedRadius:", radius, 0);
        c->corners = r ? make_with(r_class("UICornerConfiguration"), "configurationWithUniformRadius:", r) : 0;
        c->cornersRadius = radius;
        r_release(r);
    }
    return c->corners && send_main(view, "setCornerConfiguration:", c->corners, 0);
}

static void forget_corners(BBContext *c)
{
    r_release(c->corners);
    c->corners = 0;
}

static void lay_out(uint64_t view)
{
    send_main(view, "setNeedsLayout", 0, 0);
    send_main(view, "layoutIfNeeded", 0, 0);
}

// The radius a corner configuration gives the view, or -1 when unknown.
static double glass_radius(uint64_t view)
{
    double a, b;
    if (!read_double(view, "effectiveRadiusForCorner:", kTopLeft, &a) ||
        !read_double(view, "effectiveRadiusForCorner:", kBottomRight, &b)) return -1;
    return fmin(a, b);
}

static double layer_radius(uint64_t view)
{
    double r;
    return read_double(get_main(view, "layer"), "cornerRadius", 0, &r) ? r : -1;
}

// A clipped layer rounds every style. It is the fallback for Liquid Glass.
static bool round_layer(LayoutBoxStyle style, uint64_t view, uint64_t layer, double radius)
{
    bool ok = layer && write_double(layer, "setCornerRadius:", radius);
    if (ok && style != LayoutBoxFixed) ok = send_main(layer, "setMasksToBounds:", 1, 0);
    return ok;
}

// On the Home Screen glass joins a group shared by the whole screen, which
// draws it elsewhere and follows the layer's cornerRadius and cornerRadii.
// A corner configuration only fills in the second, so both are set.
static bool round_liquid(BBContext *c, uint64_t view, uint64_t layer, double radius)
{
    if (!round_glass(c, view, radius)) return false;
    write_double(layer, "setCornerRadius:", radius);
    return true;
}

static bool round_box(BBContext *c, uint64_t view, uint64_t layer, LayoutBBRect frame, bool *clipped)
{
    double radius = layout_bb_radius(frame, c->radius);
    *clipped = false;
    if (c->style == LayoutBoxLiquid) {
        if (round_liquid(c, view, layer, radius)) return true;
        printf(TAG "corner configuration unavailable, clipping the layer instead\n");
        *clipped = true;
    }
    return round_layer(c->style, view, layer, radius);
}

static double box_radius(uint64_t view, LayoutBoxStyle style, bool clipped)
{
    if (style == LayoutBoxLiquid && !clipped) {
        double r = glass_radius(view);
        return r >= 0 ? r : layer_radius(view);
    }
    return layer_radius(view);
}

// True when the box has its radius, or that can't be told.
static bool has_radius(const BBPlaced *p, LayoutBoxStyle style, double configured)
{
    double now = box_radius(p->box, style, p->clipped);
    return now < 0 || same_radius(now, layout_bb_radius(p->boxFrame, configured));
}

// Checks a placed box's corners and puts them back when they are wrong.
static void ensure_corners(BBContext *c, BBPlaced *p, bool fresh)
{
    if (!p->box) return;
    double want = layout_bb_radius(p->boxFrame, c->radius);
    bool liquid = c->style == LayoutBoxLiquid && !p->clipped;
    if (fresh && liquid) lay_out(p->box);
    double now = box_radius(p->box, c->style, p->clipped);
    if (now < 0) return;
    if (same_radius(now, want)) {
        // Keep the layer's own radius in step for the shared glass group.
        if (liquid && !fresh) {
            uint64_t layer = get_main(p->box, "layer");
            double r;
            if (read_double(layer, "cornerRadius", 0, &r) && !same_radius(r, want))
                write_double(layer, "setCornerRadius:", want);
        }
        return;
    }
    printf(TAG "screen %d page %d: box corner radius is %.0f, wanted %.0f\n", p->screen, p->index, now, want);

    uint64_t layer = get_main(p->box, "layer");
    if (liquid) {
        forget_corners(c);
        if (round_liquid(c, p->box, layer, want)) {
            lay_out(p->box);
            now = box_radius(p->box, c->style, false);
            if (same_radius(now, want)) return;
        }
        printf(TAG "screen %d page %d: corner configuration didn't hold, clipping the layer instead\n",
               p->screen, p->index);
        p->clipped = true;
    }
    round_layer(c->style, p->box, layer, want);
    now = layer_radius(p->box);
    if (!same_radius(now, want))
        printf(TAG "screen %d page %d: box corner radius is still %.0f, wanted %.0f\n", p->screen, p->index, now, want);
}

static uint64_t add_box(BBContext *c, uint64_t page, LayoutBBRect frame, bool *clipped)
{
    bool glass = c->style != LayoutBoxFixed;
    uint64_t view;
    bool ok;
    uint64_t layer;
    if (c->style == LayoutBoxLiquid) {
        // initWithEffect: is required for Liquid Glass; setEffect: + alpha < 1
        // degrades to a plain blur or transparent shape on physical devices.
        view = new_liquid_view(c, frame);
        if (!view) return 0;
        layer = get_main(view, "layer");
        ok = layer && round_box(c, view, layer, frame, clipped);
        if (!ok) printf(TAG "couldn't round the liquid glass box\n");
    } else {
        view = new_view(c, glass ? "UIVisualEffectView" : "UIView", kBoxID, c->boxID, frame);
        if (!view) return 0;
        layer = get_main(view, "layer");
        ok = layer && (glass ? send_main(view, "setEffect:", c->effect, 0) &&
                                    write_double(view, "setAlpha:", c->blurAlpha)
                              : send_main(view, "setBackgroundColor:", c->fill, 0));
        ok = ok && round_box(c, view, layer, frame, clipped);   // before the view joins the page
    }
    if (ok) {
        send_main(view, "setAccessibilityElementsHidden:", 1, 0);
        write_double(layer, "setZPosition:", -2);   // behind icons inserted later
    }
    return place(c, page, view, ok, 0);
}

static uint64_t add_banner(BBContext *c, uint64_t page, LayoutBBRect frame, int index)
{
    uint64_t view = new_view(c, "UILabel", kBannerID, c->bannerID, frame);
    if (!view) return 0;
    bool ok = send_main(view, "setText:", c->text, 0) &&
              send_main(view, "setFont:", c->font, 0) &&
              send_main(view, "setTextColor:", c->textColor, 0);
    if (ok) {
        send_main(view, "setNumberOfLines:", 1, 0);
        send_main(view, "setAdjustsFontSizeToFitWidth:", 1, 0);
        write_double(view, "setMinimumScaleFactor:", 0.6);
        if (c->shadowColor) {
            BBSize offset = { 0, 1 };
            send_main(view, "setShadowColor:", c->shadowColor, 0);
            write_raw(view, "setShadowOffset:", &offset, sizeof(offset));
        }
        uint64_t layer = get_main(view, "layer");
        if (layer) write_double(layer, "setZPosition:", -1);
    }
    return place(c, page, view, ok, index);
}

#pragma mark - Apply

static double clampd(double v, double lo, double hi, double fallback)
{
    return isfinite(v) ? fmin(fmax(v, lo), hi) : fallback;
}

// The last apply, for layout_banner_box_verify. The registry keeps the views
// alive; pages are only compared, never messaged, unless found again.
static struct {
    bool active;
    int pid;
    uint64_t gen;
    LayoutBannerBox values;
    char text[kLayoutBannerMaxLength * 4 + 8];
    LayoutScreens screens;
    bool haveScreens;
    BBPlaced placed[kMaxPlaced];
    int count;
} gApplied;

static void forget_applied(void) { memset(&gApplied, 0, sizeof(gApplied)); }

static BBPlaced *placed_on(uint64_t page)
{
    for (int i = 0; i < gApplied.count; i++) if (gApplied.placed[i].page == page) return &gApplied.placed[i];
    return NULL;
}

static bool load_resources(BBContext *c, LayoutBannerBox *v)
{
    bool ok = true;
    uint64_t colors = r_class("UIColor");
    c->rootPrefix = ptr(r_nsstr_retained("SBIconLocationRoot"));
    if (v->banner) {
        c->text = ptr(r_nsstr_retained(v->text));
        c->font = make(r_class("UIFont"), "systemFontOfSize:weight:", v->fontSize, kLayoutBBBannerWeight);
        c->textColor = get_retained(colors, "whiteColor");
        c->shadowColor = make(colors, "colorWithWhite:alpha:", 0, 0.35);
        if (!c->text || !c->font || !c->textColor) {
            printf(TAG "banner resources unavailable\n");
            v->banner = ok = false;
        }
    }
    if (v->box) {
        c->opacity = v->opacity;
        c->radius = v->radius;
        choose_style(c, v->style);
        if (c->style == LayoutBoxFixed) c->fill = make(colors, "colorWithWhite:alpha:", kLayoutBBBoxWhite, v->opacity);
        if (!c->fill && !c->effect) {
            printf(TAG "box color unavailable\n");
            v->box = ok = false;
        }
    }
    return ok;
}

// Makes sure one view sits on its page at its frame. True when it does.
static bool ensure_view(BBContext *c, uint64_t page, uint64_t *view, LayoutBBRect frame, bool *clipped, int index)
{
    bool box = clipped != NULL;
    if (*view && is_registered(c, *view)) {
        int in = is_in(*view, page);
        if (in == 1 && has_frame(*view, frame)) return true;
        if (in < 0) return false;
        if (set_frame(c, *view, frame) && (in || attach(page, *view, index))) return true;
        discard(c, *view);
    }
    *view = box ? add_box(c, page, frame, clipped) : add_banner(c, page, frame, index);
    return *view != 0;
}

static bool ensure_placed(BBContext *c, BBPlaced *p)
{
    bool ok = true;
    if (p->boxWanted) {
        uint64_t before = p->box;
        ok = ensure_view(c, p->page, &p->box, p->boxFrame, &p->clipped, 0);
        if (ok) ensure_corners(c, p, p->box != before);
    }
    if (p->bannerWanted) ok = ensure_view(c, p->page, &p->banner, p->bannerFrame, NULL, p->box ? 1 : 0) && ok;
    return ok;
}

// Covers every page: new ones get their views, known ones are checked.
static bool decorate(BBContext *c, const LayoutBannerBox *v, bool again)
{
    uint64_t managers[kMaxManagers];
    int nm = managers_of(gApplied.haveScreens ? &gApplied.screens : NULL, managers, kMaxManagers);
    if (!nm) return false;
    bool ok = true;
    bool seen[kMaxPlaced] = {0};

    for (int m = 0; m < nm; m++) {
        BBPages pages;
        int listed = pages_of(managers[m], false, &pages);
        if (!pages.count) {
            printf(TAG "screen %d: no pages found\n", m);
            // A screen that was only found along the way may not be built yet.
            if (!gApplied.haveScreens || m < gApplied.screens.count) ok = false;
            continue;
        }
        LayoutBBRect viewport = {0}, sibling = {0};
        read_struct(pages.scroll, "bounds", &viewport, sizeof(viewport));
        for (int i = 0; i < pages.count && !sane(sibling); i++)
            if (!read_struct(pages.page[i], "bounds", &sibling, sizeof(sibling))) sibling = (LayoutBBRect){0};
        uint64_t lastConfig = 0;
        bool labels = v->labels;
        int covered = 0, wanted = 0;
        for (int i = 0; i < pages.count; i++) {
            uint64_t page = pages.page[i];
            BBPlaced *p = placed_on(page);
            bool held = true;
            if (!p) {
                if (!is_home_page(c, page, i < listed)) continue;
                if (!r_responds(page, "insertSubview:atIndex:")) { ok = false; continue; }
                if (v->box && v->labels) {
                    uint64_t config = get(get(page, "layout"), "layoutConfiguration");
                    if (config != lastConfig) {
                        lastConfig = config;
                        labels = flag(config, "showsLabels") != 0;
                    }
                }
                BBGeometry g;
                if (!page_geometry(page, labels, v->box, sibling, &g)) { wanted++; ok = false; continue; }
                if (g.empty) continue;
                if (gApplied.count >= kMaxPlaced) { ok = false; continue; }
                p = &gApplied.placed[gApplied.count++];
                *p = (BBPlaced){ .page = page, .boxWanted = v->box, .bannerWanted = v->banner, .screen = m, .index = i };
                bool fullWidth = !sane(viewport) || g.page.width >= viewport.width - 1;
                p->boxFrame = layout_bb_fit_box(layout_bb_box_rect(g.content, v->padding), g.page, fullWidth);
                p->bannerFrame = layout_bb_banner_rect(g.grid, g.page.height, v->top, v->fontSize);
                if (p->boxWanted) {
                    LayoutBBRect b = p->boxFrame;
                    p->box = sane(b) ? add_box(c, page, b, &p->clipped) : 0;
                    if (!p->box) printf(TAG "screen %d page %d: couldn't add the box\n", m, i);
                    ensure_corners(c, p, true);
                }
                if (p->bannerWanted) {
                    p->banner = add_banner(c, page, p->bannerFrame, p->box ? 1 : 0);
                    if (!p->banner) printf(TAG "screen %d page %d: couldn't add the banner\n", m, i);
                }
            } else if (!seen[p - gApplied.placed]) {
                p->screen = m; p->index = i;
                held = ensure_placed(c, p);
            }
            seen[p - gApplied.placed] = true;
            wanted++;
            if (held && (!p->boxWanted || p->box) && (!p->bannerWanted || p->banner)) covered++;
            else ok = false;
        }
        printf(TAG "screen %d: %d of %d page(s) decorated%s\n", m, covered, wanted, again ? " (checked)" : "");
        release_pages(&pages);
    }

    // Pages SpringBoard replaced in the meantime.
    int kept = 0;
    for (int i = 0; i < gApplied.count; i++) {
        BBPlaced p = gApplied.placed[i];
        if (seen[i]) { gApplied.placed[kept++] = p; continue; }
        if (p.box && is_registered(c, p.box)) discard(c, p.box);
        if (p.banner && is_registered(c, p.banner)) discard(c, p.banner);
    }
    gApplied.count = kept;
    return ok;
}

bool layout_banner_box_apply(const LayoutScreens *screens, const LayoutBannerBox *in)
{
    LayoutBannerBox v = in ? *in : (LayoutBannerBox){0};
    if (v.banner && (!v.text || !v.text[0])) {
        log_user("[LAYOUT-EDITOR] The banner has no text, so it wasn't added.\n");
        v.banner = false;
    }
    if (!v.banner && !v.box) return layout_banner_box_remove();
    v.fontSize = clampd(v.fontSize, kLayoutBannerFontMin, kLayoutBannerFontMax, kLayoutBannerFontStock);
    v.top = clampd(v.top, kLayoutBannerTopMin, kLayoutBannerTopMax, kLayoutBannerTopStock);
    v.opacity = clampd(v.opacity, 0, 1, (double)kLayoutBoxOpacityStock / 100.0);
    v.radius = clampd(v.radius, kLayoutBoxRadiusMin, kLayoutBoxRadiusMax, kLayoutBoxRadiusStock);
    v.padding = clampd(v.padding, kLayoutBoxPaddingMin, kLayoutBoxPaddingMax, kLayoutBoxPaddingStock);
    if (v.style < LayoutBoxFixed || v.style >= LayoutBoxStyleCount) v.style = LayoutBoxFixed;

    forget_applied();
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    BBContext c;
    if (!open_context(&c, true)) {
        printf(TAG "setup failed\n");
        close_context(&c);
        return false;
    }
    if (([d boolForKey:kDirty] || integer(c.registry, "count", 0, 0) > 0) && !remove_all(&c, screens)) {
        close_context(&c);   // adding now could stack a second set
        return false;
    }
    [d setBool:YES forKey:kDirty];   // before anything is added

    // Let SpringBoard finish rebuilding pages after the layout change.
    if (remote_call_duo_session_active()) let_run(400);

    bool loaded = load_resources(&c, &v);
    bool ok = loaded;
    int added = 0;
    if (v.banner || v.box) {
        gApplied.active = true;
        gApplied.pid = remote_call_current_pid();
        gApplied.gen = remote_call_current_process_generation();
        gApplied.values = v;
        gApplied.values.style = c.style;
        strlcpy(gApplied.text, v.banner ? v.text : "", sizeof(gApplied.text));
        gApplied.values.text = gApplied.text;
        if (screens) { gApplied.screens = *screens; gApplied.haveScreens = true; }

        decorate(&c, &gApplied.values, false);
        let_run(remote_call_duo_session_active() ? 400 : 150);
        ok = decorate(&c, &gApplied.values, true) && loaded;
        for (int i = 0; i < gApplied.count; i++)
            added += (gApplied.placed[i].box != 0) + (gApplied.placed[i].banner != 0);
    }
    close_context(&c);
    printf(TAG "added %d view(s) on %d page(s), ok=%d\n", added, gApplied.count, ok);
    return ok;
}

// Cheap look: is every view still where it was put, and is no page new?
static bool all_in_place(BBContext *c)
{
    uint64_t managers[kMaxManagers];
    int nm = managers_of(gApplied.haveScreens ? &gApplied.screens : NULL, managers, kMaxManagers);
    int found = 0;
    for (int m = 0; m < nm; m++) {
        BBPages pages;
        int listed = pages_of(managers[m], false, &pages);
        bool fine = true;
        for (int i = 0; i < pages.count && fine; i++) {
            BBPlaced *p = placed_on(pages.page[i]);
            if (p) {
                found++;
                fine = (!p->boxWanted || (p->box && is_in(p->box, p->page) == 1 && has_frame(p->box, p->boxFrame) &&
                                       has_radius(p, gApplied.values.style, gApplied.values.radius))) &&
                       (!p->bannerWanted || (p->banner && is_in(p->banner, p->page) == 1 && has_frame(p->banner, p->bannerFrame)));
            } else {
                fine = !is_home_page(c, pages.page[i], i < listed) || page_is_empty(pages.page[i]);
            }
        }
        release_pages(&pages);
        if (!fine) return false;
    }
    return found == gApplied.count;
}

bool layout_banner_box_verify(void)
{
    if (!gApplied.active) return true;
    if (gApplied.pid != remote_call_current_pid() || gApplied.gen != remote_call_current_process_generation()) {
        forget_applied();
        return true;
    }
    BBContext c;
    if (!open_context(&c, false) || !c.registry) {
        close_context(&c);
        return false;
    }
    if (remote_call_duo_session_active()) let_run(200);
    c.rootPrefix = ptr(r_nsstr_retained("SBIconLocationRoot"));
    bool ok = true;
    if (!all_in_place(&c)) {
        r_release(c.rootPrefix);
        c.rootPrefix = 0;
        LayoutBannerBox v = gApplied.values;
        ok = load_resources(&c, &v) && decorate(&c, &v, true);
    }
    close_context(&c);
    forget_applied();   // once per apply
    return ok;
}
