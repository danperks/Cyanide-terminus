# Layout Editor

The Layout Editor edits the Home Screen grid, Dock, page arrangement, labels,
icon and badge scale, margins, widgets, a text banner and a background box with a live
preview.

| File | Role |
| --- | --- |
| `Cyanide/LayoutEditorViewController.m` | Editor UI and preview |
| `Cyanide/tweaks/layout_editor.m` | Saved values and apply order |
| `Cyanide/tweaks/layout_screens.m` | Duo screens, label visibility, widget and badge sizing |
| `Cyanide/tweaks/layout_banner_box.m` | Text banner and background box views |
| `Cyanide/tweaks/sbcustomizer.m`, `darksword_layout.m` | Existing grid, Dock, spacing and icon scale code |

Shared values use the existing `SBC*` and Layout Extras keys, so the editor
and the SBCustomizer page stay in sync. Applying goes through the normal run,
which also handles Dock labels.

## Labels

`hideLabels` always reached `sbcustomizer_apply_in_session`. The gaps were in
what happened next:

- `setShowsLabels:` on the layout configuration only affects icon views built
  afterwards. The per-view pass only reaches loaded pages and is lost when
  views are rebuilt.
- `sbcustomizer` only edits the manager from `SBIconController`. On an iPhone
  Duo that is the outer screen, so the inner screen kept its labels.
- Nothing set `showsLabels` back, so turning the switch off needed a respring.

The editor now sets `showsLabels` on the Home Screen and folder configurations
of every screen before the pages are rebuilt, in both directions. Labels are
shown again only when Cyanide hid them. The widget-page configuration gets
the same value (see below). A per-view pass afterwards covers pages that use
another configuration.

## Per-screen configuration (iPhone Duo)

Each built-in display has its own `SBWindowScene`, home screen controller,
icon manager and layout provider. Both show one icon model.

- Values are stored as `LayoutEditorFolded*` and `LayoutEditorUnfolded*`.
  `LayoutEditorPerScreen` turns the mode on.
- Margins, icon scale, widget scale and Dock adjustments are written to both
  screens in one apply, so they hold across folding.
- The grid is shared by the icon model. The grid of the screen in use at apply
  time is used for both, and landscape matches portrait as it does stock.
- Posture comes from `activeDisplayWindowScene`, then
  `+[SBHomeScreenController activeDisplayHomeScreenController]`, then the
  active scene's bounds. iOS 27.1 has no `SBDisplayPose` class. Single-screen
  devices use the folded set.
- Added margins are reduced together when less than 120 x 160 pt would remain.
  Icon size is kept within 30-140 pt.
- The Duo's side Dock ignores icon size and insets in its configuration. Dock
  scale (50-150%) and offset use a transform on `mainPlatterView` and its
  sibling `touchReceivingView`. Dock margins shift the Dock along its edge.

## Widgets

Findings from iOS 27.1:

| Lever | Result |
| --- | --- |
| `setWidgetScaleFactor:forGridSizeClass:orientation:` | Present. No visible change on its own. |
| `portraitAdditionalWidgetLayoutInsets`, `landscapeAdditionalWidgetLayoutInsets` | Present. No visible change. Unused. |
| `setIconImageInfo:forGridSizeClass:orientation:` | Changes the drawn size and keeps the widget centred in its cells. |
| `-[SBHIconManager changeSizeOfWidgetIcon:toSizeClass:animated:completionHandler:]` | Changes a widget's grid size, as the system resize does. |

**Scale** (50-120%, `LayoutEditorWidgetScalePct`) sets the image info and the
scale factor together, the way SpringBoard pairs them on the Duo's inner
screen. Each screen has its own configuration, so the scale can differ per
posture. Stock values are remembered and restored.

**Grid size** (`LayoutEditorWidgetGridSize`: Keep, 2x2, 4x2, 4x4) is one
request for all Home Screen widgets. It rewrites the saved Home Screen, so it
runs once and returns to Keep. It is shared by both screens. Widget stacks,
widgets that don't support the size, and sizes that don't fit the current or
requested grid are skipped. At most 24 widgets change per apply, and a call
with an unknown outcome is never repeated.

**Fallback.** Widget controls appear only on iPhones with iOS 27 or later.
If a required selector is missing, that step logs a message and does nothing.

### Widget-page configuration

On iPhones `SBIconLocationRootWithWidgets` is a copy of `SBIconLocationRoot`.
When the two differ in portrait grid or insets, SpringBoard moves pages with
widgets to the second one the next time they change, for example when an icon
is lifted in edit mode. Those pages then used the stock grid and showed labels
again.

The editor copies the main grid and label setting to that configuration on
SpringBoard's main thread, and icon size, insets and widget sizes as well.
Every page then stays on `SBIconLocationRoot`, as it does stock, and a page
that had already moved is sent back. Nothing is hooked or re-applied during
editing. iPads, and icon models with a widget-page grid of their own, are
skipped. `kSBCWidgetPageLayoutEnabled` in `sbcustomizer.m` stays off for the
standalone SBCustomizer.

Resizing runs before the grid changes. If the two grids still differ, it is
refused until 4x6 is applied or the device resprings.

## Badge scale

Notification badges scale from 25% to 250% on every Home Screen page and in
the Dock of each screen. By default they follow the Home icon scale
(`LayoutEditorBadgeSyncsWithAppScale`), which in per-screen mode is each
screen's own. With sync off, `LayoutEditorBadgeScalePct` applies. Both keys
are shared by the two screens. The preview always shows a few sample badges.

- After the pages are rebuilt, `size`, `fontSize` and `offset` of each layout
  configuration's `iconAccessoryVisualConfiguration` are scaled together. That
  covers `SBIconLocationRoot`, `RootWithWidgets`, `Dock`, `FloatingDock` and
  any other layout a live page or Dock list uses. Off-screen pages, new pages
  and later badges pick it up. Folders keep their stock badges.
- The layout's cached `_accessoryFont` and `_accessoryBoldFont` are cleared,
  and badges already on screen are redrawn with
  `-[SBIconView _updateAccessoryViewAnimated:]`.
- On the Duo the Dock's platter transform is divided out, so Dock badges come
  out the same size as the others.
- Stock values are remembered. Applying 100% or turning the editor off puts
  them back without a respring. A failure is logged and doesn't fail the apply.
- Without that configuration, a transform is set on the `SBIconBadgeView`s
  that exist at apply time. SpringBoard drops it when a badge updates.

Limits that come from SpringBoard: the edit-mode remove buttons use the same
size. Badge text has a fixed 12 pt of padding, so below about 80% a
single-digit badge turns into a pill. The text image has a fixed maximum width, so
long numbers are cut short at large sizes.

## Banner and background box

Both are off by default, switch on independently and are shared by both
screens. Values are stored as `LayoutEditorBanner*` and `LayoutEditorBox*`.

After the grid, margins and scale are applied, each non-empty Home Screen page
on every screen gets a `UILabel` and a rounded box view as subviews of its
`SBIconListView`, so they move with the page. Nothing is hooked. The views
ignore touches and sit behind the icons. A failure here is logged and doesn't
fail the apply.

- The banner is one line across the width of the grid, measured from the top
  of the page. Add a top margin to make room for it.
- The box spans the grid's width and the rows in use, grows to take in widgets
  that overhang their cells, and adds room for labels and the chosen padding (-20 to 60 pt). Geometry comes from the page's layout
  metrics, since off-screen pages have no icon views. Without metrics it covers
  the whole grid area, the icon views that exist, or the middle of the page.
- Box style (`LayoutEditorBoxStyle`): 0 Fixed is a `UIView` with a translucent
  fill. 1 Frosted Glass is a `UIVisualEffectView` with `UIBlurEffect`
  (`SystemMaterial`), and opacity is the view's alpha. 2 Liquid Glass uses
  `UIGlassEffect` (clear) with a `UICornerConfiguration`. Its view stays fully
  opaque and opacity sets a light tint. Before iOS 26 it falls back to Frosted
  Glass with at least 60% alpha.
- Every page uses the same radius (`LayoutEditorBoxCornerRadius`). Liquid Glass
  gets its `UICornerConfiguration` before the view is added, and the same value
  in `layer.cornerRadius`, because the Home Screen's shared glass group follows
  both `cornerRadius` and `cornerRadii`. After placement the view is laid out
  and the radius is read back. A wrong one is logged under `[LAYOUT-BANNER]`
  and set again. If that fails too, or `UICornerConfiguration` is missing, the
  layer is clipped with `cornerRadius` and `masksToBounds`. The later checks
  below cover the radius as well.
- Pages are collected from every built-in screen, merging the folder
  controller's and folder view's lists, the indexed accessors and Home Screen
  pages in the scroll view. Each view's frame and parent are read back. In a
  Duo session SpringBoard's run loop gets time before and after the views are
  added, then a second pass repairs anything missing. The same check runs once
  more at the end of the run.
- Views carry the `accessibilityIdentifier` `com.cyanide.layouteditor.banner`
  or `.box`, a numeric tag derived from it, and an entry in an array associated
  with the application object. Every apply removes the old views first.

The views are fixed at apply time. Pages created later, and icons moved later,
need another apply. A respring removes them.

## Restore

Turning the editor off removes the banner and box and restores widget and badge scale, per-screen margins and sizes,
the Duo Dock transform and labels before the usual Layout Extras restore.
Widget grid sizes stay as they are.
