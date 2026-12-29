# Changelog

## [build-70] - 2026-12-29

## Verified changes since build-68

- Scenes: room signal reading tolerates a busy bridge instead of flashing 'Bridge not reachable' ([`a79fd398`](https://github.com/soum91/afterglow/commit/a79fd39803c83ced43e8540e51861e5a0b820e44); `Afterglow/Views/RoomSignalRows.swift`)
- Scenes: 'My room, ~15 ft (Wi-Fi)' is now a choice in the trigger range picker instead of a separate toggle; GPS rows hide when it's chosen ([`380a5282`](https://github.com/soum91/afterglow/commit/380a52826ae919dc67149e39ce04c080ebc680ef); `Afterglow/Views/RoomSignalRows.swift`, `Afterglow/Views/ScenesViews.swift`)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-68...build-70)

## [build-68] - 2026-12-29

## Verified changes since build-67

- Scenes: 'Only when I'm in my room' Wi-Fi signal trigger with calibration, and 'Only when it's dark outside' condition ([`9f7ca2f5`](https://github.com/soum91/afterglow/commit/9f7ca2f5483f4f5d1d74e44c0a8d395aad764b05); `Afterglow/App/Bridge.swift`, `Afterglow/App/Geo.swift`, `Afterglow/App/SceneConditions.swift`, and 5 more)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-67...build-68)

## [build-67] - 2026-12-29

## Verified changes since build-66

- Scenes: Wi-Fi arrive/leave failsafe on the bridge; 50 m and 100 m distances ([`98e5ba52`](https://github.com/soum91/afterglow/commit/98e5ba52bf5a7feaf21d94b1df6b5061a772ca24); `Afterglow/App/Bridge.swift`, `Afterglow/Views/ScenesViews.swift`)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-66...build-67)

## [build-66] - 2026-12-17

## Verified changes since build-65

- Exclude non-light outlets from default widget only ([`ca332789`](https://github.com/soum91/afterglow/commit/ca332789c66a2a4a2f565a555e76e3fc6565bb5b); `AfterglowWidget/AfterglowWidget.swift`)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-65...build-66)

- Default Lights widget displays only devices explicitly included in the lighting group; outlets remain available in the custom picker.

## [build-65] - 2026-12-17

## Verified changes since build-63

- Prevent editable widget timeline crash on duplicate cached device identifiers ([`13e921bf`](https://github.com/soum91/afterglow/commit/13e921bf2b3af8ef4c982091bebad4b057723bc4); `AfterglowWidget/AfterglowWidget.swift`)
- Fix widget row overflow with compact horizontal switch tiles ([`b0bd1034`](https://github.com/soum91/afterglow/commit/b0bd1034fd5eaacc78ae3c5214fbdd58867fc912); `AfterglowWidget/AfterglowWidget.swift`)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-63...build-65)

## [Unreleased] - 2026-12-17

- Replace overflowing multi-row widget tiles with compact horizontal controls and bounded row heights.
- Prevent custom widget timeline construction from trapping on duplicate cached device IDs. Device rendering still requires on-device verification.

## [build-63] - 2026-12-17

## Verified changes since build-62

- Hotfix WidgetKit placeholders: restore legacy widget and isolate editable variant ([`6742b935`](https://github.com/soum91/afterglow/commit/6742b9352e449316f678137747895fe2d0f5b020); `AfterglowWidget/AfterglowWidget.swift`)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-62...build-63)

## [Unreleased] - 2026-12-17

- Fix widgets stuck indefinitely in WidgetKit placeholder/redacted loading state after converting the existing `AfterglowLights` widget from static to App Intent configuration.
- Restore the existing widget kind to its proven static configuration and synchronous, cached App Group timeline provider. Already-placed Home Screen and Smart Stack widgets retain their original identifier.
- Add a separate **Lights · Custom** widget with its own stable `AfterglowLightsCustomV1` kind and native Edit Widget controls for six switch slots, order and individual All On/Off visibility. The custom widget does not overwrite an existing widget's serialized configuration.
- Remove network/cloud refresh waits from both widget timeline providers. Widget timelines load cached switch state immediately; app and interactive intent updates continue publishing new snapshots without blocking the widget host.
- Preserve light controls, scenes, shortcuts, App Group data, HomeKit pairing and device ordering.

## [build-62] - 2026-12-17

## Verified changes since build-60

- Unblock Afterglow IPA publishing by using supported macOS 15 Intel release runner ([`95516617`](https://github.com/soum91/afterglow/commit/95516617088af3f5c5bc080cacf299df96213af5); `.github/workflows/build.yml`)
- Add native Edit Widget configuration for light selection and All On/Off ([`8aa9f326`](https://github.com/soum91/afterglow/commit/8aa9f326b39820f0bf6304a341ccdc82372eab28); `AfterglowWidget/AfterglowWidget.swift`, `Shared/QuickIntents.swift`)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-60...build-62)

## [Unreleased] - 2026-12-17

- Make the main Lights Home Screen and Smart Stack widget natively editable through iOS **Edit Widget** using WidgetKit App Intent configuration.
- Select up to six individual lights, wall switches or outlets in an explicit display order; each widget instance retains its own configuration without changing the global Home tab.
- Independently enable or disable **All On**, **All Off**, and display of individual switches; the bulk actions continue targeting only the user's All Lights group, never non-light power strips merely shown in the widget.
- Keep automatic device selection when no custom slots are set; avoid replacing missing or deleted selected devices with unrelated switches.
- Adapt layouts for small, medium and large widgets, preserving individual tappable controls, existing scene buttons and the compact three-device layout.

## [build-60] - 2026-12-06

## Verified changes since build-58

- Fix adaptive 3-device widget and ship native Home Screen quick actions ([`33f95465`](https://github.com/soum91/afterglow/commit/33f9546512c81a9e060637779a7308c44656bbda); `Afterglow/App/HomeScreenActions.swift`, `AfterglowWidget/AfterglowWidget.swift`)
- Add native Home Screen app-icon Lights On/Off quick actions ([`5f21f8bd`](https://github.com/soum91/afterglow/commit/5f21f8bd9c45e1d3e6aec703370131c4d3c4dc6d); `Afterglow/App/AfterglowApp.swift`, `Afterglow/App/AppStore.swift`, `Afterglow/App/HomeScreenActions.swift`, and 1 more)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-58...build-60)

## [Unreleased] - 2026-12-06

- Redesign the medium Home Screen Lights widget to use its full area when there are 1–4 devices. Three devices display as two compact top tiles plus a full-width third toggle, eliminating the unused fourth slot and truncated outlet label.
- Preserve tappable individual device switches, explicit on/off status, icon tint, and existing App Intent actions.
- Repair the unshipped Home Screen app-icon shortcuts by keeping two static Turn On/Off actions in the installed application Info.plist, with two dynamic main-light commands only when a light is configured. Avoid duplicated actions under iOS's four-action menu limit.
- Verify an actual updated IPA release is published before marking the app-icon menu fix as delivered.

## [Unreleased] - 2026-12-03

- Add native iOS Home Screen app-icon shortcuts for turning all configured lights on or off, available even before the first launch.
- Publish two dynamic main-light power shortcuts, using a stable light ID rather than exposing device names or credentials.
- Handle quick actions both when launching from a terminated state and when returning to an open app through a SwiftUI-compatible scene delegate.
- Reuse Afterglow's existing LAN-first lighting controls and report command errors, without falsely marking an unverified light change as physically confirmed.

## [build-58] - 2026-12-03

## Verified changes since build-57

- Fix Tuya LAN color/scene control, tile actions and confirmed haptic feedback ([`564bd1b4`](https://github.com/soum91/afterglow/commit/564bd1b47019dccb23040d0e7043512ed54c9da3); `Afterglow/App/AppStore.swift`, `Afterglow/Lighting/LightControlStudio.swift`, `Afterglow/Lighting/LightingDeviceBridge.swift`, and 5 more)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-57...build-58)

## [Unreleased] - 2026-12-03

- Correct direct Tuya 3.3 RGB and scene commands when legacy cloud codes use physical LAN data points 20–25; derive mapping from authenticated device status rather than assuming DP 1–6.
- Preserve different Tuya HSV saturation and brightness scales, including vendor brightness values up to 10000.
- Serialize direct Wi-Fi control with status polling; cache verified DP maps for faster sliders and retry explicit controls after transient cooldowns without quietly using the cloud.
- Queue the latest color or temperature edit instead of discarding rapid slider changes; avoid redundant power/mode writes and limit readback retries.
- Re-fetch rotated Tuya local keys when a light is re-paired and invalidate the old encrypted LAN session.
- Make the light icon a dedicated power switch, the rest of its Home tile an editor shortcut, and long-press a White/Color/Scenes and explicit power menu.
- Trigger success haptics only after physical LAN state confirmation; use warning/error feedback when command delivery is merely accepted or fails.
- Compare vendor scene readback as structured JSON, preserving scene edits and original device fields.

## [build-56] - 2026-11-29

## Verified changes since build-55

- Accept STATUS replies to Tuya 3.3 LAN queries instead of incorrectly timing out ([`5edf27c2`](https://github.com/soum91/afterglow/commit/5edf27c246e537f173524333afaea1d9a56c385e); `Shared/TuyaLocal.swift`)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-55...build-56)

## [build-55] - 2026-11-25

## Verified changes since build-52

- Migrate existing lighting switches into persisted Siri group, preserve explicit exclusions ([`324130d7`](https://github.com/soum91/afterglow/commit/324130d75009fb2b906a0464aca1e21019823dac); `Afterglow/App/AppStore.swift`)
- Persist manually added lighting switch classification in Siri-visible light records ([`5c98bc1f`](https://github.com/soum91/afterglow/commit/5c98bc1f9b286b077a401e949254b1502b53b3cb); `Afterglow/App/AppStore.swift`)
- Fix Siri HomeKit relay classification and explain cloud-only Matter path ([`c456555d`](https://github.com/soum91/afterglow/commit/c456555d9072ae01038b60a0ff127327c9f391b6); `Afterglow/App/Bridge.swift`, `Afterglow/Views/LightDetailView.swift`, `Shared/Intents.swift`)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-52...build-55)

## [build-52] - 2026-11-24

## Verified changes since build-51

- Restore manually added lighting switches to Lights and expose Rename in detail sheet ([`8c1d32e3`](https://github.com/soum91/afterglow/commit/8c1d32e3d0da6aa52ffb4018084cbffc1cdd7ae7); `Afterglow/Views/LightDetailView.swift`, `Afterglow/Views/SettingsView.swift`, `Shared/Light.swift`)
- Document customizable Home cards, Siri aliases and Keystone/Surge native panels ([`dde57e0f`](https://github.com/soum91/afterglow/commit/dde57e0fc993328adb995d2483ba95015d184ed8); `README.md`)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-51...build-52)

## [build-51] - 2026-11-23

## Verified changes since build-47

- Fix SwiftUI Section header for rename settings in Xcode 16.4 ([`de75b7ae`](https://github.com/soum91/afterglow/commit/de75b7ae20725853cddc2c4f0f260033883606e8); `Afterglow/Views/SettingsView.swift`)
- Add Home layout editor and native Keystone/Surge status cards from bridge data ([`eb1ff6c1`](https://github.com/soum91/afterglow/commit/eb1ff6c167bda36efdd2402386294f0417da946e); `Afterglow/App/Bridge.swift`, `Afterglow/Views/HomeCustomization.swift`)
- Add editable responsive Home grid with resizable, movable device cards ([`1f5b3cad`](https://github.com/soum91/afterglow/commit/1f5b3cad29656dc593b4ee4a7a28ab22b69bdf0a); `Afterglow/Views/HomeView.swift`)
- Add user-defined device names for Siri and persist per-card sizes and order ([`e8a73d53`](https://github.com/soum91/afterglow/commit/e8a73d539c77cbaa224e62c302290aac77bedf9d); `Afterglow/App/AppStore.swift`, `Afterglow/Views/SettingsView.swift`, `README.md`, and 2 more)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-47...build-51)

## [build-47] - 2026-11-23

## Verified changes since build-46

- Add Siri RGB colours, Kelvin white temperature and brightness intents with safe light selection ([`89bc1d6a`](https://github.com/soum91/afterglow/commit/89bc1d6a84b54a350c7b5380cd8d003f83579aa4); `Afterglow/App/AfterglowApp.swift`, `README.md`, `Shared/Intents.swift`, and 2 more)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-46...build-47)

## [build-46] - 2026-11-23

## Verified changes since build-42

- Fix Bulk actions settings compile error and fail CI correctly on Xcode errors ([`7d9967ac`](https://github.com/soum91/afterglow/commit/7d9967aceae03239a4e757f3bf4a698fa67e090c); `.github/workflows/build.yml`, `Afterglow/Views/SettingsView.swift`)
- Make All Lights scope explicit and guarantee power strip exclusion by default ([`ca2ede8a`](https://github.com/soum91/afterglow/commit/ca2ede8aad09ed159a850f73f600bcf38df76483); `Afterglow/Views/HomeView.swift`, `Afterglow/Views/SettingsView.swift`, `Shared/Light.swift`)
- Repair device management List structure and clarify safe default for added outlets ([`8e7df96d`](https://github.com/soum91/afterglow/commit/8e7df96d51cea1a3bda406b2e2109cc54d2e9939); `Afterglow/Views/SettingsView.swift`)
- Protect power strips from All Lights and add persistent device removal and icon fallback ([`f05b8dc9`](https://github.com/soum91/afterglow/commit/f05b8dc9e3783a242a35070cdf04395b58954d90); `Afterglow/App/AppStore.swift`, `Afterglow/App/Bridge.swift`, `Afterglow/Views/HomeView.swift`, and 8 more)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-42...build-46)

## [build-42] - 2026-11-23

## Verified changes since build-39

- Build only latest Afterglow IPA and verify FlareStore feed publication ([`5df3742f`](https://github.com/soum91/afterglow/commit/5df3742fe3d37290869c9e8f690b29a06e119775); `.github/workflows/build.yml`)
- Back up Afterglow Tuya credentials in private app storage across App Group re-signing ([`001efb19`](https://github.com/soum91/afterglow/commit/001efb192e731ea24917130a054c5dff18ce989e); `Shared/SharedStore.swift`)
- Prevent Tuya auth loss, serialize all-light commands, and add per-device icons ([`e762ae77`](https://github.com/soum91/afterglow/commit/e762ae77e23cc907956053363774965c9ec76389); `Afterglow/App/AppStore.swift`, `Afterglow/Views/HomeView.swift`, `Afterglow/Views/SettingsView.swift`, and 4 more)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-39...build-42)

## [build-39] - 2026-11-23

## Verified changes since build-38

- Open Tuya Smart instead of Smart Life during Afterglow QR sign-in ([`6708c3fe`](https://github.com/soum91/afterglow/commit/6708c3fed18902a7606c1c499930c4f44a90445a); `Afterglow/Views/LoginView.swift`, `README.md`)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-38...build-39)

## [build-38] - 2026-11-17

## Verified changes since build-37

- Switches: say why a device can't go to the bridge instead of claiming it was sent ([`c7f4255f`](https://github.com/soum91/afterglow/commit/c7f4255facbe23eb816056ceb40bfcf4fa448d65); `Afterglow/App/AppStore.swift`, `Afterglow/Views/SettingsView.swift`)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-37...build-38)

## [build-37] - 2026-11-14

## Verified changes since build-36

- Bridge payload: mark plain relays and plugs as kind=switch so Apple Home shows a switch, not a bulb ([`78d773ef`](https://github.com/soum91/afterglow/commit/78d773ef71847c8531ba05115c60a6720d9314b8); `Afterglow/App/Bridge.swift`)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-36...build-37)

## [build-36] - 2026-11-14

## Verified changes since build-34

- Fix build: wrap Siri dialog strings in IntentDialog ([`a1424c1a`](https://github.com/soum91/afterglow/commit/a1424c1ab567f7cb566dcfa9261f07bc4ea90c0c); `Shared/Intents.swift`)
- Siri: Turn on/off <light> shortcuts (each light or All lights); lights on/off says which light didn't answer ([`c5f02d53`](https://github.com/soum91/afterglow/commit/c5f02d53299978486a5933e2e627e0127dfb0592); `Afterglow/App/AfterglowApp.swift`, `Shared/Intents.swift`)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-34...build-36)

## [build-34] - 2026-11-14

## Verified changes since build-33

- Siri: Turn on/off <light> shortcuts (each light or All lights); lights on/off says which light didn't answer ([`239aa5d9`](https://github.com/soum91/afterglow/commit/239aa5d9ad494408d65989eb22114c35cdb9f584); `Shared/LightControl.swift`)

[Inspect exact code changes](https://github.com/soum91/afterglow/compare/build-33...build-34)

This log records verified, release-specific changes. The [Factual release changelog](.github/workflows/release-changelog.yml) GitHub Action adds entries based on the actual commits between published releases. Entries are not fabricated for older versions that have not been audited.


## Unreleased
- Sign-in QR flow now opens **Tuya Smart** (`tuyaSmart://`) rather than Smart Life, with an App Store fallback. Login instructions and QR share label use Tuya Smart; the underlying Tuya Home Assistant QR auth protocol is unchanged.

## Unreleased — Tuya session and device controls
- Preserve Tuya credentials and local device state on transient authorization errors; add explicit Tuya Smart reconnect.
- Coalesce token refresh within a client and reuse one cloud client across app, Shortcuts and widgets.
- Run all-device commands sequentially; show attempted and failed device counts instead of silently controlling only a subset.
- Automatically use a power-outlet icon for plug/strip categories, with a selectable icon for every light or plug in Settings.

## Unreleased — protect sockets and manage devices
- `All off`, `All on`, shortcuts, widgets, fallback TV/bedtime automations and default `All lights` scenes act on genuine lights only. A plug/strip/switch stays powered unless explicitly opted into the group.
- Afterglow home now separates lights from other devices while retaining individual control.
- Fix blank ceiling-light SF Symbol by testing availability and falling back to lightbulb.
- Add an explicit Remove action in device settings and a persistent removed-device exclusion list so cloud sync cannot reimport deleted devices. Allow restoration from Settings.
- Use selected device icons in widgets and expose the bulk-actions inclusion toggle.


## Unreleased — Siri colour and white light control
- Register brightness as a spoken Siri/App Shortcut action (previously an unadvertised App Intent).
- Add named colour, Kelvin white colour temperature and warmer/cooler intents using Afterglow's local-first Tuya command path.
- Reject unknown/removed light selections rather than falling back to controlling all; report partial per-device command failures.
- Keep power strips and switches out of all-lights colour/temperature actions.
- Avoid turning RGB bulbs on nearly black when changing colour from off.
- Preserve existing Bedtime and Toggle All as manual Shortcuts actions within the 10 promoted App Shortcuts limit.


## Unreleased — Dynamic device names
- Editable local names for lights, smart switches and plugs, preserving cloud identity and original Tuya names.
- Siri's dynamic EntityStringQuery matches both custom name and original name; update App Shortcut parameters when renamed.
- Update widget/bridge labels without editing Tuya's account or hardcoding device names.
- Add persistent per-device compact/wide/large Home card sizing and reorder helpers.


## Unreleased — Customizable dashboard and native app panels
- Add **Arrange Home** mode with drag-and-drop device card ordering and explicit move controls.
- Add persisted per-device compact, wide and large card sizes and per-section visibility settings.
- Integrate native read-only Keystone and Surge dashboard cards via the bridge status API; open installed companion apps through their registered URL schemes.
- Keep other vendors' WidgetKit extension views out of the app; live controls and cloud-only strip state are not inferred without an accessible integration API.

## Unreleased — manually added lighting switch and discoverable rename
- Corrected All Lights classification: explicitly added Tuya wall switches (kg/tdq/kgq) can be light controllers and join Lights; power outlets and strips stay excluded by default.
- Added a visible Rename button and direct device Settings button in the detail sheet instead of requiring navigation through global Settings.
- Added an immediate 'This switch controls a light' toggle in the detail sheet, persisted for scenes, Siri, widgets and Home grouping.

## Unreleased — Root-cause fix for Siri and lighting relays
- Expose local on/off-only wall relays as HomeKit LightBulb services when explicitly included in Lights; keep power outlets and strips as switches.
- Make the device details distinguish Siri's native Apple Home 'all lights' command from Afterglow App Shortcuts, and show a deterministic Matter-pairing path when the switch is cloud-only.
- Stop reporting successful Siri all-lights actions if any targeted light fails.
- Provide an explicit Keystone config sync action for LAN-supported devices without claiming cloud-only devices can be published by the ESP32.
