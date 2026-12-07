# Trackpad Receiver

[⬇️ Download Trackpad Receiver for Mac](https://github.com/AdamDickinson10/trackpad-receiver/releases/latest/download/Trackpad-Receiver-for-Mac.zip) — signed and notarized.

Trackpad Receiver is the companion macOS menu bar app for the iPhone Trackpad app. It listens for the iPhone app on the same Wi-Fi network using Bonjour (`_trackpad._udp`) and UDP port `5555`.

## Install

1. Download the ZIP above and unzip it.
2. Move **Trackpad Receiver.app** to Applications.
3. Open the app and grant Accessibility access when macOS asks. This permission lets it handle clicks, scrolling, and keyboard input.
4. Keep the receiver and iPhone on the same Wi-Fi network.

## Build and run from source

1. Download or clone this repository on the Mac that should receive trackpad input.
2. Open `Trackpad Receiver.xcodeproj` in Xcode.
3. Select the macOS receiver app scheme and run the app.
4. Allow local network access if macOS asks.
5. In the receiver menu bar item, open Accessibility settings and allow Trackpad Receiver.

The receiver is a separate macOS app. GitHub hosts its source; the iPhone app sends commands to the receiver running on the Mac. The iPhone app’s App Store review and distribution remain separate from this repository.

## Compatibility

The receiver advertises the Bonjour service and UDP protocol expected by the iPhone app. The receiver and iPhone must be on the same local network, and local network access must be allowed in macOS and iOS settings.

## Download

The latest release includes a signed and notarized macOS app ZIP. GitHub Releases keep published files available until the release or repository is deleted. The repository also contains the Xcode project so you can build the source yourself.
