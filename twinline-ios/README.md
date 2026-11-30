# TwinLine (iPhone side)

SwiftUI app for the iPhone in your hand. It links over encrypted Bluetooth LE to the TwinLine Android app (the phone in your bag) and shows its texts, one-time codes, contacts and calls. The wire protocol is documented in the Android project's `README.md`; this app implements the iPhone half exactly as written there.

**This code has never been compiled.** It was written without Xcode and reviewed by reading only. Expect to fix a few build errors; the GitHub workflow uploads a `build-log` artifact when the build fails.

## Features

- Pairing by scanning the QR code from the Android app (secret kept in the Keychain)
- Per-connection AES-256-GCM session, same handshake as the Android side
- Texts with one-time code extraction, copy-code button, reply with SIM choice
- Stars, private notes per person, scheduled texts, quick replies, archive, mute, quiet hours
- Overview hub with the latest code, statistics and a link journal; JSON backup
- Contacts (with a frequent row), call history, keypad
- Incoming calls on the iPhone's own call screen (CallKit); answer, decline and dial are forwarded to the Android phone
- Dynamic Island and Lock Screen Live Activity: hand-drawn battery and signal glyphs, unread counter, newest-message ticker, call timer, latest code, connected-for timer, weak-signal colour. Every part can be switched off in Settings
- Persian and English UI (right-to-left follows the iPhone language)
- Aurora background, 10 accent colours, three corner styles, haptics, floating glass cards

## Not possible

- **Call audio.** iOS does not let apps act as a Bluetooth headset (HFP), and Android does not let apps capture or inject call audio. The call is answered on the iPhone but the voice stays on the Android phone. Connect a Bluetooth headset to the Android phone to talk.
- **Starting a Live Activity in the background.** Apple only allows starting one while the app is open; later updates work in the background. The system ends it after about 8 hours.
- **Dynamic Island hardware.** Only iPhone 14 Pro and later have it; other iPhones show the Lock Screen version.

## Build without a Mac

1. Put this folder in a **public** GitHub repository (public repositories get free macOS build minutes).
2. Actions tab, workflow **Build iOS**, Run workflow. It runs XcodeGen, builds unsigned, and uploads an artifact `TwinLine-ipa` with `TwinLine.ipa`, which includes the Dynamic Island extension. (0.2 no longer ships a lite build; if signing the extension fails, delete `PlugIns` from the .app before zipping.)
3. Install the IPA with Sideloadly (Windows or Mac) and your Apple ID. See `GUIDE-fa.md`.

With a Mac: `brew install xcodegen && xcodegen generate`, open `TwinLine.xcodeproj`, choose your team, run.

## Layout

```
Sources/
  TwinLineApp.swift     entry point, scene phase
  AppModel.swift        state, message handling, Live Activity updates
  BLEClient.swift       scan, connect, handshake, chunked writes
  Crypto.swift          HKDF + AES-GCM session
  Framing.swift         frame encode and reassembly
  Pairing.swift         Keychain secret, QR parsing
  CallManager.swift     CallKit
  LiveActivityManager.swift
  Models.swift / Persistence.swift / Notifier.swift / Format.swift
  *View.swift           SwiftUI screens
  HubView.swift         overview, stars, notes, archive, scheduled, journal, statistics
Shared/TwinLineAttributes.swift   used by the app and the extension
Widgets/                          Live Activity UI (Dynamic Island, Lock Screen)
project.yml                       XcodeGen spec
.github/workflows/build.yml       CI build
```

## Limits worth knowing

- Free Apple ID signing expires after 7 days; reinstall with Sideloadly. A free account also allows only 3 sideloaded apps, and the extension uses an extra App ID.
- Android rotates its Bluetooth address, so the iPhone scans for the TwinLine service instead of reconnecting to a saved device. In the background iOS delivers scan results slowly; a reconnect can take a while after the phones were apart.
- Texts that arrive while the iPhone is away are fetched on the next link (and when the app opens).
