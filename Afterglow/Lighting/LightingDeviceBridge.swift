import Foundation

/// Adapts the standalone lighting studio to Afterglow's real Tuya models.
/// The LAN transport is always used for commands; cloud is NEVER an implicit fallback.
enum LightingDeviceBridge {
    static func schema(for light: Light) -> LightingSchema? {
        guard let power = light.powerCode,
              let mode = light.modeCode,
              let bright = light.brightCode,
              let temp = light.tempCode,
              let color = light.colourCode,
              light.hasLocal else { return nil }

        let b = light.brightRange
        let t = light.tempRange
        let scene = ["scene_data_v2", "scene_data"].first {
            light.spec($0) != nil || light.status[$0] != nil
        }
        // Tuya device firmware can report JSON value ranges of 255, 1000 or
        // 10000. Never treat e.g. v=8020 as 802% brightness.
        let colorMax: Int = {
            if let raw = light.status[color]?.stringValue,
               let data = raw.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let n = object["v"] as? NSNumber, n.intValue > 1000 {
                return 10000
            }
            return light.isV1 ? 255 : 1000
        }()
        let satMax = light.isV1 ? 255 : 1000
        return LightingSchema(
            powerCode: power, modeCode: mode, brightnessCode: bright,
            temperatureCode: temp, colorCode: color, sceneCode: scene,
            brightnessRange: .init(Int(b.lowerBound), Int(b.upperBound)),
            temperatureRange: .init(Int(t.lowerBound), Int(t.upperBound)),
            minKelvin: 2700, maxKelvin: 6500, temperatureWarmAtMin: true,
            colorSaturationRange: .init(0, satMax),
            colorValueRange: .init(0, colorMax),
            colorModeName: "colour", sceneModeName: "scene"
        )
    }

    static func scenes(for light: Light, schema: LightingSchema) -> [ScenePreset] {
        guard let code = schema.sceneCode,
              let raw = light.status[code]?.stringValue,
              !raw.isEmpty else { return [] }
        return [.init(id: "current-device-scene", title: "Current device scene",
                      rawDevicePayload: raw)]
    }

    static func stateFolder() -> URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.soum91.afterglow")
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    static func send(_ values: [String: LightDP], lightID: String) async throws {
        guard let light = LightStore.load().first(where: { $0.id == lightID }) else {
            throw LocalError("Light no longer exists.")
        }
        let commands: [(String, JSONValue)] = values.map { code, value in
            switch value {
            case .bool(let b): return (code, .bool(b))
            case .int(let i): return (code, .int(i))
            case .string(let s): return (code, .string(s))
            }
        }
        try await LightControl.shared.sendLocalOnly(commands, to: light)
    }

    static func read(_ lightID: String) async throws -> [String: LightDP] {
        guard let light = LightStore.load().first(where: { $0.id == lightID }) else {
            throw LocalError("Light no longer exists.")
        }
        guard let values = await LightControl.shared.localStatus(light, explicit: true) else {
            throw LocalError("The bulb did not respond to a direct Tuya LAN status query.")
        }
        var out: [String: LightDP] = [:]
        for (code, value) in values {
            switch value {
            case .bool(let b): out[code] = .bool(b)
            case .int(let i): out[code] = .int(i)
            case .double(let d) where d.isFinite && abs(d) < Double(Int.max):
                out[code] = .int(Int(d.rounded()))
            case .string(let s): out[code] = .string(s)
            default: break
            }
        }
        return out
    }
}
