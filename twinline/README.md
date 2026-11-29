# TwinLine (Android side)

Android companion app that keeps a second SIM's calls, texts and contacts reachable from an iPhone over an encrypted Bluetooth LE link. The phone with this app stays in your bag; the iPhone app (not included here) talks to it.

This is the "bag phone" half only. It is a peripheral: it advertises, the iPhone connects.

## Build

1. Open the `twinline` folder in Android Studio (Ladybug or newer, JDK 17). Studio downloads Gradle 8.9 and the dependencies on first sync.
2. Run on a real Android 12+ phone with a SIM. Emulators have no Bluetooth LE peripheral mode or real telephony.
3. Grant the permissions, tap **Create pairing code**, scan the QR from the iPhone app.

Release build: `Build > Generate Signed Bundle / APK`.

## What works

| Feature | State |
|---|---|
| Pairing by QR (secret never leaves the two phones) | done |
| BLE GATT peripheral, per-connection AES-256-GCM keys | done |
| Incoming texts forwarded live, with one-time code extraction (EN/FA/AR digits) | done |
| Text history on request, send text (choose SIM) | done |
| Contacts sync (names and numbers) | done, no photos yet |
| Incoming call state (ringing / active / idle) with contact name | done |
| Place call from a chosen SIM, answer, hang up | done, needs on-device testing |
| Foreground service, restart after reboot | done |
| Call **audio** to the iPhone | **not implemented** |
| iPhone app | **not included** |

## Known limits (honest list)

- **Call audio.** Android does not let a normal app route call audio over BLE. This needs a Bluetooth classic HFP gateway approach or a per-phone trick and varies by model. Today the iPhone can see and control calls, but the voice stays on the Android phone.
- **Sent texts** you send through the link are not written to the Android Sent box (only the default SMS app can do that), so history queries return received texts plus anything sent by other apps. Keep your own copy on the iPhone.
- **SIM choice for calls** is best effort: Telecom account ids differ between phones. If the wrong SIM is used, adjust `accountFor()` in `CommandHandler.kt` for your device.
- **Caller number.** Android 12+ only gives the number in the phone-state broadcast when `READ_CALL_LOG` is granted. Some vendors still withhold it.
- **Play Store.** SMS and call-log permissions are restricted on Google Play. Sideloading is fine; a Play release needs a permission declaration.
- **Battery.** Some vendors (Xiaomi, Huawei, Samsung) kill background services in the bag. Set the app to "Unrestricted" battery use.
- This code was written without an Android SDK available, so it has **not been compiled or run**. Expect to fix a few compile errors and test BLE on real hardware.

## Wire protocol (for the iPhone app)

### BLE

| Item | UUID |
|---|---|
| Service | `7c1e0a10-5b7d-4f3a-9a52-3d6b8f2e1c01` |
| RX (iPhone writes, with or without response) | `7c1e0a11-5b7d-4f3a-9a52-3d6b8f2e1c01` |
| TX (Android notifies) | `7c1e0a12-5b7d-4f3a-9a52-3d6b8f2e1c01` |

The advertisement carries only the service UUID. One iPhone at a time.

### QR payload

JSON: `{"v":1,"id":"<uuid>","key":"<base64url, 32 bytes, no padding>","svc":"<service uuid>","name":"<phone model>"}`. `key` is the pairing secret (PSK). Store it in the iOS Keychain.

### Framing

A byte stream split into MTU-sized BLE packets. Each frame:

```
length (4 bytes, big endian) | type (1 byte) | body
```

`length` counts the type byte plus the body. Maximum 262144.

- Type `0x01` HELLO: body is a 16-byte random salt.
- Type `0x02` DATA: body is `counter (8 bytes, big endian) | AES-256-GCM ciphertext | tag (16 bytes)`.

### Handshake

1. iPhone connects, discovers the service, subscribes to TX.
2. Android sends HELLO with `saltAndroid`.
3. iPhone replies with HELLO containing `saltPhone`.
4. Both derive 64 bytes with HKDF-SHA256: `ikm = PSK`, `salt = saltPhone || saltAndroid`, `info = "twinline-session-v1"`.
   - bytes 0..31: key for iPhone -> Android
   - bytes 32..63: key for Android -> iPhone
5. iPhone sends its first DATA frame: `{"t":"hello","name":"<iPhone name>"}`. If it decrypts, Android replies `{"t":"ready","v":1,"device":"<model>"}`.

Android drops the connection after 15 seconds without a valid first message, on any decryption failure, and on any repeated or lower counter.

### AES-GCM details

- Nonce: 12 bytes = 4 zero bytes + the 8-byte counter.
- AAD: the 8-byte counter.
- Counters start at 0 per direction per connection and must strictly increase.

### Messages (UTF-8 JSON inside DATA)

iPhone -> Android. Requests that change something may carry `"id"`, echoed back as `"re"` in a result.

| `t` | Fields | Reply |
|---|---|---|
| `ping` | | `pong` |
| `get_sims` | | `sims` |
| `get_status` | | `status` |
| `audio` | `on`, `speaker` | `audio_state` (info text) |
| `get_contacts` | | `contacts` chunks |
| `get_sms` | `since` (epoch ms), `limit` | `sms_batch` chunks |
| `send_sms` | `to`, `body`, `sub` (-1 = default) | `result` |
| `dial` | `number`, `sub` | `result` |
| `answer` | | `result` |
| `hangup` | | `result` |

Android -> iPhone:

| `t` | Fields |
|---|---|
| `ready` | `v`, `device` |
| `pong` | |
| `sims` | `items`: `[{sub, slot, label, carrier}]` |
| `sms` | `id`, `addr`, `name`, `body`, `ts`, `dir` (`in`/`out`), `sub`, `otp` (string or null), `live` |
| `sms_batch` | `seq`, `last`, `items`: list of `sms` objects |
| `contacts` | `seq`, `last`, `items`: `[{id, name, nums:[...]}]` |
| `status` | `battery` (0-100), `charging`, `sims`: [{`sub`,`slot`,`carrier`,`level` 0-4,`service`}] (also pushed on change) |
| `call` | `state` (`ringing`/`active`/`idle`), `number`, `name`, `sub`, `ts` |
| `result` | `re`, `ok`, `err` |

Texts that arrive while the iPhone is out of range are not queued. After reconnecting, call `get_sms` with the timestamp of the last text you hold.

## Security notes

- The PSK is stored wrapped by an Android Keystore key. Backups are disabled.
- The QR (which holds the PSK) is shown only until the first successful link, and the screen is `FLAG_SECURE`.
- Session keys are fresh per connection, so a recorded session cannot be replayed.
- BLE bonding is not used; confidentiality and authentication come from the PSK-keyed GCM layer.
- Pairing another iPhone: tap **Unpair**, then create a new code.

## Layout

```
app/src/main/java/app/twinline/bridge/
  MainActivity.kt    permissions, pairing QR, status
  BridgeService.kt   foreground service, wires everything together
  BleServer.kt       GATT server, advertising, handshake, chunking
  Crypto.kt          HKDF, AES-GCM sealer/opener
  Framing.kt         frame encode and reassembly
  PairingStore.kt    Keystore-wrapped secret, QR payload
  CommandHandler.kt  requests from the iPhone
  SmsReceiver.kt / SmsReader.kt / OtpExtractor.kt
  ContactsReader.kt / SimInfo.kt / CallMonitor.kt
```

### Call audio

Frame type `0x03` (AUDIO) carries a sealed packet like DATA, but the plaintext is raw audio:
G.711 mu-law, 8 kHz, mono, 40 ms (320 bytes) per packet, in both directions. Android -> iPhone is the
other person's voice, captured by a helper process (shell identity, started once through Wireless debugging; afterwards only Bluetooth is needed) (VOICE_DOWNLINK, then
VOICE_CALL, then REMOTE_SUBMIX). iPhone -> Android is the microphone, played on the Android speaker.
The iPhone writes without response (flow controlled); both sides drop audio when the radio is behind.
