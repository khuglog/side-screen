# Changelog

All notable changes to Side Screen are documented in this file.
Maintained by **Hung Nguyen 719** (`hungnq719@gmail.com` · `0793334555` · [github.com/khuglog/side-screen](https://github.com/khuglog/side-screen)).

---

## [1.0.0] - 2026-12-01 — Initial Unified Release

### Added
- **Unified single edition — all features unlocked:** Completely free and open with no Pro/Free split or license gates.
- **Multi-display support (up to 3 simultaneous tablets):** Independent virtual displays, capture pipelines, touch processors, and consecutive ports (`54321`, `54322`, `54323`) with automatic multi-port `adb reverse`.
- **Per-display tablet assignment:** Pin any display slot to a specific remembered tablet or leave it on Automatic.
- **System audio streaming (Mac → Tablet):** Native macOS ScreenCaptureKit 48 kHz Stereo PCM audio capture streamed over backward-compatible wire types `15`/`16` to Android `AudioTrack` low-latency playback.
- **Android full-screen dashboard & connection history:** True edge-to-edge layout with top Overview & Connection History panel for 1-tap reconnect and intuitive bottom visual menus (**USB-C**, **Wi-Fi**, **Screen**, **About**).
- **Clean Screen mode on Android:** Master toggle to hide all floating overlays (Performance HUD + floating gear button) for a 100% unobstructed display; swipe Back anytime to reveal controls.
- **New Side Screen brand identity & logo:** Modern dual-screen hardware icon across macOS `.icns`, Android adaptive launcher icons, and project resources.

### Improved
- **Redesigned macOS Settings window:** Clean 5-section layout (`Home`, `Displays`, `Audio & Touch`, `Wireless`, `Settings`) with live permission detection, `SCShareableContent` verification, and one-click recovery guidance.
- **Streamlined Android client:** Removed bundled demo videos/tutorials and external website links; fixed default wireless code-pairing port to `54321`.
- **Persistent local code signing support:** Updated `scripts/sign_app.sh` to sign local dev builds cleanly without losing macOS Privacy permissions across rebuilds.
