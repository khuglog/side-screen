---
version: 1.0
name: Side Screen Unified Design System
description: Cohesive hardware-utility design system for Side Screen across macOS (SwiftUI) and Android (Material 3 / ViewBinding). Single unified edition with all features unlocked.
colors:
  brand-primary: "#2563EB"
  brand-primary-bright: "#3B82F6"
  brand-primary-tint: "#1D4ED8"
  brand-cyan: "#0EA5E9"
  surface-canvas: "#0B0F17"
  surface-elevated: "#131A26"
  surface-interactive: "#1C2636"
  surface-subtle: "#172030"
  border-subtle: "#263247"
  border-strong: "#364661"
  text-primary: "#F8FAFC"
  text-secondary: "#94A3B8"
  text-muted: "#64748B"
  status-live: "#22C55E"
  status-live-surface: "#122B22"
  status-warn: "#F59E0B"
  status-warn-surface: "#2D2212"
  status-error: "#EF4444"
  status-error-surface: "#2D1519"
typography:
  headline-display:
    fontFamily: SF Pro Rounded / Roboto
    fontSize: 28px
    fontWeight: 700
    lineHeight: 1.2
    letterSpacing: -0.02em
  headline-lg:
    fontFamily: SF Pro Rounded / Roboto
    fontSize: 22px
    fontWeight: 700
    lineHeight: 1.25
    letterSpacing: -0.015em
  headline-md:
    fontFamily: SF Pro / Roboto
    fontSize: 16px
    fontWeight: 600
    lineHeight: 1.35
  body-lg:
    fontFamily: SF Pro / Roboto
    fontSize: 15px
    fontWeight: 400
    lineHeight: 1.5
  body-md:
    fontFamily: SF Pro / Roboto
    fontSize: 13px
    fontWeight: 400
    lineHeight: 1.45
  body-sm:
    fontFamily: SF Pro / Roboto
    fontSize: 12px
    fontWeight: 400
    lineHeight: 1.4
  label-lg:
    fontFamily: SF Pro / Roboto
    fontSize: 14px
    fontWeight: 600
    lineHeight: 1.25
  label-md:
    fontFamily: SF Pro / Roboto
    fontSize: 12px
    fontWeight: 600
    lineHeight: 1.25
  label-sm:
    fontFamily: SF Pro / Roboto
    fontSize: 11px
    fontWeight: 500
    lineHeight: 1.2
  mono-metric:
    fontFamily: SF Mono / Roboto Mono
    fontSize: 15px
    fontWeight: 600
    lineHeight: 1.2
    fontFeature: tnum
rounded:
  none: 0px
  sm: 8px
  md: 12px
  lg: 16px
  xl: 24px
  full: 999px
spacing:
  xs: 4px
  sm: 8px
  md: 16px
  lg: 24px
  xl: 32px
components:
  button-primary:
    backgroundColor: "{colors.brand-primary}"
    textColor: "{colors.text-primary}"
    rounded: "{rounded.md}"
    height: 48px
  button-destructive:
    backgroundColor: "{colors.status-error}"
    textColor: "{colors.text-primary}"
    rounded: "{rounded.md}"
    height: 48px
  card-surface:
    backgroundColor: "{colors.surface-elevated}"
    rounded: "{rounded.lg}"
    padding: 16px
  hud-pill:
    backgroundColor: "{colors.surface-canvas}"
    rounded: "{rounded.full}"
    padding: 12px
---

# Side Screen Design System

## Overview

Side Screen is a hardware-utility companion that turns up to three Android tablets or phones into extended macOS displays with touch control and system audio — over USB-C or Wi-Fi.

**Design Read:** Precision hardware-utility interface for everyday Mac + Android users, with a calm, self-explanatory visual language leaning toward native macOS SwiftUI vibrancy on desktop and OLED-first Material 3 on Android.

**Single Unified Edition:** There is no Free vs. Pro split, no license gates, no disabled teaser controls, and no upgrade upsells. Every feature (1–3 simultaneous displays, per-display tablet assignment, system audio streaming, HiDPI, Gaming Boost, Touch Control, Wireless QR & Code pairing) is unlocked and presented clearly as first-class functionality.

## UX Principles ("Easiest to Understand")

1. **Task-first, not plumbing-first:** Users open Side Screen to *connect a screen*, *tune display sharpness/orientation*, *enable sound/touch*, or *pair wirelessly*. Every screen puts the primary task and status front and center; technical diagnostics (`SCStream`, `ADB reverse`, custom ports) live behind calm expandable disclosures.
2. **Zero jargon in primary labels:** Replace opaque technical terms with human outcomes:
   - `"Quality Preset: Ultra Low"` -> `"Encoding Priority"` (`Ultra-Low Latency`, `Low Latency`, `Balanced`, `Best Detail`)
   - `"ADB reverse: Pending"` -> `"USB Bridge"` with plain-English action guidance
   - `"Displays have separate Spaces"` warning -> Clear title + 1-click System Settings shortcut
3. **Guided recovery over dead red dots:** On both macOS and Android, every unsatisfied readiness requirement explains *what to do next* and offers a 1-tap action button (e.g. open Screen Recording settings, open Android Developer Options, copy `brew install` command).
4. **Unified Mental Model across Mac & Android:** Both apps share the exact same color language, USB-C vs. Wi-Fi segmented switch, Display 1/2/3 slot terminology (ports `54321`, `54322`, `54323`), live green status indicators, and Audio/Touch controls.
5. **Edge-to-Edge Full-Screen Ergonomics on Android:** The Android dashboard fills 100% of the screen edge-to-edge (no floating inner card container), with safe system-bar insets and `>= 48dp` interactive touch targets (`>= 8dp` spacing). The top overview panel shows full connection history at a glance, while visual menu tiles sit cleanly underneath for rapid 1-tap switching.

## Colors

- **Single Brand Accent (`#2563EB` / `#3B82F6`):** Precision Cobalt Blue is the sole primary accent across macOS controls and Android CTAs, replacing the previous clashing mix of iOS Blue, Material Green, Mint, Pink, and Orange.
- **Semantic Status Only:**
  - **Live / Connected / Passed (`#22C55E`):** Reserved exclusively for live stream state, passed readiness checks, and active connections.
  - **Warning / Attention (`#F59E0B`):** Actionable setup notices (missing permission, separate Spaces off, Gaming Mode override).
  - **Stop / Error / Destructive (`#EF4444`):** Stop streaming button, disconnect/forget actions, connection errors.
- **Android Surfaces:** Deep Slate-Graphite (`#0B0F17` canvas, `#131A26` card, `#1C2636` input/pill, `#263247` 1dp subtle border) — rich OLED depth without harsh pure `#000000` flatness.
- **macOS Surfaces:** Native system vibrancy (`NSVisualEffectView`, `.ultraThinMaterial` cards with `Color.primary.opacity(0.08)` strokes) that adapts cleanly to macOS Light and Dark Mode automatically.

## Typography

- **macOS:** System SF Pro / SF Pro Rounded for page headers (`20–22pt Bold`), card titles (`13pt Semibold`), readable control labels (`13pt Medium`), helpful secondary hints (`11pt Regular` — never tiny illegible `9pt` text), and `SF Mono` with tabular numerals for FPS, bitrate, IP/port, and pairing codes.
- **Android:** System Roboto following Material 3 scale (`26sp` brand title, `16sp` section titles, `14sp` readable body/labels, `12sp` supporting captions) and `monospace` with tabular numerals for HUD telemetry and pairing codes.

## Layout

### macOS Window Architecture (5 Focused Destinations)
Window default size `760 x 720` (resizable up to `980 x 1040`), split into a calm `224pt` sidebar + spacious scrollable content area:

1. **Home** — Hero streaming status banner with prominent Start/Stop control, compact readiness summary (auto-expanding only when setup needs action + collapsible Diagnostics drawer), and live overview cards for all active displays (1–3) with quick USB/Wi-Fi switching and live FPS/Bitrate/Audio telemetry.
2. **Displays** — Multi-display count selector (`1`, `2`, `3` tablets), display slot switcher (`Display 1`, `Display 2`, `Display 3`), per-display Connection Mode + Tablet Assignment (`Automatic` or pinned tablet) + Port badge, Resolution & HiDPI, interactive Orientation preview + Flip + macOS Arrange button, Refresh Rate (`30/60/90/120 Hz` + custom), Gaming Mode toggle, Bitrate, and Encoding Priority.
3. **Audio & Touch** — Unlocked Mac-to-Tablet System Audio streaming toggle + target display routing + live audio format indicator; Touch Control toggle + visual touch gesture guide + Accessibility permission helper.
4. **Wireless** — Scannable QR code per wireless display slot, large one-time 8-digit fallback code with 1-click Copy, LAN address display, Paired Devices management, Token Reset, and collapsible Advanced Server Port.
5. **Settings** — Startup & Headless Mac (`Launch at Login`, `Auto-start streaming`, `Startup mode`), App Actions (`Check for Updates`, `Restart`, `Reset Settings`, `Quit`), and clean unified **About Side Screen** card (new logo, version, links, credits — zero Pro/Free badges or upgrade banners).

### Android Screen Architecture
1. **Full-Screen Connection Dashboard (`activity_main.xml`)**:
   - True edge-to-edge full-screen layout with `WindowInsetsCompat` padding (zero floating boxed inner frame, zero demo videos, zero tutorial popups, zero external website promotions).
   - Compact top identity bar (`Side Screen` logo + title + live connection status pill).
   - **Top Connection Overview Frame**: Displays live summary chips (total connections, USB-C sessions, Wi-Fi sessions) and the full scrollable **Connection History** list (every past USB-C and Wi-Fi session with host/port/display/timestamp, 1-tap `Connect` quick reconnect, and delete action).
   - **Bottom Visual Navigation Menu**: 4 intuitive full-width menu tiles (`USB-C`, `Wi-Fi`, `Screen`, `About`) that reveal dedicated full-width panels right below:
     - **USB-C**: Interactive 4-step readiness checklist, Display Slot quick selector (`Display 1` / `2` / `3` -> ports `54321–54323` with custom override), and full-width `56dp` Cobalt Blue **Connect** CTA.
     - **Wi-Fi**: First-Time Pair (`Scan QR Code` + `Enter 8-digit code`), Connecting state, Paired Ready (`Reconnect` + `Forget`), Re-pair Needed recovery, and Camera Permission guidance.
     - **Screen**: Pre-stream overlay & audio controls, including **Clean Screen (Hide All Floating Overlays)** so the streamed display can be 100% empty and unobstructed, plus individual toggles for Stats Overlay, Floating Gear Button, and Tablet Audio.
     - **About**: Author & Contact details (`Hung Nguyen 719`, email `hungnq719@gmail.com`, phone `0793334555`, GitHub `https://github.com/khuglog/side-screen`).
2. **Streaming HUD & In-Stream Settings (`dialog_settings.xml`)**:
   - Optional glassmorphic floating telemetry pill (monochrome tabular stats: FPS, Bitrate, Resolution, RTT, audio indicator) and floating Settings trigger (`52dp`) — both can be turned completely off via **Clean Screen (Hide All)** for a 100% blank unobstructed screen (use system Back gesture to reveal controls).
   - Redesigned In-Stream Settings modal: master `Clean Screen (Hide All)` switch, `Show Stats Overlay`, `Tablet Audio` mute/unmute toggle, `Hide Floating Button`, `Overlay Opacity` slider, visual 3×3 anchor grid (`>= 48dp` targets), `Disconnect` destructive button, and full-width `Done` button.
3. **QR Scanner (`activity_qr_scanner.xml`) & Code Pairing (`dialog_code_pairing.xml`)**:
   - Precision corner viewfinder frame with top floating guidance chip and bottom thumb-zone Cancel button.
   - Material Outlined text fields with correct default port `54321`, formatted 8-digit code input, and inline validation feedback.

## Elevation & Depth

- **macOS:** Vibrancy materials (`.ultraThinMaterial`) + crisp `1pt` hairline borders (`primary 8%` resting, `accent 40%` active). No heavy dark drop shadows.
- **Android:** Tonal surface stepping (`#0B0F17` -> `#131A26` -> `#1C2636`) + `1dp` border strokes (`#263247`) instead of harsh blurry black shadows.

## Shapes

- Consistent continuous corner radius scale:
  - Small pills / badges / segmented thumb: `8px` (`8dp`)
  - Primary buttons / input fields / list rows: `12px` (`12dp`)
  - Group boxes / cards: `14px` macOS / `16dp` Android
  - Modals / bottom-sheet containers: `24dp`
  - Status badges / HUD pill / FAB: `999px` (capsule / circle)

## Do's and Don'ts

- **Do** keep one primary CTA per view in Brand Primary (`#2563EB` / system accent).
- **Do** use tabular numerals (`monospacedDigit`) for all live metrics (FPS, Mbps, RTT, Hz).
- **Do** keep all Android touch targets at least `48dp x 48dp` with at least `8dp` gaps.
- **Do** show plain-English consequences next to toggles that change latency, sharpness, or disconnect active streams.
- **Don't** display `FREE`, `PRO`, license prompts, disabled teaser controls, or upgrade links anywhere in the app.
- **Don't** mix purple gradients, rainbow telemetry text colors, or clashing iOS-blue + Material-green button combos on the same screen.
- **Don't** bury the primary Start/Connect action or require jumping across 3 tabs to connect a tablet.
