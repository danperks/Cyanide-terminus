//
//  layout_screens.h
//  SpringBoard side of the Layout Editor for what sbcustomizer and
//  darksword_layout don't cover: the iPhone Duo's two Home Screens, label
//  visibility in both directions, and widget sizing. Session must be open.
//

#ifndef layout_screens_h
#define layout_screens_h

#include <stdbool.h>
#include <stdint.h>

typedef enum {
    LayoutPostureFolded = 0,
    LayoutPostureUnfolded = 1,
    LayoutPostureCount = 2,
} LayoutPosture;

// Widget grid sizes offered. Keep leaves every widget as it is.
typedef enum {
    LayoutWidgetKeep = 0,
    LayoutWidgetSmall,    // 2x2
    LayoutWidgetMedium,   // 4x2
    LayoutWidgetLarge,    // 4x4
    LayoutWidgetSizeCount,
} LayoutWidgetSize;

typedef struct {
    int cols, rows;
    double left, right, top, bottom;   // added to the stock insets, never negative
    double dockLeft, dockRight;
    double homeScale, dockScale, widgetScale;
    double badgeScale;                 // 0 leaves badges alone
} LayoutScreenValues;

typedef struct {
    uint64_t scene, controller, manager, provider, config;
    double width, height;
    bool primary;   // the manager SBIconController hands out
} LayoutScreen;

typedef struct {
    LayoutScreen screen[LayoutPostureCount];   // indexed by posture
    int count;                                 // 1 on single-screen devices
    LayoutPosture active;
} LayoutScreens;

// True on hardware known to have two built-in screens, or once an apply found two.
bool layout_screens_device_is_foldable(void);

// Finds the Home Screen of each built-in display and which one is active.
// Single-screen devices report one screen, active = folded.
bool layout_screens_discover(LayoutScreens *out);

// Sets label visibility on every screen's Home Screen and folder layout, in
// both directions. Takes effect when the pages are rebuilt.
void layout_screens_set_labels(const LayoutScreens *screens, bool hide);
// Records that Cyanide hid labels earlier, so showing them again is allowed.
void layout_screens_note_labels_hidden(void);
// Gives the separate widget-page layout of each screen the main layout's grid,
// so SpringBoard keeps every page on the main layout through edit mode.
// Call after the grid is set and before the pages are rebuilt.
void layout_screens_sync_widget_pages(const LayoutScreens *screens);
// After the rebuild: hides labels per icon view on pages the layout setting
// didn't reach. Returns the number of views changed.
int layout_screens_finish_labels(const LayoutScreens *screens, bool hide);

// Scales widgets on every screen. values[posture].widgetScale is used; with
// one screen, values[0]. A missing selector makes this a logged no-op.
void layout_screens_scale_widgets(const LayoutScreens *screens, const LayoutScreenValues *values);

// Scales notification badges on every Home Screen page and in the Dock of
// every screen. values[posture].badgeScale is used; with one screen, values[0].
// Call after the pages are rebuilt and the Dock has its transform. Returns
// false when a badge size couldn't be confirmed.
bool layout_screens_scale_badges(const LayoutScreens *screens, const LayoutScreenValues *values);
// Puts the stock badge size back. Cheap no-op when it wasn't changed.
bool layout_screens_restore_badges(void);

// Moves Home Screen widgets to `size` where the widget supports it and it
// fits both the page and the cols x rows grid about to be applied. Call
// before changing the grid. Returns how many changed, or -1 when skipped.
int layout_screens_resize_widgets(const LayoutScreens *screens, LayoutWidgetSize size, int cols, int rows);

// Two-screen devices: writes each screen's own layout and rebuilds its pages.
// The grid comes from values[active], since both screens share one icon model.
bool layout_screens_apply(const LayoutScreens *screens, const LayoutScreenValues *values, bool hideLabels);

// Puts back what this module changed (widget and badge scale, per-screen layout).
// Cheap no-op when nothing was changed. Call before darksword_layout_restore_in_session,
// which rebuilds the pages of a single-screen device.
bool layout_screens_restore(void);

#endif
