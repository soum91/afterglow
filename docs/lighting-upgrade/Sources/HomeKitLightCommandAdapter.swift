import Foundation

/// HomePod's generic "turn on (all) lights" is a HomeKit LightBulb write.
/// The bridge must expose Service::LightBulb and translate updated HAP
/// characteristics to a real device command; a Shortcuts name is irrelevant.
/// This adapter is a reference for the bridge's HAP characteristic handler.
public struct HomeKitLightWrite: Equatable, Sendable {
    public var on: Bool?
    public var brightnessPercent: Int?
    public var hueDegrees: Double?
    public var saturationPercent: Int?
    public var colorTemperatureMired: Int?
    public init(on: Bool? = nil, brightnessPercent: Int? = nil,
                hueDegrees: Double? = nil, saturationPercent: Int? = nil,
                colorTemperatureMired: Int? = nil) {
        self.on = on; self.brightnessPercent = brightnessPercent
        self.hueDegrees = hueDegrees; self.saturationPercent = saturationPercent
        self.colorTemperatureMired = colorTemperatureMired
    }
}

public enum HomeKitWriteError: Error { case conflictingColorModes }

public enum HomeKitLightCommandAdapter {
    public static func toTuya(_ update: HomeKitLightWrite,
                              confirmed: ConfirmedLightingState,
                              schema: LightingSchema) throws -> [String: LightDP] {
        // An explicit OFF must never also send a color/brightness update.
        if update.on == false { return LightingCodec.power(false, schema: schema) }
        let hasHSV = update.hueDegrees != nil || update.saturationPercent != nil
        if hasHSV && update.colorTemperatureMired != nil {
            throw HomeKitWriteError.conflictingColorModes
        }
        if hasHSV {
            let current = confirmed.color ?? HSVState(hue: 0, saturation: 1, brightness: 1)
            let chosen = HSVState(
                hue: Int((update.hueDegrees ?? Double(current.hue)).rounded()),
                saturation: Double(update.saturationPercent ?? Int((current.saturation*100).rounded())) / 100,
                brightness: Double(update.brightnessPercent ?? Int((current.brightness*100).rounded())) / 100
            )
            return try LightingCodec.color(chosen, schema: schema)
        }
        if let ct = update.colorTemperatureMired {
            let safeMired = max(100, min(1000, ct))
            let kelvin = Int((1_000_000.0 / Double(safeMired)).rounded())
            let brightness = Double(update.brightnessPercent ?? Int(((confirmed.whiteBrightness ?? 1)*100).rounded())) / 100
            return LightingCodec.white(kelvin: kelvin, brightness: brightness, schema: schema)
        }
        if let level = update.brightnessPercent {
            if confirmed.mode == .colour, let current = confirmed.color {
                return try LightingCodec.color(.init(hue: current.hue,
                    saturation: current.saturation, brightness: Double(level)/100), schema: schema)
            }
            return LightingCodec.white(kelvin: confirmed.whiteKelvin ?? 4000,
                                       brightness: Double(level)/100, schema: schema)
        }
        // The common Siri on/off voice command must be a simple low-latency
        // power write, *not* a request to change to 100% brightness.
        if let on = update.on { return LightingCodec.power(on, schema: schema) }
        return [:]
    }
}
