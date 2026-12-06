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

## Download

Download the latest ZIP from the repository’s [Releases page](https://github.com/AdamDickinson10/trackpad-receiver/releases). GitHub Releases keep the ZIP available until the release or repository is deleted; the temporary Actions build artifact expires after 30 days.

The ZIP is an unsigned, unnotarized development build. For straightforward public distribution, the app will need Developer ID signing and notarization. The repository also contains the Xcode project so you can build the source yourself.

The `v0.1.0` release contains the current downloadable ZIP. Later releases can include updated ZIPs as they are built.
