<a id="readme-top"></a>

<div align="center">

<img src="resources/logo/sidescreen-icon.png" alt="Side Screen" width="128"/>

<h1>Side Screen</h1>

<p><em>Turn up to three Android tablets or phones into extended macOS displays — USB-C or Wi-Fi, with touch &amp; audio</em></p>

<p>
  <a href="https://github.com/khuglog/side-screen/blob/main/LICENSE">
    <img src="https://img.shields.io/badge/License-MIT-34C759?style=for-the-badge" alt="License">
  </a>
  <img src="https://img.shields.io/badge/Swift-FA7343?style=for-the-badge&logo=swift&logoColor=white" alt="Swift">
  <img src="https://img.shields.io/badge/Kotlin-7F52FF?style=for-the-badge&logo=kotlin&logoColor=white" alt="Kotlin">
  <img src="https://img.shields.io/badge/macOS_13+-0B0F17?style=for-the-badge&logo=apple&logoColor=white" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Android_8+-2563EB?style=for-the-badge&logo=android&logoColor=white" alt="Android 8+">
</p>

</div>

---

## About

**Side Screen** turns your Android tablets and phones into true extended monitors for macOS over **USB-C** (lowest latency) or **Wi-Fi** (QR / 8-digit code pairing), complete with **hardware-accelerated HEVC/H.264 streaming**, **multi-touch input**, **system audio streaming**, and **up to 3 simultaneous displays**.

Single unified open-source edition — **all features unlocked, no license required**.

---

## Features

- **Multi-Display (Up to 3 Tablets at Once):** Run 1, 2, or 3 independent virtual displays simultaneously (ports `54321`, `54322`, `54323`), each with its own resolution, refresh rate, orientation, connection mode, and optional tablet pinning.
- **System Audio Streaming:** Stream macOS system audio directly to your connected tablet speakers (48 kHz Stereo PCM via ScreenCaptureKit) — no virtual audio drivers required.
- **USB-C & Wi-Fi Modes:** Plug in via USB-C (auto `adb reverse`) for ultra-low latency, or pair wirelessly via QR code / 8-digit one-time code.
- **Full-Screen Android Client:** Edge-to-edge dashboard with a top **Overview & Connection History** panel for 1-tap reconnection and intuitive bottom visual menus (**USB-C**, **Wi-Fi**, **Settings**, **About**).
- **Clean Screen Mode:** Hide all floating overlays (performance HUD + floating gear button) for a completely unobstructed display; swipe Back anytime to reveal controls.
- **HiDPI (Retina 2×) & Gaming Boost:** Crisp Retina text rendering plus a 1-click Gaming Mode (120 Hz, 1000 Mbps, ultra-low latency).
- **Touch & Gesture Support:** Tap, double-tap, long-press right-click, hold-and-drag, scroll with momentum, and 2-finger pinch zoom.
- **Headless / Portable Mac Support:** Launch at Login + Auto-start streaming on launch.

---

## Requirements

| | macOS Host | Android Client |
|---|---|---|
| **OS** | macOS 13 (Ventura)+ | Android 8.0 (API 26)+ |
| **Hardware** | Apple Silicon or Intel | H.265 / H.264 hardware decoder |
| **USB mode** | USB-C port + `adb` (`brew install --cask android-platform-tools`) | USB-C data cable + USB Debugging enabled |
| **Wireless mode** | Same Wi-Fi network (5 GHz recommended) | Camera (for QR scan) or 8-digit pairing code |

---

## Build from Source

```bash
git clone https://github.com/khuglog/side-screen.git
cd side-screen

# macOS Host
cd MacHost
swift build -c release
swift test

# Android Client (JDK 21 + Android SDK)
cd ../AndroidClient
./gradlew assembleRelease
./gradlew testDebugUnitTest
```

---

## Configuration

| Setting | Options | Default |
|---|---|---|
| Displays | 1, 2, or 3 simultaneous tablets | 1 |
| System Audio | Mac audio to tablet speakers (48 kHz Stereo PCM) | Off |
| Resolution | 720p to 8K, 30+ presets + custom | 1920×1200 |
| Frame Rate | 15–120 Hz (presets + custom slider) | 60 Hz |
| Bitrate | 20–5000 Mbps | 1000 Mbps |
| Encoding Priority | Fastest, Low Latency, Balanced, Best Detail | Fastest |
| HiDPI (Retina) | On / Off | Off |
| Gaming Boost | On / Off (1 Gbps, 120 Hz, Fastest) | Off |
| Touch Input | On / Off | On |

---

## Author & Contact

- **Author:** Hung Nguyen 719
- **Email:** [hungnq719@gmail.com](mailto:hungnq719@gmail.com)
- **Phone:** 0793334555
- **GitHub:** [https://github.com/khuglog/side-screen](https://github.com/khuglog/side-screen)

## License

[MIT License](LICENSE) — Copyright (c) 2026 Hung Nguyen 719.
