//
//  layout_banner_box.h
//  The Layout Editor's text banner and background box on Home Screen pages.
//  Both are plain views added to each page's SBIconListView; nothing in
//  SpringBoard is hooked. Session must be open.
//

#ifndef layout_banner_box_h
#define layout_banner_box_h

#include <stdbool.h>
#include <math.h>
#import "layout_screens.h"

enum {
    kLayoutBannerFontMin = 12, kLayoutBannerFontMax = 48, kLayoutBannerFontStock = 28,
    kLayoutBannerTopMin = 0, kLayoutBannerTopMax = 500, kLayoutBannerTopStock = 60,
    kLayoutBoxOpacityMin = 0, kLayoutBoxOpacityMax = 100, kLayoutBoxOpacityStock = 20,
    kLayoutBoxRadiusMin = 0, kLayoutBoxRadiusMax = 40, kLayoutBoxRadiusStock = 24,
    kLayoutBoxPaddingMin = -20, kLayoutBoxPaddingMax = 60, kLayoutBoxPaddingStock = 16,
    kLayoutBannerMaxLength = 60,
};

// Stored in the defaults; keep the numbers stable.
typedef enum {
    LayoutBoxFixed = 0,     // solid fill
    LayoutBoxFrosted = 1,   // UIBlurEffect material
    LayoutBoxLiquid = 2,    // UIGlassEffect, frosted where that is missing
    LayoutBoxStyleCount,
} LayoutBoxStyle;

typedef struct {
    bool banner, box;
    const char *text;          // UTF-8; an empty banner isn't added
    double fontSize, top;      // points; top is measured from the page's top
    LayoutBoxStyle style;
    double opacity;            // 0..1; the fill's alpha, or the glass view's
    double radius, padding;    // padding grows the box; negative shrinks it
    bool labels;               // leave room for icon labels inside the box
} LayoutBannerBox;

typedef struct { double x, y, width, height; } LayoutBBRect;

// Room below the last row of icons for their labels.
#define kLayoutBBLabelRoom 20.0
// The box's fill, before opacity.
#define kLayoutBBBoxWhite 1.0
#define kLayoutBBBannerWeight 0.3   // UIFontWeightSemibold

// Geometry shared by SpringBoard and the editor's preview.

// The box around `content`. Negative padding never takes more than a quarter
// of either side.
static inline LayoutBBRect layout_bb_box_rect(LayoutBBRect content, double padding)
{
    double px = fmax(padding, -content.width / 4), py = fmax(padding, -content.height / 4);
    return (LayoutBBRect){ content.x - px, content.y - py, content.width + 2 * px, content.height + 2 * py };
}

// Keeps the box inside a page that spans the screen. A page only as wide as
// its grid (the Duo's inner screen) lets the box extend past its sides.
static inline LayoutBBRect layout_bb_fit_box(LayoutBBRect box, LayoutBBRect page, bool fullWidth)
{
    double x0 = box.x, x1 = box.x + box.width, y0 = box.y, y1 = box.y + box.height;
    if (fullWidth) { x0 = fmax(x0, page.x); x1 = fmin(x1, page.x + page.width); }
    y0 = fmax(y0, page.y); y1 = fmin(y1, page.y + page.height);
    return (LayoutBBRect){ x0, y0, x1 - x0, y1 - y0 };
}

static inline double layout_bb_radius(LayoutBBRect box, double radius)
{
    return fmax(fmin(radius, fmin(box.width, box.height) / 2), 0);
}

// One line of text across the grid's width, kept on the page.
static inline LayoutBBRect layout_bb_banner_rect(LayoutBBRect grid, double pageHeight, double top, double fontSize)
{
    double h = ceil(fontSize * 1.3);
    return (LayoutBBRect){ grid.x, fmax(fmin(top, pageHeight - h), 0), grid.width, h };
}

// Replaces the banner and box on every Home Screen page of every screen.
// With both off this only removes earlier ones, and costs nothing when there
// are none. `screens` may be NULL to look the screens up. Returns false when
// something couldn't be added or removed; the rest is still done.
bool layout_banner_box_apply(const LayoutScreens *screens, const LayoutBannerBox *values);
// After the rest of a run: puts back any banner or box of the last apply that
// went missing or lost its size. Does nothing when none was applied.
bool layout_banner_box_verify(void);
// Removes every banner and box this module added.
bool layout_banner_box_remove(void);

#endif
