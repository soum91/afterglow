import Foundation

// Standalone, Foundation-only lighting logic. This is a tested integration
// candidate, not a claim that the live Afterglow / Keystone repos were edited.
public enum LightDP: Codable, Equatable, Sendable {
    case bool(Bool), int(Int), string(String)

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let i = try? c.decode(Int.self) { self = .int(i) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else { throw DecodingError.typeMismatch(LightDP.self,
            .init(codingPath: decoder.codingPath, debugDescription: "Unsupported Tuya DP type")) }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        }
    }
    public var bool: Bool? { if case .bool(let v) = self { return v }; return nil }
    public var int: Int? { if case .int(let v) = self { return v }; return nil }
    public var string: String? { if case .string(let v) = self { return v }; return nil }
}

public struct IntRange: Codable, Equatable, Sendable {
    public var min: Int
    public var max: Int
    public init(_ min: Int, _ max: Int) {
        precondition(min < max)
        self.min = min
        self.max = max
    }
    public func clamped(_ x: Int) -> Int { Swift.max(min, Swift.min(max, x)) }
    public func normalize(_ x: Int) -> Double {
        Double(clamped(x) - min) / Double(max - min)
    }
    public func map(_ n: Double) -> Int {
        let bounded = Swift.max(0, Swift.min(1, n.isFinite ? n : 0))
        return min + Int((Double(max - min) * bounded).rounded())
    }
}

/// All DP identifiers, value ranges and modes must come from the Tuya schema,
/// a device query, or explicit calibration. Do NOT infer them from a UI color.
public struct LightingSchema: Codable, Equatable, Sendable {
    public var powerCode: String
    public var modeCode: String
    public var brightnessCode: String
    public var temperatureCode: String
    public var colorCode: String
    public var sceneCode: String?
    public var brightnessRange: IntRange
    public var temperatureRange: IntRange
    public var minKelvin: Int
    public var maxKelvin: Int
    public var temperatureWarmAtMin: Bool
    public var colorSaturationRange: IntRange
    public var colorValueRange: IntRange
    public var colorModeName: String
    public var sceneModeName: String

    public init(powerCode: String = "switch_led", modeCode: String = "work_mode",
                brightnessCode: String = "bright_value", temperatureCode: String = "temp_value",
                colorCode: String = "colour_data", sceneCode: String? = "scene_data",
                brightnessRange: IntRange = .init(10, 1000),
                temperatureRange: IntRange = .init(0, 1000),
                minKelvin: Int = 2700, maxKelvin: Int = 6500,
                temperatureWarmAtMin: Bool = true,
                colorSaturationRange: IntRange = .init(0, 1000),
                colorValueRange: IntRange = .init(0, 1000),
                colorModeName: String = "colour", sceneModeName: String = "scene") {
        precondition(minKelvin > 0 && maxKelvin > minKelvin)
        self.powerCode = powerCode; self.modeCode = modeCode
        self.brightnessCode = brightnessCode; self.temperatureCode = temperatureCode
        self.colorCode = colorCode; self.sceneCode = sceneCode
        self.brightnessRange = brightnessRange; self.temperatureRange = temperatureRange
        self.minKelvin = minKelvin; self.maxKelvin = maxKelvin
        self.temperatureWarmAtMin = temperatureWarmAtMin
        self.colorSaturationRange = colorSaturationRange
        self.colorValueRange = colorValueRange
        self.colorModeName = colorModeName; self.sceneModeName = sceneModeName
    }
    public func kelvin(for temp: Int) -> Int {
        let t = temperatureRange.normalize(temp)
        let warmToCool = temperatureWarmAtMin ? t : 1 - t
        return Int((Double(minKelvin) + Double(maxKelvin-minKelvin)*warmToCool).rounded())
    }
    public func temperatureDP(for kelvin: Int) -> Int {
        let n = Double(Swift.max(minKelvin, Swift.min(maxKelvin, kelvin))-minKelvin)/Double(maxKelvin-minKelvin)
        return temperatureRange.map(temperatureWarmAtMin ? n : 1-n)
    }
}

public enum LightMode: String, Codable, Sendable { case white, colour, scene }
public struct HSVState: Codable, Equatable, Sendable {
    public var hue: Int   // 0...360 degrees
    public var saturation: Double // 0...1
    public var brightness: Double // 0...1
    public init(hue: Int, saturation: Double, brightness: Double) {
        self.hue = max(0, min(360, hue))
        self.saturation = max(0, min(1, saturation.isFinite ? saturation : 0))
        self.brightness = max(0, min(1, brightness.isFinite ? brightness : 0))
    }
}

/// Last successfully read/acknowledged state. Never blindly overwrite it with
/// an optimistic slider position; keep user intent in a separate editing state.
public struct ConfirmedLightingState: Codable, Equatable, Sendable {
    public var power: Bool?
    public var mode: LightMode?
    public var whiteBrightness: Double?
    public var whiteKelvin: Int?
    public var color: HSVState?
    public var scenePayload: String?
    public var sceneName: String?
    public var lastConfirmed: Date?
    public init(power: Bool? = nil, mode: LightMode? = nil,
                whiteBrightness: Double? = nil, whiteKelvin: Int? = nil,
                color: HSVState? = nil, scenePayload: String? = nil,
                sceneName: String? = nil, lastConfirmed: Date? = nil) {
        self.power = power; self.mode = mode; self.whiteBrightness = whiteBrightness
        self.whiteKelvin = whiteKelvin; self.color = color
        self.scenePayload = scenePayload; self.sceneName = sceneName
        self.lastConfirmed = lastConfirmed
    }
}

public enum LightingCodec {
    public static func parseColor(_ payload: String, schema: LightingSchema) -> HSVState? {
        guard let data = payload.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let h = value["h"] as? NSNumber,
              let s = value["s"] as? NSNumber,
              let v = value["v"] as? NSNumber else { return nil }
        // A nonstandard range such as v:8020 must not be silently interpreted
        // as 802%. Recover the manufacturer's range first.
        guard (0...360).contains(h.intValue),
              (schema.colorSaturationRange.min...schema.colorSaturationRange.max).contains(s.intValue),
              (schema.colorValueRange.min...schema.colorValueRange.max).contains(v.intValue) else { return nil }
        return HSVState(hue: h.intValue,
                        saturation: schema.colorSaturationRange.normalize(s.intValue),
                        brightness: schema.colorValueRange.normalize(v.intValue))
    }

    public static func encodeColor(_ value: HSVState, schema: LightingSchema) throws -> String {
        let object: [String: Int] = ["h": value.hue,
                                     "s": schema.colorSaturationRange.map(value.saturation),
                                     "v": schema.colorValueRange.map(value.brightness)]
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    @discardableResult public static func reconcile(
        _ readings: [String: LightDP], into state: inout ConfirmedLightingState,
        schema: LightingSchema, at now: Date = Date()
    ) -> Bool {
        var touched = false
        if let b = readings[schema.powerCode]?.bool { state.power = b; touched = true }
        if let m = readings[schema.modeCode]?.string {
            switch m {
            case "white": state.mode = .white; touched = true
            case schema.colorModeName, "color", "colour": state.mode = .colour; touched = true
            case schema.sceneModeName: state.mode = .scene; touched = true
            default: break
            }
        }
        if let b = readings[schema.brightnessCode]?.int,
           (schema.brightnessRange.min...schema.brightnessRange.max).contains(b) {
            state.whiteBrightness = schema.brightnessRange.normalize(b)
            touched = true
        }
        if let t = readings[schema.temperatureCode]?.int,
           (schema.temperatureRange.min...schema.temperatureRange.max).contains(t) {
            state.whiteKelvin = schema.kelvin(for: t)
            touched = true
        }
        if let data = readings[schema.colorCode]?.string,
           let hsv = parseColor(data, schema: schema) {
            state.color = hsv
            touched = true
        }
        if let payload = schema.sceneCode.flatMap({ readings[$0]?.string }), !payload.isEmpty {
            state.scenePayload = payload
            touched = true
        }
        if touched { state.lastConfirmed = now }
        return touched
    }

    public static func power(_ on: Bool, schema: LightingSchema) -> [String: LightDP] {
        [schema.powerCode: .bool(on)]
    }

    public static func white(kelvin: Int, brightness: Double,
                             schema: LightingSchema) -> [String: LightDP] {
        [schema.powerCode: .bool(true), schema.modeCode: .string("white"),
         schema.brightnessCode: .int(schema.brightnessRange.map(brightness)),
         schema.temperatureCode: .int(schema.temperatureDP(for: kelvin))]
    }

    public static func color(_ hsv: HSVState, schema: LightingSchema) throws -> [String: LightDP] {
        [schema.powerCode: .bool(true), schema.modeCode: .string(schema.colorModeName),
         schema.colorCode: .string(try encodeColor(hsv, schema: schema))]
    }

    public static func scene(rawPayload: String, schema: LightingSchema) throws -> [String: LightDP] {
        guard let id = schema.sceneCode, !rawPayload.isEmpty else {
            throw LightingError.unavailableSceneData
        }
        // Scene payloads are vendor-specific; NEVER fabricate the pattern,
        // effect speed, or color frames from a pretty preset thumbnail.
        return [schema.powerCode: .bool(true), schema.modeCode: .string(schema.sceneModeName),
                id: .string(rawPayload)]
    }
}

public enum LightingError: Error { case unavailableSceneData }

/// Save last confirmed device data across launches, separate from the editor's
/// pending gestures. Caller supplies its App Group container directory.
public struct LightingStateStore {
    public let baseDirectory: URL
    public init(baseDirectory: URL) { self.baseDirectory = baseDirectory }
    private func filename(for deviceID: String) -> URL {
        let bytes = Array(deviceID.utf8)
        let safe = bytes.map { String(format: "%02x", $0) }.joined()
        return baseDirectory.appendingPathComponent("lighting-\(safe).json")
    }
    public func save(_ state: ConfirmedLightingState, deviceID: String) throws {
        try FileManager.default.createDirectory(at: baseDirectory,
                                                withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(state)
        try data.write(to: filename(for: deviceID), options: [.atomic])
    }
    public func load(deviceID: String) throws -> ConfirmedLightingState? {
        let url = filename(for: deviceID)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(ConfirmedLightingState.self,
                                        from: Data(contentsOf: url))
    }
}
