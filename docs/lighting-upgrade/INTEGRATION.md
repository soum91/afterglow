# Afterglow and Keystone lighting upgrade — integration instructions

## State of the work
The standalone Swift state/codec + HomeKit command adapter passes command-line tests. The SwiftUI lighting editor is a prototype and has **not** been compiled by Xcode or integrated into the Afterglow app. Keystone's HomeSpan device handler has **not** been changed. Nothing has been installed on the ESP32; its HomeKit pairing is untouched.

## Afterglow — connect the editor to the real bulb
1. Read the bulb's actual Tuya function/status schema, ranges and DP mapping. Screenshots show cloud names `switch_led`, `work_mode`, `bright_value`, `temp_value`, `colour_data` and `scene_data`, but code names and numeric LAN DPs are different, and some Tuya generations use hex scene/color payloads instead of JSON.
2. Calibrate color value ranges rather than assuming the documented 0–1000 scale. The previously reported `colour_data.v` value `8020` cannot safely be interpreted as 802%.
3. Insert `LightControlStudio` into the current light detail, supplying ID/name, actual schema, real (not made-up) scenes, and the existing App Group state directory.
4. Implement the `send` callback by translating cloud-code keys to authenticated numeric Tuya LAN DP IDs and sending over the **existing** `LocalLink` session. Implement `read` with a real device query and reverse DP translation.
5. Do **not** silently fall back to cloud if LAN fails. Keep desired local settings and confirmed physical state separate. Only mark a command confirmed on device readback.
6. Debounce color/brightness/temperature dragging; serialize individual device writes to prevent stale reports from overwriting newer requests.
7. Make device state updates from outside Afterglow visible in the editor while preserving a user's in-progress drag. Test mode/brightness persistence across app restarts.

Illustrative invocation; the two DP translators need concrete implementations using this repository's current model:

```swift
LightControlStudio(
    deviceID: light.id,
    title: light.name,
    schema: perDeviceSchema,
    scenes: deviceProvidedScenes,
    stateFolder: appGroupDirectory,
    send: { values in
        let dps = try mapCloudCodesToLocalDP(values, for: light)
        try await currentLocalLink.set(dps)
    },
    read: {
        let dps = try await currentLocalLink.query()
        return try mapLocalDPToCloudCodes(dps, for: light)
    }
)
```

## Keystone/HomeSpan — fix the generic HomePod lighting command
HomePod “turn on the lights” does **not** invoke existing named Shortcuts. It addresses HomeKit `LightBulb` services. Check the actual `Expose as light` firmware mapping: a wall switch powering a light must expose `Service::LightBulb` with writable `Characteristic::On`, not just be labeled as a light in Keystone's app.

When supported by the real Tuya bulb, bridge `On`, `Brightness`, `Hue`, `Saturation` and `ColorTemperature` using the semantics in `HomeKitLightCommandAdapter.swift`. Preserve HomeSpan accessory IDs, home pairing and room configuration. A successful queue acknowledgment does not mean the bulb actually responded; reconcile errors/readback.

A network problem is still unresolved: earlier captures showed no answer at the bulb's local TCP port 6668. A HomeKit handler cannot override a dead LAN route. Verify actual IP, router/extender client isolation, regenerated local key and DP mapping, then test with internet disabled. Do not erase pairings to diagnose this.

## Scene policy
Only edit Tuya JSON scenes with validated `scene_num` and `scene_units`. Preserve unknown vendor keys. Legacy binary/hex scenes must remain unchanged. The Static/Flash/Breathe editor maps to `static` / `jump` / `gradient`; do not label timing values as seconds without evidence.

## Validation
Run `bash run-tests.sh` in this directory for the Swift codec tests. Then build in Xcode, verify local-only color/CCT brightness, scenes and state persistence against the bulb. Separately test HomePod generic lighting commands over native HomeKit and confirm physical bulb state. Do not publish a changelog claiming these functions work until those tests pass.
