---
version: alpha
name: ElegantClipbar
description: A native clipboard panel that follows ClashBar's compact menu-bar layout.
omitted:
  - section: colors
    reason: AppKit semantic colors follow the macOS appearance, accent color and accessibility settings.
typography:
  body:
    fontFamily: SF Mono, PingFang SC, monospace
    fontSize: 13px
  title:
    fontFamily: SF Mono, PingFang SC, monospace
    fontSize: 15px
  caption:
    fontFamily: SF Mono, PingFang SC, monospace
    fontSize: 11px
rounded:
  panel: 10px
  control: 6px
spacing:
  panel-width: 360px
  panel-inset: 8px
components:
  panel: {}
  history-row: {}
  icon-button: {}
---

# ElegantClipbar Design System

## Overview

A menu-bar clipboard utility that follows ClashBar's layout and interaction: a panel anchored under the menu-bar icon, fixed header and footer, one scrolling page between them, and no Dock window. History, preview and settings share the panel. Language and light/dark appearance follow the system; there are no web views or theme options.

Runtime values live in `PanelStyle` (`Sources/ElegantClipbar/DesignTokens.swift`); the front matter mirrors them.

## Colors

AppKit semantic colors and the user's accent color only, so light/dark and increased contrast adapt automatically. Selection is a 12% accent fill plus a leading accent bar. Errors pair an icon with text.

## Typography

Panel chrome uses the system monospaced font; clipboard content uses the regular system font. RTF previews keep formatting; HTML previews show extracted text and never load remote resources.

## Layout

The header holds the mascot, title with capture status, and pause, settings and power buttons. History has a search field, a count heading, and rows with two preview lines over source and time. Image rows show a thumbnail up to 48 pt tall instead; it is rendered from the stored image on demand, cached in memory, and a tonal placeholder holds its space meanwhile. A status strip appears above the footer only while a message is shown. The footer shows the shortcut, paste progress and the Escape hint.

## Elevation & Depth

Only the floating panel casts a shadow; rows use tonal hover and selection.

## Shapes

Source labels and the history count are tonal capsules. The mascot has no tile or border.

## Components

`BrandIcon` provides the original paper-sprite mascot (`Sources/ElegantClipbar/Resources/BrandIcon.png`, size variants in `Resources/AppIcon.icns`), shown in color in the panel. The menu-bar item uses the monochrome template `StatusIconTemplate.png`: outlined while capture is paused, front sheet filled while capturing. The filled variant is derived at runtime from the same artwork, with the face cut out. Its tooltip and accessibility label state the capture status.

`PanelIconButton` is the only icon-only button and carries its tooltip and accessible name. Row actions (paste, preview, pin) are always visible, not hover-only. Content types pair `ClipboardKind.symbol` with `ClipboardKind.tint`, so color is never the only signal.

## Do's and Don'ts

- Rows carry metadata only; load clipboard payloads on demand.
- No floating toolbars, extra windows, decorative animation or duplicate navigation.
