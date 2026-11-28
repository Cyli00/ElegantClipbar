# ElegantClipbar

English | [中文](README.md)

A menu-bar clipboard manager for macOS. The interface follows ClashBar, the appearance follows the system light/dark mode, and data stays on your Mac; the only network access is the update check. Built with Swift, SwiftUI, and a little AppKit, with no third-party dependencies. Runs on macOS 13 or later on Apple Silicon and Intel.

## Usage

- Press **⌥⌘V** or click the menu bar icon to open history. A filled menu bar icon means capturing; an outlined one means paused. Toggle it from the panel.
- Supports text, links, HTML/RTF rich text, images, and files, with search, preview, and pinning. Images show a thumbnail right in the list.
- Click an item or press Return to close the panel and paste into the previous app; Option+Return pastes plain text. Automatic paste needs Accessibility permission. Without it, clicking copies the item and requests permission automatically; the panel confirms once it is granted. If paste stops working after an update while Settings still shows it enabled, remove ElegantClipbar under **System Settings → Privacy & Security → Accessibility** and add it again.
- Files are stored as paths. If an original file is moved or deleted, the item is marked unavailable.
- Only identical content and formats are deduplicated and moved to the top; the same text in different formats stays separate.
- Ordinary history keeps at most **1,000 items and 30 days** by default; exceeding either limit removes the oldest. Pinned items are kept.

Settings: launch at login, shortcut, history retention, excluded apps, local backup import/export, separate Capture and Paste sounds (off by default, with preview), and updates.

Updates are checked automatically every 7 days by default (or every day, every 30 days, or never), and on demand. A check only reads the public GitHub Release information. When a new version is found, one click downloads the portable ZIP, verifies its SHA-256, bundle ID, version, and signature, replaces the current app, and relaunches it. If the app runs from a read-only location such as the DMG, the download page opens instead. Re-grant Accessibility after updating, as described above.

The native version starts with empty history and imports native backups only. Translation, WebDAV sync, custom themes, groups, separate favorites, and toolbar customization are out of scope; the previous implementation remains in Git history.

## Installation

Releases provide universal Apple Silicon + Intel packages, each with a SHA-256 checksum:

- **DMG**: Drag `ElegantClipbar.app` into Applications.
- **Portable ZIP**: Extract and run it directly.

Both store history in `~/Library/Application Support/ElegantClipbar`. Builds are ad-hoc signed and not notarized by Apple.

## Build

Requires Xcode or the Command Line Tools with Swift 6.0 or later.

| Command | Purpose | Output |
| --- | --- | --- |
| `make check` | Compile | |
| `make test` | Run Swift Testing tests | |
| `make build` | Release app for this Mac | `build/ElegantClipbar.app` |
| `make universal` | Universal app | `build/universal/ElegantClipbar.app` |
| `make release` | Universal DMG, portable ZIP, and checksums | `build/release/` |
| `make run` | Build and open a debug app | `build/ElegantClipbar.app` |

The version comes from `Resources/Info.plist`; override with `APP_VERSION=x.y.z BUILD_NUMBER=n`. Repeated packaging moves previous outputs to the system temporary directory and prints their path.

Pushing a `vX.Y.Z` tag that matches `Info.plist` triggers `Build macOS release`: test, package, verify signatures, and publish a GitHub Release.

[MIT License](LICENSE)
