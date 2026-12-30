//
//  layout_editor.h
//  Glue for the in-app Layout Editor. Most values live in the existing
//  SBCustomizer and Home Layout Extras settings and are applied by those two
//  modules; layout_screens handles the Duo's two screens, labels and widgets.
//

#ifndef layout_editor_h
#define layout_editor_h

#import <Foundation/Foundation.h>
#include <stdbool.h>
#import "layout_screens.h"
#import "layout_banner_box.h"

typedef enum {
    LayoutEditorCols,
    LayoutEditorRows,
    LayoutEditorDockIcons,
    LayoutEditorLeft,
    LayoutEditorRight,
    LayoutEditorTop,
    LayoutEditorBottom,
    LayoutEditorDockLeft,
    LayoutEditorDockRight,
    LayoutEditorHomeScale,
    LayoutEditorDockScale,
    LayoutEditorWidgetScale,
    LayoutEditorLandscapeCols,
    LayoutEditorLandscapeRows,
    LayoutEditorFirstPageIcons,
    LayoutEditorOtherPageIcons,
    LayoutEditorBannerFontSize,
    LayoutEditorBannerTop,
    LayoutEditorBoxOpacity,
    LayoutEditorBoxRadius,
    LayoutEditorBoxPadding,
    LayoutEditorBadgeScale,
    LayoutEditorFieldCount,
} LayoutEditorField;

// Ranges match what sbcustomizer and the Home Layout Extras page accept.
typedef struct {
    const char *title;
    const char *unit;
    int min, max, stock;
} LayoutEditorFieldInfo;

typedef struct {
    int value[LayoutEditorFieldCount];
    bool hideLabels;
    bool dockLabels;
    bool landscape;
    bool arrangePages;
    bool autoDock;
    bool badgeSync;                // badges follow the Home icon scale; shared, like their own value
    bool banner, box;              // shared by both screens, like their values
    LayoutBoxStyle boxStyle;
    LayoutWidgetSize widgetSize;   // one-shot: back to Keep once applied
} LayoutEditorConfig;

LayoutEditorFieldInfo layout_editor_field_info(LayoutEditorField field);
// Whether a field can differ between the folded and unfolded screen.
bool layout_editor_field_per_screen(LayoutEditorField field);
const char *layout_editor_widget_size_title(LayoutWidgetSize size);
const char *layout_editor_box_style_title(LayoutBoxStyle style);
// The badge scale in percent that applies: the Home icon scale while synced.
int layout_editor_badge_scale(LayoutEditorConfig config);
LayoutEditorConfig layout_editor_stock_config(void);
LayoutEditorConfig layout_editor_clamped(LayoutEditorConfig config);
LayoutEditorConfig layout_editor_load(void);
// Writes the shared values only; the enable switches belong to the caller.
void layout_editor_save(LayoutEditorConfig config);

// Per-screen mode. Unsaved per-screen values start from the shared ones.
bool layout_editor_per_screen(void);
void layout_editor_set_per_screen(bool on);
LayoutEditorConfig layout_editor_load_screen(LayoutPosture posture);
void layout_editor_save_screen(LayoutPosture posture, LayoutEditorConfig config);

NSString *layout_editor_dock_app(void);
void layout_editor_set_dock_app(NSString *bundleID);
NSString *layout_editor_default_dock_app(void);
NSString *layout_editor_banner_text(void);
void layout_editor_set_banner_text(NSString *text);
NSString *layout_editor_default_banner_text(void);
// Trimmed, on one line and within kLayoutBannerMaxLength.
NSString *layout_editor_clean_banner_text(NSString *text);

// Provided by SettingsViewController.m, which owns the session.
NSObject *settings_layout_editor_rc_lock(void);
bool settings_layout_editor_session_ready(void);

// Applies the grid, then spacing and scale, under the remote session lock.
// Landscape grid, page arrangement, the Dock app and widget settings come
// from the saved settings. Returns false without a session, so the caller can
// queue a normal run. Blocking; call off the main thread.
bool layout_editor_apply_in_session(int cols, int rows, int dockIcons,
                                    double left, double right, double top, double bottom,
                                    double dockLeft, double dockRight,
                                    double homeScalePct, double dockScalePct,
                                    bool hideLabels);
// In per-screen mode, applies the set for the posture in use.
bool layout_editor_apply_saved_in_session(void);
// Undoes what only the editor changes. Session must be open.
bool layout_editor_restore_in_session(void);
// Removes only the banner, the box and the badge scale, for when the editor is off but one of the
// tweaks it rides on still runs. Cheap no-op when there are none.
void layout_editor_remove_decorations_in_session(void);
// At the end of a run that applied the editor: puts back any banner or box
// that later steps or SpringBoard dropped. Cheap no-op when there are none.
void layout_editor_verify_decorations_in_session(void);

#endif
