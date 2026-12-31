# Climate360 local iOS controller

SwiftUI iOS 17 project source. Generate the Xcode project on a Mac with `xcodegen generate`, then open `Climate360Controller.xcodeproj` in Xcode. No cloud API is used.

## Build from Windows

Place this directory's contents at the root of a GitHub repository. A push to `main` runs `.github/workflows/build-ipa.yml` on a macOS runner, generates the Xcode project, compiles an unsigned iPhone app, packages `Payload/Climate360Controller.app` as `Climate360Controller.ipa`, and uploads it as a workflow artifact. You can also run the workflow manually. The IPA still requires a valid Apple signature and provisioning before installation; `CODE_SIGNING_ALLOWED=NO` is for compilation and packaging only. The HealthKit and background-delivery entitlements must survive signing. No GitHub repository or signing credentials are configured by this source tree.

## Health and Watch

The Sleep tab requests read access to sleep stages, heart rate, HRV, respiratory rate, and sleeping wrist temperature. Its morning summary uses sleep-stage intervals for duration, and samples recorded within those intervals for heart and breathing averages. Wrist temperature delta compares the latest overnight aggregate with up to seven earlier nights, requiring at least five. HealthKit read denial may look like missing samples; the app cannot distinguish the two from query results alone.

HealthKit observer queries request background delivery for sleep and heart rate. The optional Asleep scene reacts only to a recent stage sample and runs once per night. It turns off lights and foot warming, sets core cooling to medium where supported, and reads firmness and Responsive Air status. The optional thermal recovery rule uses fresh overnight heart rate against at least three earlier nightly averages. It temporarily raises cooling one level and attempts to restore the prior level after 90 minutes or when the app next receives an update. Delivery may be delayed; these are convenience automations, not medical monitoring. Apple Watch wrist temperature is recorded as one overnight aggregate and cannot drive a live overnight cooling trigger. See [Apple HealthKit background delivery](https://developer.apple.com/documentation/healthkit/hkhealthstore/enablebackgrounddelivery%28for%3Afrequency%3Awithcompletion%3A%29) and [sleeping wrist temperature](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/applesleepingwristtemperature).

The watch companion includes direct buttons and one watch App Shortcut for Siri/Shortcuts. It sends commands to the paired iPhone via Watch Connectivity; the iPhone must be reachable and connected to the bed. Apple Watch Smart Stack interactive widgets are not included. [Apple's App Shortcuts guidance](https://developer.apple.com/videos/play/wwdc2023/10102/) requires an installed watchOS app for wrist Siri shortcuts.

## Pressure re-balance

Configure target Sleep Numbers for either side in the Bed tab. **Re-Balance Now** and `RebalanceFirmnessIntent` send `PSNS` for that target. The optional quiet-interval schedule runs from 22:00 to 06:00 while the app is active. It also polls `SNCG` every 15 minutes during that window and logs a difference of at least five between reported ambient and configured target when the bed is not adjusting. The documented BamKey notify packet is a session readback hint, not a live firmness measurement, so the drift check comes from this query. The schedule is not a substitute for the bed's own closed-loop Responsive Air algorithm, and iOS may suspend it when the app is backgrounded.

The app declares `bluetooth-central` in `App/Info.plist` and uses a stable CoreBluetooth restoration identifier. Once the bed has authenticated, its peripheral UUID is saved and later launches request a direct pending connection. A restored peripheral is reattached to its delegate. The remote shows **Reconnecting...** until authentication and notification setup complete; it then shows **Connected**. To replace an unavailable saved bed, use **Forget saved bed and scan again** in Debug.

## Protocol findings

The supplied device table identifies `Smart bed 00CB2E`, the Fuzion service, Auth, Transfer Info, and five notify-capable characteristics. It contains one 16-byte Auth read result, but no captured command writes or response frames. That value is a session identifier, not a permanent password or a command payload, so it is **not hardcoded**. The app discovers all seven listed characteristics, reads Auth, then attempts notification subscriptions on all five listed notify characteristics. It logs each channel's UUID and received bytes. Only BamKey is decoded as the documented control/reply channel; other channel formats need captured samples to decode.

The following command map comes from the referenced [community Fuzion implementation](https://github.com/kristofferR/ha-adjustable-bed/blob/main/docs/beds/sleep_number.md), not from a write capture of this particular bed:

| Operation | Characteristic | BamKey command text (before framing) |
| --- | --- | --- |
| Core thermal | `421e00f3-ae76-4c49-ab6e-39e4df4a5333` | `THMS <side> <mode> <minutes>` for heat/cool module; `CLMS` for cooling only |
| Foot warming | same | `FWTS <side> <off/low/medium/high> <minutes>` |
| Firmness | same | `PSNS <side> <5–100>` |
| Head/foot target | same | `ACTS <side> <head/foot> <0–100>` |
| Stop all actuators | same | `ACHA ` (trailing space) |
| Base preset | same | `ACSP <side> <preset> 0` |
| Under bed light | same | `UBLS <off/low/medium/high> <minutes>` |

These are UTF-8 commands. Each is wrapped in: ASCII `fUzIoN` (6 bytes), little endian 32-bit total frame length (4 bytes), UTF-8 command, little endian IEEE CRC32 (4 bytes). Thus no rolling sequence byte or side byte is present in this transport; the side is the text `left` or `right`. The BamKey characteristic supports read, notify, and write without response. `8d4675a5-b5fa-42b2-b587-0ee71c46b709` is the encrypted Auth read. The service is `09d23fae-90e6-44c2-95b6-0b3d0f1abf25`. The reference describes OS-level bonding after service discovery and a 16-byte Auth session value before BamKey notification subscription. No keep-alive command is documented. A matching session notification signals that a response should be read from BamKey. The bulk characteristic is not used for controls.

The community code treats Transfer Info as required and readable but does not read or write it as a handshake for bed controls. The other four notify-capable channels in the supplied table are subscribed for diagnostics only. Subscriptions that fail are reported in the debug log; BamKey notification subscription is required for control. The `ACHA ` framing produced by this codec matches upstream's published vector `66557a496f4e130000004143484120428f7baf`.

## Current limits

- The project was authored on Windows, where Xcode and iOS Simulator were unavailable. It has not been compiled or tested against a bed.
- `bluetooth-central` allows CoreBluetooth connection events in the background. It does not grant continuous background execution for SwiftUI timers. Schedules execute only while iOS keeps the app active; Nightstand mode disables screen sleep. Shortcuts can run only while iOS permits BLE access. There is no claim of reliable background overnight scheduling.
- Initial module queries are present, but this app needs real hardware response logs to validate all state parsing and capability gates. In particular, actual heating requires the Heidi core module; some beds have a cooling-only module.
- The manual movement controls use `ACTS` targets and prioritize a global `ACHA` on release. A BLE disconnect or app suspension can prevent a stop frame from reaching hardware. Use the physical remote if motion continues.
- The user requested 8-hour foot warmer and continuous thermal timers. The reference limits foot warmer to 6 hours and thermal to 10 hours, so those unsupported choices are not offered.
- The simulator uses a mock transmit log. It does not emulate real bed responses.

The Debug tab accepts a **complete framed hex packet** and shows TX/RX data. Raw commands should be tested carefully on a connected bed.

Reference: [Sleep Number Fuzion protocol and pairing notes](https://github.com/kristofferR/ha-adjustable-bed/blob/main/docs/beds/sleep_number.md), [codec implementation](https://github.com/kristofferR/ha-adjustable-bed/blob/main/custom_components/adjustable_bed/codec/sleepiq.py), [command schema](https://github.com/kristofferR/ha-adjustable-bed/blob/main/custom_components/adjustable_bed/beds/sleep_number/commands.py). The upstream project is MIT licensed; this Swift code is a fresh implementation based on its documented wire format.
