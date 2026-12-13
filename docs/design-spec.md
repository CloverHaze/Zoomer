# Zoomer design specification

The 13 local PNGs are the visual references for this review. The project brief defines behavior. The screenshots document control wording, hierarchy, and visual cues for Zoomer’s own native interface. The Zoomer design uses its own sidebar treatment, window glyphs, preview artwork, and app icon. Quoted labels below transcribe legible reference controls. A trailing `…` in a transcription marks visible truncation unless the control is “Export…”. [Screenshot map](screenshot-map.md)

## Shared settings window

- One macOS settings window with a left navigation sidebar and a light, nearly white detail pane. Three traffic lights sit at the top left. The sidebar’s top-right control is a plus with a downward chevron. The detail pane puts a question mark and a gear at its top right.
- The sidebar starts with “Palette”, “Hover”, “Snap”, and “Keyboard”, then a muted “Custom” section label and the expandable action tree. Child rows are indented. Small down and right disclosure chevrons indicate expansion. A rounded tinted selection spans most of the row. The screenshots show strong desktop color influence through the sidebar, ranging from warm rose and lavender to cool cyan and neutral gray. [Palette settings](../ui-reference/Unknown-11.png) · [Action editor](../ui-reference/Unknown-9.png) · [Nested folders](../ui-reference/Unknown-7.png)
- Use native system typography, with 13 pt regular for settings body and row labels, approximately 11 pt regular for secondary text, and 11–12 pt medium for the section label. Estimated targets are 9–12 pt for outer window rounding, 4–6 pt for selected rows, 5–8 pt for preview panes, 14–20 pt detail inset, 6–10 pt between compact controls, 20–26 pt between groups, and 18–24 pt row height. Sidebar and action glyphs are generally 14–20 pt wide. Estimate ranges account for the different marketing zoom scales in the captures.
- The Palette window in its image is approximately 790 × 688 image pixels, with a 244 px sidebar and 22 px detail inset. In the Chain demo the window is approximately 1,130 × 641 image pixels, with a 371 px sidebar and 30 px detail inset. The sidebar thus takes about one third of the visible window in both compositions.

| Element | Estimated screenshot color |
| --- | --- |
| Sidebar warm body to bottom lavender | `#EBDBD4` → `#ECD2E9` |
| Sidebar cool cast where the background comes through | `#E5E4E5` with cyan visible in the nested-folder example |
| Selected row | Dusty rose `#D2BFC1`, with lighter pink `#E4C9D4` at the edge |
| Light detail, blank palette slot, subtle stroke | `#FFFFFF`, `#FAF9F9`, `#E9E9E9` |
| Main label, secondary label, quiet helper | Approximately `#242424`, `#6E6E73`, `#9B9696` |
| Control blue and dark blue edge | `#2189F9` and `#077AF9` |
| Keyboard list selection | `#0279FD` |
| Promotional banner blue and text | `#0095FD` and `#FFFFFF` |
| Palette and submenu material over Maps | `#F2F3EB` and `#EEEEED` |
| Legend peach / cream on different backgrounds | `#FACFB1` / `#F6E5BF` |
| Keyboard arrow fills | Pink `#FDAC9C` and cool pale gray `#CFD0D8` |
| Lightened preview wallpaper and target | Pale blue `#CEDAE1`, dusty rose `#E9D2CD`, near-white `#FEFEFE` |

These colors describe the uploaded light-mode captures. Translucent samples include the background and image processing. Dark-mode colors and contrast need a separate reference or approval to use standard macOS appearance conventions.

### Icon inventory

The main visual vocabulary uses small rounded monitor outlines with filled rectangles representing window geometry. Settings action-tree glyphs use blue lines and fills, informational editor glyphs use gray, and palette and menu glyphs are charcoal unless selected. Draw Zoomer’s own shapes with system-symbol proportions.

| Surface | Identifiable glyphs |
| --- | --- |
| Settings chrome and navigation | Red/yellow/green traffic-light buttons, add plus and down chevron, question mark, gear, Palette’s three overlapping traffic lights, blue pointer in a window for Hover, blue inset outline for Snap, gray keyboard, tree disclosure chevrons |
| Geometry actions | Fill/full rectangle, left/right/top/bottom halves, four corner-quarter positions, left/center/right thirds, centered small square, resize inset block, move double-headed horizontal arrow, move-right arrow, move to edge with outer bars, move between displays with split panes or directional arrow, Grow with outward triangles, Shrink with inward triangles, Revert with curved left arrow |
| Layouts and organization | Sidebar with unequal columns, equal left/right columns, equal top/bottom rows, Two Up, Three Up, Four Up, Five Up, Diagonals with staggered panes, multi-cell grid, three-line bulleted menu, outline folder, linked chain ovals, “ABC” and “USH” menu-header examples, horizontal separator rule, submenu chevrons |
| Keyboard controller | Four solid chunky direction arrows around the icon, folder and right arrow in the navigator, small move/half/edge/revert/fill/center icons in the legend |
| Reference-only chrome | White play triangle and magnifier on blue thumbnail controls, black monitor frame, browser-page download and purchase buttons, host-app toolbar/search buttons and map markers |

## Palette settings

The detail pane starts with a checked “Pop up palette when hovering over a [Zoom] button” line. The compact “Zoom” popup has a green status dot and blue up/down chevrons. Below is an 11 × 6 matrix of softly rounded square cells. In `Unknown-11.png` the compact grid occupies roughly 502 × 272 image pixels, with 40 px cells and about 6 px gutters. Row 3, columns 4–8 show Fill, Left Half, Right Half, Top Half, and Bottom Half. Row 4, columns 4–7 show Use Grid and three layouts resembling Sidebar, Left & Right, and Top & Bottom. Row 4, column 8 has a tinted empty cell. Its state and any reserved-slot rules need confirmation. The brief sets the configurable capacity at 61 action icons.

| Visible label or value | Reference state |
| --- | --- |
| “Delay” / “0.1 second” | Slider with thumb near the left |
| “Size” | Slider on the same horizontal line |
| “Enable [full size] standard grid” | Unchecked, with disabled “full size” popup |
| “Enable custom actions menu” | Unchecked |
| “[Toggle full screen] when clicking a Zoom button” | Popup showing “Toggle full screen” |
| “Show [Moom palette] by default” | Popup showing the reference app’s name. Use “Zoomer palette” in Zoomer. |
| “Press Command ⌘ while hovering to switch to macOS Zoom button menu.” | Quiet helper line |

Horizontal dividers separate the slider row, enable/click settings, and default-menu group. The sidebar sample shows “Examples”, “Use Grid”, “Sidebar”, “Left & Right”, “Top & Bottom”, “More Examples”, “Tiling”, “L: Two Up”, “L: Three Up”, “L: Four Up”, “L: Five Up”, “L: Diagonals”, “Quarters”, and “Grids”. [Palette settings](../ui-reference/Unknown-11.png)

## Floating palette and submenu

The palette opens below the host window’s traffic-light area. It has a lightly tinted translucent body, rounded corners (estimated 8–12 pt), a subtle border and shadow, compact monochrome glyphs (roughly 17–23 pt), and aligned gaps. Revert sits at the left. One capture shows two rows of five action icons to its right. Another shows a much wider four-row arrangement with a bulleted-list glyph near each side and whitespace where cells are unassigned. The wide version also shows edge/corner/window movement motifs, including left/right triangles in a rounded monitor outline. The last menu glyph turns blue when active in the compact version.

The submenu is a separate light rounded rectangle directly below the active glyph, with icons at left and compact rows. The visible titles are “Left Third”, “Middle Third”, “Right Third”, and, below a divider, “Move to Display on the Right — Resize · Loop”. The final row’s suffix is muted. Its glyph resembles a transfer between panes. [Wide palette](../ui-reference/Unknown-2.png) · [Compact palette and submenu](../ui-reference/Unknown-12.png)

## Snap settings and overlays

The pane begins with “Snap dragged windows to display edges and corners” (checked). Eight compact selectors with window glyphs are arranged over a rounded, lightened wallpaper canvas. Three run across the top, two sit at the sides of the middle with an open center, and three run across the bottom. The canvas is approximately 474 × 247 image pixels in the detailed crop. A narrow translucent bottom strip includes a centered Dock silhouette. Use original flowing wallpaper artwork with coral, orange, pale blue, and deep blue layers. The selectors use a white body, dark left glyph, and blue up/down control at the right.

| Position | Reference text as shown |
| --- | --- |
| Top row | “Top Left Qua…” · “Top Half” · “Top Right Q…” |
| Middle row | “Left Half” · “Right Half” |
| Bottom row | “Bottom Left…” · “Bottom Half” · “Bottom Righ…” |

Below the canvas are “Delay” with “0.2 second”, an unchecked “Ignore edges and corners that border on other displays”, and a checked “Revert when dragging from” with the selected value “a previously snapped-to position”. Below a divider sit the checked “Snap dragged windows to drop zones via layout hot keys” and the helper “While dragging a window, enter any layout's hot key to activate its drop zones.”

The larger overlay example shows the desktop dimmed around the dragged Dictionary window, thin bright dashed edges, and light outlines traced over desktop and window content. A vertical dashed edge also appears in the Snap demonstration. In the drop-zone crop, some adjacent borders appear as parallel solid strokes. The brief supplies the required translucent snap preview and dashed layout outlines. The cropped examples leave the complete target geometry, active versus inactive opacity, and Folder-zone choices open. [Snap hero](../ui-reference/Unknown.png) · [Snap settings and drop zones](../ui-reference/Unknown-4.png)

## Hover settings

A top enable row is clipped to “…rol windows by moving mouse while holding modifier keys”. Beneath are two light-gray grouped cards with a subtle border and approximately 5–8 pt rounding. Each puts the description at left and a vertical checklist at right. The first description is clipped to “… hovered window as mouse moves while holding”. The second reads “Resize via [nearest] corner while holding”. The project brief also specifies the “any” choice.

| Visible modifier | Move checked | Resize checked |
| --- | --- | --- |
| “Globe fn” | No | No |
| “Control ⌃” | Yes | Yes |
| “Option ⌥” | Yes | No |
| “Shift ⇧” | No | No |
| “Command ⌘” | No | Yes, with the end of the label partly covered |

Use compact native square controls with even vertical spacing. The initial words of the enable and move labels and the full width of the groups require a full-pane capture for exact transcription. [Hover crop](../ui-reference/Unknown-5.png)

## Keyboard overlays

A large translucent rounded-square tile contains the app icon, with thick up, left, right, and down arrows arranged around it. The arrows take on pale pink or cool white from the desktop, with soft shadows. In the hero capture the tile is approximately 162 px square, with about 31 px corner rounding in image coordinates. Arrows are approximately 64–69 px tall and spaced about 18 px from the tile. A separate softly rounded peach legend below is approximately 424 × 218 image pixels with a 10 px radius. The legend has right-aligned key text, a narrow center icon column, and left-aligned actions, with a blank gap before the custom action row. The smaller capture shows the cream color variant and five built-in rows. [Controller variants](../ui-reference/Unknown-6.png) · [Full keyboard legend](../ui-reference/Unknown-10.png)

| Key shown | Action shown |
| --- | --- |
| “Arrow keys” | “Move — Confine to Display” |
| “Command ⌘ + Arrow keys” | “Half Screen” |
| “Option ⌥ + Arrow keys” | “Move to Edge” |
| “Return” | “Revert” |
| “Space” | “Fill Screen” |
| “Tab” | “Center” |
| “T” | “Thirds” |

The custom-action navigator is a compact translucent panel with a centered muted app-name title. Four visible folder rows read “Examples”, “Tiling”, “Quarters”, and “Grids”. Each has a folder at left and right arrow on the trailing side. “Examples” is selected across the full row in blue with a white title and folder. The reference panel rounds the outer corners and uses much larger type than the settings pane. [Action navigator](../ui-reference/Unknown-6.png)

## Action editors and hierarchy

### Move & Resize and Chains

The editor header shows a gray window-position glyph and “Move & Resize” at left. A compact “None” control and attached “+” are at right. The canvas below depicts a pale desktop with thin grid lines, subtle wallpaper, a shallow top band and a centered Dock silhouette at the bottom. The active region is brighter and keeps its cell lines. In the wider capture it fills the rightmost third across 6 of 18 columns, and the visible grid is 12 rows high. The companion crop shows “Left third” selected. These are observed editor examples, with orientation and cell counts configurable per the brief.

Expanded action-tree rows show “Move 100px and resize” → “Move Right”, “Resize from Top Left” and “Thirds” → “Left third”, “Center third”, “Right third”. “Tiling” is collapsed in both views. The chain parents use blue link glyphs, the Move Right child uses an arrow, and the others use window rectangles. The sidebar shows the child editor for these captures. The combined and loop modes and their tracking behavior come from the project brief. [Chain and selected left third](../ui-reference/Unknown-5.png) · [Selected right third](../ui-reference/Unknown-9.png)

### Layouts

“Layout: 5 Windows” appears beside a divided-pane icon in the header. A top-right pill is clipped after “No”. A pastel preview below shows rounded near-white windows with narrow gutters. “1” is a tall left tile. “2” sits above “3” in the middle. “4” sits above “5” on the right. Small centered numbers mark the window order. A second crop shows named tiles “Safari” and “TextEdit” in the left column of an app-specific preview.

Below the any-window preview appear “Apply to”, the popup “any windows — active window first”, a checked “Adapt to display configuration changes”, and a disabled mixed-state “Narrow saved layout down to unobstructed windows”. The remaining controls run below the crop. The brief defines matching, scaling, and drop-zone behavior. The reference text describes visibility and toggling for overlapping windows, with the control itself outside the pictured area. [App-specific preview](../ui-reference/Unknown-2.png) · [Any-window editor](../ui-reference/Unknown-3.png) · [Overlap description](../ui-reference/Unknown-8.png)

### Use Grid and folder tree

The nested example reads “All my actions” with children “Chains”, “Positioning”, “Layouts”, and “Sizing”. “Grids” is expanded under “Positioning”, with “Big Cell Grid”, “Medium Cell Grid”, “Tiny Cell Grid” (selected) and “Ultra Tiny Cell…”. The clipped pane at right shows “Divide grid into” and an unchecked “Stay in sync…” label fragment. Rows use repeated blue folder and multi-cell grid icons and one additional indentation for each depth. The full-screen drag-to-select overlay and the full set of grid settings need a capture. [Folders and Grid pane crop](../ui-reference/Unknown-7.png)

### Other action editors and application modes

The text-only reference identifies the “Use Active Window Size” button, per-action orientation/cell counts, disabling green-button full screen, action renaming with Menu Separator as the exception, and Dock/menu bar/background/hybrid operation. It contains no additional in-app controls to transcribe. The Resize button and the action/application-mode settings are required by the brief. [Feature text](../ui-reference/Unknown-8.png)

## Action and context menus

The New/action-type menu uses native-sized rows in a light rounded material, leading monochrome glyphs, thin group dividers, and a trailing submenu chevron on “Recently Deleted”. Its visible order is:

1. “Layout”, “Move & Resize”, “Move”, “Move to Edge or Corner”, “Move to Other Display”, “Center”, “Resize”, “Grow”, “Shrink”, “Toggle Full Screen”, “Use Grid”, “Revert”
2. “Folder”, “Chain”
3. “Menu Header”, “Menu Separator”
4. “Recently Deleted” ›

The selected-actions context menu shows “Duplicate”, “Wrap in Folder”, “Export…”, a divider, “Delete”, a divider, “Extract” › and “New” ›. “Export…” is selected in blue with white text. The underlying selected layout rows include “TextEdit” and a second label partly covered by the cursor, leaving “…ace” legible. Other visible source-tree labels include “Grid”, “Loop”, “Menu Separator”, “Layouts”, “Usher”, “Large”, “Medium”, “Small”, “Sizes”, “640”, “800”, “1024”, and “1280”. The reference file tile has a folded corner and “Layouts.moom”. Zoomer uses a document badge with its Z icon and the `.zoomer` extension. [Action-types menu](../ui-reference/Unknown-3.png) · [Context menu and export](../ui-reference/Unknown-7.png)

## App icon direction

Design an original vector Z on a white rounded-square macOS tile. Keep the uploaded icon’s rainbow energy with a short yellow-green entry, orange upper stroke, magenta at the diagonal, and blue toward the end. Make the Z readable at 16 and 32 px with two clear horizontal terminals and one broad diagonal. Use an even ribbon width, softened inside corners, restrained fold shading, and a level blue bottom bar to give Zoomer its own silhouette. The uploaded 230 × 234 crop suggests a roughly 206 px white tile with about 45 px outer rounding, and sampled colors `#FFFFFF`, `#EFEFEF`, `#B8B740`, `#E88F34`, `#964084`, and `#3E87C6`. Use the approved icon in the app asset set and keyboard controller. [Uploaded logo reference](../ui-reference/SCR-20261213-lazr.png)

## Promotional and host-app elements

The blue strips are in the website’s monitor demonstrations. Visible text is “Snap · Place windows by dragging to screen edge targets”, “Chain · Run multiple actions as one, or in a loop one-by-one”, “Keyboard · Use an on-screen controller to interact with windows”, and “Palette · Fully customizable one-click window management”. The strips are approximately 76–77 image pixels high with centered white text, a bold feature name, and regular explanation. “Download”, “Buy Now”, play and zoom thumbnail buttons, Maps, Dictionary, and their toolbar controls appear around the app examples as page or host-app elements. [Snap](../ui-reference/Unknown.png) · [Chain](../ui-reference/Unknown-9.png) · [Keyboard](../ui-reference/Unknown-10.png) · [Palette](../ui-reference/Unknown-11.png)

## Open reference questions

The sidebar icons and row hierarchy are legible in the supplied captures. The following views are missing or clipped. Additional screenshots or explicit approval to design the missing details from the brief will resolve these items.

| Requested reference | What it resolves |
| --- | --- |
| Full Hover and Keyboard settings panes | Exact enable wording, key recorder controls, legend options, and layout |
| Chain parent editor, full Grid and Resize editors, and full Layout pane | Combined/loop controls and scope labels, grid counts and “Stay in sync…” wording, size capture placement, and the overlap toggle |
| Palette cell picker and opened dropdowns, Snap assignment and revert dropdowns | Empty/reserved slot states and complete option lists, including the presentation of Folder and Layout actions |
| Full-screen grid overlay and a complete drag preview with an active drop target | Overlay bounds, selection fill, active/inactive styles, and any Folder choice shown during a drag |
| Gear menu, menu bar/Dock menu, and expanded “Extract”, “New”, and “Recently Deleted” | Menu wording, mode controls, and submenu order |
| Onboarding or a dark-mode example if either has a specific target | Permission flow styling and dark contrast/material settings |
