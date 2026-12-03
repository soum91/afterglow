import Foundation

/// Edited values can persist even if a Tuya command has not yet been verified.
/// They are *never* reported as the physical device's current state.
public enum LightingTab: String, Codable, Sendable { case white, color, scenes }

public struct ScenePreset: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var rawDevicePayload: String
    public init(id: String, title: String, rawDevicePayload: String) {
        self.id = id; self.title = title; self.rawDevicePayload = rawDevicePayload
    }
}

public struct LightingEditorState: Codable, Equatable, Sendable {
    public var tab: LightingTab
    public var whiteKelvin: Int
    public var whiteBrightness: Double
    public var color: HSVState
    public var selectedSceneID: String?
    /// Device scene editor draft; not physical device state until verified.
    public var sceneDraftPayload: String?
    public var confirmed: ConfirmedLightingState
    public var hasUnconfirmedChanges: Bool
    public var lastError: String?

    public init(confirmed: ConfirmedLightingState = .init()) {
        self.confirmed = confirmed
        switch confirmed.mode {
        case .white: tab = .white
        case .colour: tab = .color
        case .scene: tab = .scenes
        case nil: tab = .white
        }
        whiteKelvin = confirmed.whiteKelvin ?? 4000
        whiteBrightness = confirmed.whiteBrightness ?? 1
        color = confirmed.color ?? HSVState(hue: 0, saturation: 1, brightness: 1)
        selectedSceneID = nil
        sceneDraftPayload = nil
        hasUnconfirmedChanges = false
        lastError = nil
    }
    public mutating func ingest(_ readings: [String: LightDP], schema: LightingSchema) {
        let wasPending = hasUnconfirmedChanges
        if LightingCodec.reconcile(readings, into: &confirmed, schema: schema) {
            // Preserve a user's currently dragged slider. When idle, let the
            // device be authoritative so external HomeKit/Tuya updates sync.
            if !wasPending {
                if let value = confirmed.whiteKelvin { whiteKelvin = value }
                if let value = confirmed.whiteBrightness { whiteBrightness = value }
                if let value = confirmed.color { color = value }
                switch confirmed.mode {
                case .white: tab = .white
                case .colour: tab = .color
                case .scene: tab = .scenes
                case nil: break
                }
            }
        }
    }
    public mutating func confirmRequestedState(
        expected: [String: LightDP], readings: [String: LightDP], schema: LightingSchema
    ) -> Bool {
        // A successful transport write is not confirmation. Require actual
        // reported DPs to equal the requested values (except mode synonyms).
        guard !expected.isEmpty else { return false }
        for (key, requested) in expected {
            if key == schema.powerCode || key == schema.modeCode ||
               key == schema.brightnessCode || key == schema.temperatureCode ||
               key == schema.colorCode || key == schema.sceneCode {
                guard let actual = readings[key] else { return false }
                if key == schema.colorCode,
                   let a = actual.string, let b = requested.string,
                   let ac = LightingCodec.parseColor(a, schema: schema),
                   let bc = LightingCodec.parseColor(b, schema: schema) {
                    guard abs(ac.hue-bc.hue) <= 1,
                          abs(ac.saturation-bc.saturation) < 0.003,
                          abs(ac.brightness-bc.brightness) < 0.003 else { return false }
                } else if key == schema.sceneCode,
                          let a = actual.string, let b = requested.string {
                    // Tuya can reorder JSON object keys when reporting a
                    // scene. Compare structure, not byte-for-byte text.
                    guard let lhs = a.data(using: .utf8), let rhs = b.data(using: .utf8),
                          let left = try? JSONSerialization.jsonObject(with: lhs),
                          let right = try? JSONSerialization.jsonObject(with: rhs),
                          (left as? NSDictionary)?.isEqual(right) == true else {
                        return false
                    }
                } else if key == schema.modeCode,
                          let mode = actual.string, let wanted = requested.string,
                          Set(["colour", "color"]).contains(mode),
                          Set(["colour", "color"]).contains(wanted) {
                    continue
                } else if actual != requested { return false }
            }
        }
        _ = LightingCodec.reconcile(readings, into: &confirmed, schema: schema)
        hasUnconfirmedChanges = false
        lastError = nil
        return true
    }
}

public struct LightingEditorStore {
    let folder: URL
    public init(folder: URL) { self.folder = folder }
    private func file(for id: String) -> URL {
        let hex = id.utf8.map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent("lighting-editor-\(hex).json")
    }
    public func save(_ state: LightingEditorState, id: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: file(for: id), options: .atomic)
    }
    public func load(id: String) throws -> LightingEditorState? {
        guard FileManager.default.fileExists(atPath: file(for: id).path) else { return nil }
        return try JSONDecoder().decode(LightingEditorState.self,
                                        from: Data(contentsOf: file(for: id)))
    }
}
