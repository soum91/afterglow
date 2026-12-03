import Foundation

/// Tuya's JSON `scene_data` / `scene_data_v2` representation. We only edit
/// devices that actually returned scene_units; legacy hex scenes are kept
/// byte-for-byte and cannot be edited with this codec.
public enum SceneEffect: String, CaseIterable, Codable, Sendable {
    case staticColor = "static"
    case flash = "jump"
    case breathe = "gradient"
    public var name: String {
        switch self { case .staticColor: return "Static"
        case .flash: return "Flash"
        case .breathe: return "Breathe" }
    }
}

public struct SceneUnit: Equatable, Sendable {
    public var effect: SceneEffect
    public var switchDuration: Int
    public var gradientDuration: Int
    public var color: HSVState
    public var whiteBrightness: Int
    public var whiteTemperature: Int
}

public struct TuyaScene: Equatable, Sendable {
    public var number: Int
    public var units: [SceneUnit]
    public var raw: String
    public init(number: Int, units: [SceneUnit], raw: String) {
        self.number = number; self.units = units; self.raw = raw
    }
}

public enum SceneCodecError: Error {
    case unsupportedFormat, invalidUnit, outOfRange, invalidJSON
}

public enum TuyaSceneCodec {
    public static func parse(_ raw: String) -> TuyaScene? {
        guard let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let number = (json["scene_num"] as? NSNumber)?.intValue,
              (1...256).contains(number),
              let rawUnits = json["scene_units"] as? [[String: Any]],
              !rawUnits.isEmpty else { return nil }
        var units: [SceneUnit] = []
        for unit in rawUnits {
            guard let mode = unit["unit_change_mode"] as? String,
                  let effect = SceneEffect(rawValue: mode),
                  let switchTime = unit["unit_switch_duration"] as? NSNumber,
                  let gradientTime = unit["unit_gradient_duration"] as? NSNumber,
                  (0...100).contains(switchTime.intValue),
                  (0...100).contains(gradientTime.intValue),
                  let h = unit["h"] as? NSNumber, let s = unit["s"] as? NSNumber,
                  let v = unit["v"] as? NSNumber,
                  (0...360).contains(h.intValue),
                  (0...1000).contains(s.intValue),
                  (0...1000).contains(v.intValue) else { return nil }
            let b = (unit["bright"] as? NSNumber)?.intValue ?? 500
            let t = (unit["temperature"] as? NSNumber)?.intValue ?? 500
            guard (0...1000).contains(b), (0...1000).contains(t) else { return nil }
            units.append(SceneUnit(effect: effect, switchDuration: switchTime.intValue,
                gradientDuration: gradientTime.intValue,
                color: HSVState(hue: h.intValue, saturation: Double(s.intValue)/1000,
                                brightness: Double(v.intValue)/1000),
                whiteBrightness: b, whiteTemperature: t))
        }
        return TuyaScene(number: number, units: units, raw: raw)
    }

    public static func appendColor(_ scene: TuyaScene, color: HSVState) throws -> TuyaScene {
        guard scene.units.count < 8,
              let data = scene.raw.data(using: .utf8),
              var json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              var units = json["scene_units"] as? [[String: Any]],
              let last = units.last else { throw SceneCodecError.unsupportedFormat }
        var extra = last
        extra["h"] = color.hue
        extra["s"] = Int((color.saturation * 1000).rounded())
        extra["v"] = Int((color.brightness * 1000).rounded())
        units.append(extra)
        json["scene_units"] = units
        let output = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        guard let parsed = parse(String(decoding: output, as: UTF8.self)) else {
            throw SceneCodecError.invalidJSON
        }
        return parsed
    }

    public static func removeColor(_ scene: TuyaScene, at index: Int) throws -> TuyaScene {
        guard scene.units.count > 1, (0..<scene.units.count).contains(index),
              let data = scene.raw.data(using: .utf8),
              var json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              var units = json["scene_units"] as? [[String: Any]] else {
            throw SceneCodecError.invalidUnit
        }
        units.remove(at: index)
        json["scene_units"] = units
        let output = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        guard let parsed = parse(String(decoding: output, as: UTF8.self)) else {
            throw SceneCodecError.invalidJSON
        }
        return parsed
    }

    /// Preserve unknown vendor fields and untouched units when editing.
    /// The physical device defines the timing units (Tuya commonly uses 0..100).
    public static func update(_ scene: TuyaScene, unit index: Int,
                              color: HSVState? = nil, effect: SceneEffect? = nil,
                              switchDuration: Int? = nil, gradientDuration: Int? = nil,
                              whiteBrightness: Int? = nil,
                              whiteTemperature: Int? = nil) throws -> TuyaScene {
        guard (0..<scene.units.count).contains(index) else { throw SceneCodecError.invalidUnit }
        guard let data = scene.raw.data(using: .utf8),
              var json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              var rawUnits = json["scene_units"] as? [[String: Any]],
              rawUnits.count == scene.units.count else { throw SceneCodecError.unsupportedFormat }
        var unit = rawUnits[index]
        if let color {
            unit["h"] = color.hue
            unit["s"] = Int((color.saturation*1000).rounded())
            unit["v"] = Int((color.brightness*1000).rounded())
        }
        if let effect { unit["unit_change_mode"] = effect.rawValue }
        if let switchDuration {
            guard (0...100).contains(switchDuration) else { throw SceneCodecError.outOfRange }
            unit["unit_switch_duration"] = switchDuration
        }
        if let gradientDuration {
            guard (0...100).contains(gradientDuration) else { throw SceneCodecError.outOfRange }
            unit["unit_gradient_duration"] = gradientDuration
        }
        if let whiteBrightness {
            guard (0...1000).contains(whiteBrightness) else { throw SceneCodecError.outOfRange }
            unit["bright"] = whiteBrightness
        }
        if let whiteTemperature {
            guard (0...1000).contains(whiteTemperature) else { throw SceneCodecError.outOfRange }
            unit["temperature"] = whiteTemperature
        }
        rawUnits[index] = unit
        json["scene_units"] = rawUnits
        let out = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        guard let checked = parse(String(decoding: out, as: UTF8.self)) else {
            throw SceneCodecError.invalidJSON
        }
        return checked
    }
}
