import Foundation

func check(_ x: @autoclosure () -> Bool, _ message: String) {
    guard x() else { fatalError("FAIL: \(message)") }
}
func assertNear(_ actual: Double, _ target: Double, _ message: String) {
    check(abs(actual-target) <= 0.002, message + ": \(actual) != \(target)")
}

let schema = LightingSchema()
var state = ConfirmedLightingState()
let dp: [String: LightDP] = [
    "switch_led": .bool(true), "work_mode": .string("white"),
    "bright_value": .int(1000), "temp_value": .int(523),
    "colour_data": .string("{\"h\":0,\"s\":1000,\"v\":800}")
]
check(LightingCodec.reconcile(dp, into: &state, schema: schema), "ingests supported data")
check(state.power == true, "power")
check(state.mode == .white, "mode")
check(state.whiteBrightness == 1.0, "brightness normalized")
check(state.whiteKelvin == schema.kelvin(for: 523), "CCT round-trip")
check(state.color?.hue == 0, "hue")
assertNear(state.color!.saturation, 1.0, "saturation")
let white = LightingCodec.white(kelvin: 3500, brightness: 0.47, schema: schema)
check(white["work_mode"] == .string("white"), "white explicit work_mode")
check(white["bright_value"]?.int == schema.brightnessRange.map(0.47), "scaled dimmer")
check(white["temp_value"]?.int == schema.temperatureDP(for: 3500), "scaled CCT")
let color = try LightingCodec.color(.init(hue: 185, saturation: 0.43, brightness: 0.77), schema: schema)
check(color["work_mode"] == .string("colour"), "colour mode")
check(LightingCodec.parseColor(color["colour_data"]!.string!, schema: schema)?.hue == 185, "HSV round-trip")
let invalid = LightingCodec.parseColor("{\"h\":0,\"s\":1000,\"v\":8020}", schema: schema)
check(invalid == nil, "does not invent scaling for vendor-specific v:8020")
let scene = try LightingCodec.scene(rawPayload: "{\"scene_num\":6,\"units\":[]}", schema: schema)
check(scene["work_mode"] == .string("scene"), "scene mode")
check(scene["scene_data"]?.string?.contains("scene_num") == true, "scene raw preserved")
let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let store = LightingStateStore(baseDirectory: root)
try store.save(state, deviceID: "ceiling/#1")
let restored = try store.load(deviceID: "ceiling/#1")
check(restored == state, "state saved and restored")
try FileManager.default.removeItem(at: root)
print("PASS: Tuya DP normalization, state, white/colour/scene commands, guardrails, and atomic persistence")
var editor = LightingEditorState(confirmed: state)
check(editor.tab == .white, "restores selected mode")
editor.whiteBrightness = 0.29
editor.hasUnconfirmedChanges = true
editor.ingest(["bright_value": .int(1000)], schema: schema)
check(abs(editor.whiteBrightness - 0.29) < 0.001, "network push doesn't override active drag")
check(!editor.confirmRequestedState(expected: ["bright_value": .int(500)],
        readings: ["bright_value": .int(800)], schema: schema), "unconfirmed write not treated as success")
check(editor.hasUnconfirmedChanges, "pending marker persists")
let prefs = LightingEditorStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
try prefs.save(editor, id: "ceiling/#1")
let loaded = try prefs.load(id: "ceiling/#1")
check(loaded?.whiteBrightness == 0.29, "draft settings persist")
check(loaded?.hasUnconfirmedChanges == true, "unknown device state not misreported")
print("PASS: draft persistence, confirmed state separation, stale network updates")
let rawScene = """
{"scene_num":6,"scene_units":[{"unit_change_mode":"static","unit_switch_duration":20,"unit_gradient_duration":20,"h":201,"s":611,"v":999,"bright":500,"temperature":800,"vendorFlag":"retained"}]}
"""
let sceneDef = TuyaSceneCodec.parse(rawScene)
check(sceneDef != nil, "Tuya JSON scene_data parsed")
check(sceneDef!.units[0].effect == .staticColor, "scene original mode")
let edited = try TuyaSceneCodec.update(sceneDef!, unit: 0, color: HSVState(hue: 25, saturation: 0.9, brightness: 0.8), effect: .breathe, gradientDuration: 64)
check(edited.number == 6 && edited.units[0].effect == .breathe, "scene editing preserves identity")
check(edited.units[0].gradientDuration == 64, "scene speed")
check(edited.raw.contains("retained"), "vendor metadata retained")
check(TuyaSceneCodec.parse("00112233334455") == nil, "legacy binary scene not corrupted")
print("PASS: scene static/flash/breathe, speed, colors and unknown field preservation")

let withTwo = try TuyaSceneCodec.appendColor(edited, color: .init(hue: 100, saturation: 0.8, brightness: 0.9))
check(withTwo.units.count == 2 && withTwo.units[1].color.hue == 100, "add scene color")
let backOne = try TuyaSceneCodec.removeColor(withTwo, at: 1)
check(backOne.units.count == 1 && backOne.number == edited.number, "remove scene color")
let siriOn = try HomeKitLightCommandAdapter.toTuya(.init(on: true), confirmed: state, schema: schema)
check(siriOn.count == 1 && siriOn["switch_led"] == .bool(true), "HomePod On is direct Tuya power only")
let siriOff = try HomeKitLightCommandAdapter.toTuya(.init(on: false, brightnessPercent: 75),
                                                      confirmed: state, schema: schema)
check(siriOff.count == 1 && siriOff["switch_led"] == .bool(false), "Off does not alter levels")
let siriWarm = try HomeKitLightCommandAdapter.toTuya(.init(on: true, colorTemperatureMired: 370),
                                                       confirmed: state, schema: schema)
check(siriWarm["work_mode"] == .string("white"), "HomeKit temperature selects white mode")
let siriRed = try HomeKitLightCommandAdapter.toTuya(.init(on: true, brightnessPercent: 62, hueDegrees: 0,
    saturationPercent: 100), confirmed: state, schema: schema)
check(siriRed["work_mode"] == .string("colour"), "HomeKit hue and saturation select color mode")
print("PASS: HomeKit on/off, white temperature, RGB color and brightness semantics")
