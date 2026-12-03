# Lighting editor + HomePod native HomeKit integration

This branch stages the standalone Keystone/Afterglow lighting upgrade produced on 2026-12-02.

## Intended functionality
- Full white/color/scene editing (separate brightness and white temperature)
- Persist separate requested values and device-confirmed readings
- Real local Tuya DP readback; never silently claim that a cloud response proves LAN control
- Device-specific scene parser; preserve unrecognized vendor scene payloads
- HomePod “turn on the lights” must use native HomeSpan LightBulb/On characteristics, **not** rely on executing named iPhone Shortcuts

## State
The Swift Foundation-only state/codec and HomeKit mapping were tested in isolation on Linux. SwiftUI UI is **not** yet Xcode compiled, and the ESP32 HomeSpan implementation is **not** yet integrated, flashed, or tested.

## Wiring
Afterglow: map cloud-code names to the actual numeric local Tuya DP IDs and send/read via LocalLink; keep separate desired and confirmed state, and debounce slider writes.

Keystone: connect native HomeKit LightBulb On/Brightness/Hue/Saturation/ColorTemperature handlers to its own verified Tuya transport. Do not reset HomeKit pairing IDs. A dead TCP port 6668 remains a blocking issue independent of Siri.

The original candidate source package is supplied in this branch as an archive; it is **not** an installable IPA or ESP32 firmware.
