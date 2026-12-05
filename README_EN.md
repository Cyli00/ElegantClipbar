<p align="center">
  <img src="docs/images/hero-en.webp" alt="ElegantClipbar: the elegant macOS menu-bar clipboard">
</p>

<p align="center">
  <a href="https://github.com/Cyli00/ElegantClipbar/releases/latest"><img src="https://img.shields.io/github/v/release/Cyli00/ElegantClipbar?style=flat-square&color=6366f1" alt="Release"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-1e1b4b?style=flat-square&logo=apple" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Swift-6-ec4899?style=flat-square&logo=swift&logoColor=white" alt="Swift 6">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-a855f7?style=flat-square" alt="MIT License"></a>
</p>

<p align="center">
  English | <a href="README.md">中文</a>
</p>

<p align="center">
  <b>Everything you copied, one ⌥⌘V away.</b><br>
  A native clipboard history that lives in your menu bar: light, quiet, and kept on your Mac.
</p>

<p align="center">
  <a href="https://github.com/Cyli00/ElegantClipbar/releases/latest"><b>⬇︎ Download the latest release</b></a>
</p>

## Highlights

- ⌨️ **Always at hand**: Press **⌥⌘V** or click the menu bar icon; ↑↓ to select, Return to paste back into the previous app, Option+Return for plain text.
- 🗂 **Captures it all**: Text, links, HTML/RTF rich text, images, and files, with image thumbnails right in the list.
- 🔍 **Find it fast**: Search full text and file paths, ignoring case and diacritics; pin what you reuse so it is never cleaned up.
- 🔒 **Private by default**: History stays on your Mac and the only network access is the update check; content that password managers mark as concealed or transient is skipped, and you can exclude any app.
- 🎨 **Truly native**: Swift + SwiftUI with no third-party dependencies; appearance, language, and accent color follow the system.
- 💻 **Universal build**: macOS 13 or later on Apple Silicon and Intel, as a DMG or a portable ZIP.

<p align="center">
  <img src="docs/images/features-en.webp" alt="Dark mode, search, preview, and settings">
</p>

## Usage

The interface follows ClashBar: the panel hangs below the menu bar icon, history, preview, and settings share one panel, and there is no Dock icon.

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

[Releases](https://github.com/Cyli00/ElegantClipbar/releases/latest) provide universal Apple Silicon + Intel packages, each with a SHA-256 checksum:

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

To try it without touching your history, run `build/ElegantClipbar.app/Contents/MacOS/ElegantClipbar --demo` (add `--demo-dark` to force dark mode). It uses a separate temporary data directory, does not capture the clipboard, and never checks for or installs updates automatically.

[MIT License](LICENSE)
