# Zoomer

Zoomer is a native macOS window manager. The menu bar lets you fill the usable screen, center a window, arrange it in halves or quarters, nudge it, grow or shrink it, and revert its recent changes.

## Build and run

Use macOS 13 or later, Xcode 15 or later with Swift 5.9 or later, and XcodeGen. Run these commands from the project root.

```sh
xcodegen generate
xcodebuild -project Zoomer.xcodeproj -scheme Zoomer -configuration Debug \
  -derivedDataPath .build/xcode build
open .build/xcode/Build/Products/Debug/Zoomer.app
```

`project.yml` defines the Xcode project. To run the geometry tests after generating it:

```sh
xcodebuild -project Zoomer.xcodeproj -scheme Zoomer -destination 'platform=macOS' \
  -derivedDataPath .build/xcode test
```

## Permissions

Zoomer opens its permission window at launch when it detects missing access. You can reopen it from the Zoomer menu bar icon with **Permissions…**. Approve Zoomer under **System Settings → Privacy & Security → Accessibility** to enable window actions. The Input Monitoring row prepares for global shortcuts and mouse gestures. The current menu actions only require Accessibility. If macOS asks you to restart Zoomer after a permission change, quit from the menu and reopen the same app bundle.

## Verify the menu bar actions

1. Open a regular window in Safari, TextEdit, Finder, or Terminal and bring it to the front.
2. Open Zoomer from the menu bar and choose **Left Half**, **Fill Screen**, or a **Quarters** action. Check that the window stays clear of the menu bar and Dock unless the app enforces a larger minimum.
3. Choose **Revert** to restore its previous frame. Try arranging two windows and switching between them to confirm each keeps its own history.
4. Repeat on a second display if available. Try a fullscreen window to verify Zoomer asks you to exit fullscreen before arranging it.

## Custom actions

Choose **Settings…** from the menu bar. Use **+** to add an action, folder, chain, menu header, or separator. Edit names and options in the detail pane and choose **Apply**. Drag rows to reorder or nest them. Drop a nested action onto **Custom** to move it to the top level. Control-click a row to rename, duplicate, wrap, extract, or delete it.

Zoomer saves the tree to `~/Library/Application Support/Zoomer/Actions.json` and lists custom actions in the menu bar. Run window commands, chains, grids, and saved layouts from that menu or through the keyboard controller.

## Hover palette

Hover over a window’s green button and click **Select Region**. Drag a rectangle anywhere on a display and release to move and resize that window. Press **Esc** to cancel. Hold **Command ⌘** while hovering over the green button to switch between Zoomer and the macOS Zoom menu.

In **Settings… → Palette**, choose the traffic-light button, delay, size, and the action for a green-button click. Choose **Do nothing** to disable the usual full-screen click, or **Fill screen** to fill the usable display. Choose the yellow or red button to use the action palette. Click a cell to assign a built-in action, a custom action, or a folder submenu. Choose **None** to clear it. The editor has 66 positions and accepts up to 61 assigned cells.

## Snapping and drop zones

Open **Settings… → Snap** to assign actions to eight screen edges and corners, adjust the preview delay, or ignore edges shared with another display. Drag a window by its title bar to a zone, wait for the preview, and release. A folder assignment opens an action menu at release. With drag-to-revert enabled, dragging a snapped window restores its previous size.

To use a layout as a drop-zone source, add a **Layout** custom action, choose **Capture Current Arrangement**, then choose **Apply**. Assign the layout to a snap zone, or record a **Hotkey** on the layout and enable layout hotkeys in Snap settings. While dragging, activate the layout through its zone or shortcut, move over the dashed target you want, and release. **Esc** cancels the preview.

## Hover and keyboard controls

Enable **Settings… → Hover**. Hold **Control–Option** while moving the pointer to move the window underneath it, including a background window. Hold **Control–Command** to resize. The **nearest** corner is picked when the gesture starts. With **any**, the first pointer movement chooses the corner. Release the modifiers to end the gesture. Change either modifier set in Settings.

Press **Control–Option–Space** to open the window controller or **Control–Option–K** to browse custom actions. Customize both shortcuts in **Settings… → Keyboard**.

| Key | Action |
| --- | --- |
| Arrow keys | Move within the display |
| Command + Arrow | Tile to the corresponding half |
| Option + Arrow | Move to the edge |
| Return | Revert |
| Space | Fill the usable display |
| Tab | Center |
| G | Open the full-screen grid |
| Up/Down in the action list | Select an action |
| Right/Return in the action list | Open a folder or run an action |
| Left in the action list | Go back |
| Esc | Close the controller |

An assigned single key works inside the controller. Assigned hotkeys work globally for supported custom actions.

## Full-screen grid, chains, and layouts

- Choose **Use Grid** from the menu bar or press **G** in the keyboard controller. Click a cell or drag across several cells to move and resize the active window. **Esc** cancels. A custom Use Grid action can use different column and row counts on landscape and portrait displays.
- Add a **Chain** in Settings and drag actions into it. Combined chains apply consecutive move and resize steps in one window change. Loop chains advance by one action after each successful invocation, with independent positions per window or one shared position. **+ → Example Chains** contains a combined move-and-resize example and a thirds loop.
- For a **Layout**, capture an arrangement and choose **Apply** in Settings. Run the layout to restore the arrangement. App-specific layouts match by app and window title, with an index fallback. Any-window layouts use the active window first and the most recently focused available windows next. The layout editor controls display scaling and which overlapping windows are included.

## Sharing and recovering actions

The custom action library includes examples for tiling, quarters, grid sizes, sizing, layouts, and chains. To share actions, select them in Settings, Control-click, and choose **Export…**. Zoomer writes a JSON file with the `.zoomer` extension. Open or drag a `.zoomer` file into Settings, or choose **Import Actions…** from the Zoomer menu. Copy and paste actions from the Settings sidebar with **⌘C** and **⌘V**. Open **+ → Recently Deleted** to restore a removed action.

## Appearance

Open **Settings… → gear → Appearance…** to choose the menu bar, Dock, both, or background mode. If Zoomer is running in the background, open it from Applications to return to Settings. Zoomer follows the system’s light and dark appearance. Window moves and resizes use a short animation by default, with an Appearance switch that controls it. Zoomer also respects macOS Reduce Motion.

## macOS verification

Use a regular Finder, Safari, TextEdit, or Terminal window. Check region selection from the green button, edge snapping and drag-to-revert, modifier-based move and resize, the keyboard controller, full-screen grid, chains, and multi-window layout restore. Check the action-library workflow by exporting a folder, importing the file, and restoring a deleted action. See the [visual review](docs/visual-review.md) for the screenshot comparison.
