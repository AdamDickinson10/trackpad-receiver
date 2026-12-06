# Trackpad Receiver

Trackpad Receiver is the companion macOS menu bar app for the iPhone Trackpad app. It listens for the iPhone app on the same Wi-Fi network using Bonjour (`_trackpad._udp`) and UDP port `5555`.

## Build and run

1. Download or clone this repository on the Mac that should receive trackpad input.
2. Open `Trackpad Receiver.xcodeproj` in Xcode.
3. Select the **iPhoneMagicTrackpadReceiver** scheme and run the app.
4. Allow local network access if macOS asks.
5. In the receiver menu bar item, open Accessibility settings and allow Trackpad Receiver. macOS requires this permission for the receiver to move the pointer and generate clicks, scrolling, and keyboard input.
6. Keep the receiver running and open Trackpad on the iPhone while both devices are on the same Wi-Fi network.

The receiver is a separate macOS app. GitHub hosts its source; the iPhone app still sends commands to the receiver running on the Mac. The iPhone app’s App Store review and distribution remain separate from this repository.

## Compatibility

This receiver advertises the Bonjour service and UDP protocol expected by the iPhone app. The receiver and iPhone must be on the same local network, and local network access must be allowed in macOS and iOS settings.

## Distribution

The repository contains source code and an Xcode project. It does not include an Apple Developer ID signed or notarized release. A signed, notarized download can be added once the distributor’s Developer ID signing and notarization credentials are configured.

## Build artifact

GitHub Actions builds an unsigned `.app` archive on each push. You can download it from the repository’s **Actions** page. The artifact is for development use and is not notarized for general distribution.
