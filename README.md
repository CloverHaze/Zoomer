<p align="center">
  <img src="Sources/Zoomer/Assets.xcassets/ZoomerMark.imageset/ZoomerMark.svg" width="92" alt="Zoomer rainbow Z mark" />
</p>

<h1 align="center">Zoomer</h1>

<p align="center">
  A thoughtful window manager for macOS.
  <br />Arrange windows with a gesture, a shortcut, or one click.
</p>

<p align="center">
  <img alt="macOS 13+" src="https://img.shields.io/badge/macOS-13%2B-1f2937?style=flat-square" />
  <img alt="Swift 5.9" src="https://img.shields.io/badge/Swift-5.9%2B-f05138?style=flat-square" />
  <img alt="AppKit" src="https://img.shields.io/badge/UI-AppKit-52606d?style=flat-square" />
</p>

## Overview

Zoomer brings window placement, snapping, and saved layouts together in a small native macOS app. Build a personal library of actions and run it from the menu bar, a keyboard controller, window controls, or screen edges.

## Screenshots

<!-- Add app screenshots here -->

## Download & Install

1. Download the latest `Zoomer.dmg` from [GitHub Releases](https://github.com/CloverHaze/Zoomer/releases/latest).
2. Open `Zoomer.dmg` and drag **Zoomer.app** into **Applications**.
3. On first launch, macOS Gatekeeper may warn that the app is from an unidentified developer (unsigned):
   - Right-click **Zoomer.app** in Applications and choose **Open**, then confirm **Open** (or go to **System Settings → Privacy & Security → Open Anyway**).
   - If macOS still blocks it, run:
     ```sh
     xattr -cr /Applications/Zoomer.app
     ```

### System Requirements

- macOS 13 (Ventura) or later
- Apple Silicon (arm64) and Intel (x86_64) — Universal binary

## Features

- **Place windows:** select a screen region, use a configurable grid, or snap a dragged window to an edge or corner.
- **Move by gesture:** move or resize the window beneath the pointer with configurable modifier keys.
- **Work from the keyboard:** tile, move, revert, and browse custom actions from the keyboard controller.
- **Save arrangements:** capture layouts for a particular app or for the windows you use most.
- **Compose actions:** combine steps into chains, create folders, and save shortcuts for the actions you repeat.
- **Share your setup:** export and import `.zoomer` action files, copy and paste actions, and recover deleted items.
- **Fit your workflow:** choose menu bar, Dock, both, or background mode; use light or dark appearance.

Zoomer uses the macOS Accessibility API to find and arrange windows. Some apps limit the sizes or positions their windows can take.

## Get started

### Requirements

- macOS 13 or later
- Xcode 15 or later with Swift 5.9 or later
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)

### Build from Source

```sh
xcodegen generate
xcodebuild -project Zoomer.xcodeproj -scheme Zoomer -configuration Debug \
  -derivedDataPath .build/xcode build
open .build/xcode/Build/Products/Debug/Zoomer.app
```

To build a universal release `.dmg` locally:

```sh
./scripts/build_dmg.sh 1.0.0
```
This outputs `build/releases/Zoomer.dmg`.

### Permissions

Grant Zoomer access in **System Settings → Privacy & Security → Accessibility** to move and resize other apps' windows. Enable **Input Monitoring** for global keyboard shortcuts and pointer gestures. Zoomer opens its permissions panel on first launch and provides links to System Settings. It is not sandboxed because macOS window control requires direct Accessibility access.

## Quick reference

| Shortcut | Action |
| --- | --- |
| `⌃⌥Space` | Open the window controller |
| `⌃⌥K` | Browse custom actions |
| Arrow keys | Move within the display |
| `⌘` + Arrow | Place in a screen half |
| `⌥` + Arrow | Move to a screen edge |
| `Return` | Revert the last change |
| `Space` | Fill the usable display |
| `Tab` | Center the window |
| `G` | Open the placement grid |

Shortcuts can be changed in **Settings → Keyboard**. Green-button **Select Region** lets you draw a window size anywhere on the display. Yellow and red window buttons can open the configurable action palette.

## Project

```text
Sources/Zoomer/       AppKit app, window engine, settings, and assets
Tests/ZoomerTests/    Geometry, action, layout, and archive tests
docs/                 Design specification and screenshot review
ui-reference/         Local visual references used during development
project.yml           XcodeGen project definition
```

The design notes document the original visual references used during development. User interface inspiration and comparison images are provided for context.

## Tests

Run the unit tests with:

```sh
xcodebuild -project Zoomer.xcodeproj -scheme Zoomer -destination 'platform=macOS' \
  -derivedDataPath .build/xcode test
```

Some window actions require an interactive desktop session and Accessibility permission; unit tests cover geometry, persistence, and action behavior.

## License

MIT License — see [LICENSE](LICENSE) for details.
