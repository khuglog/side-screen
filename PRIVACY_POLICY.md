# Side Screen — Privacy Policy

_Last updated: 2026-12-01_

Side Screen ("the app") turns an Android tablet or phone into a second display for a Mac. This policy describes how the app handles data.

## Summary

**Side Screen does not collect, store, or transmit any personal data to the developer or to any third party.** There are no accounts, no license servers, no analytics, no advertising SDKs, and no crash-reporting services.

## Data the app handles on your device

- **Screen content & audio from your Mac.** Video frames and optional system audio are streamed from the Side Screen Mac host to the Android app over USB-C or your local Wi-Fi network, decoded, and presented on screen. Media is never written to storage and never leaves your local network.
- **Touch and stylus input.** Taps, gestures, and stylus events on the Android device are sent back to your Mac so you can control it. They are not stored.
- **Connection history & pairing information.** When you connect over USB-C or pair with a Mac over Wi-Fi, the app stores recent connection metadata and pairing keys locally on your device for quick reconnection. You can clear history or forget paired hosts at any time inside the app.
- **Preferences.** Display, audio, and overlay settings are stored locally on your device.
- **Device identifier (sent to your Mac only).** The app generates a random local identifier and sends it with the device name to your Mac host so your Mac can remember per-device settings and display pinning. It never leaves your USB cable or local network.

## Permissions

| Permission | Why it is needed |
|---|---|
| Camera | Only used to scan the pairing QR code shown on the Mac in wireless mode. No photos or video are captured or stored. |
| Internet / Network state | Required to communicate with the Mac host over your local network. The app does not connect to any internet server. |
| Wake lock | Keeps the screen on while it is being used as a display. |

## Third parties

The app does not share data with third parties. The ML Kit barcode-scanning library used for QR scanning runs entirely on-device.

## Children

The app does not knowingly collect any data from anyone.

## Changes

If this policy changes, the updated version will be published at this repository URL and the date above will be revised.

## Contact

- **Author:** Hung Nguyen 719
- **Email:** hungnq719@gmail.com
- **Phone:** 0793334555
- **GitHub:** https://github.com/khuglog/side-screen/issues
