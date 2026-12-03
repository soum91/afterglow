#if canImport(SwiftUI)
import SwiftUI

/// A real controller surface to replace placeholder color/temperature controls.
/// Wire send and read to the EXISTING authenticated Tuya LAN session.
/// Do not automatically fall back to Tuya cloud after a LAN failure.
@MainActor
public struct LightControlStudio: View {
    public let deviceID: String
    public let title: String
    public let schema: LightingSchema
    public let scenes: [ScenePreset]
    public let stateFolder: URL
    public let send: ([String: LightDP]) async throws -> Void
    public let read: () async throws -> [String: LightDP]

    @State private var editor = LightingEditorState()
    @State private var sceneDraft: TuyaScene?
    @State private var selectedScene: ScenePreset?
    @State private var selectedSceneUnit = 0
    @State private var sending = false
    @State private var status = ""
    private let gold = Color(red: 1.0, green: 0.73, blue: 0.29)

    public init(deviceID: String, title: String, schema: LightingSchema,
                scenes: [ScenePreset], stateFolder: URL,
                send: @escaping ([String: LightDP]) async throws -> Void,
                read: @escaping () async throws -> [String: LightDP]) {
        self.deviceID = deviceID; self.title = title
        self.schema = schema; self.scenes = scenes; self.stateFolder = stateFolder
        self.send = send; self.read = read
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title).font(.title2.bold())
                        Text(editor.confirmed.lastConfirmed.map {
                            "Device checked " + $0.formatted(date: .omitted, time: .shortened)
                        } ?? "Device state not confirmed")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        let target = !(editor.confirmed.power ?? false)
                        submit(LightingCodec.power(target, schema: schema))
                    } label: {
                        Image(systemName: editor.confirmed.power == true ?
                              "power.circle.fill" : "power.circle")
                            .font(.system(size: 36)).foregroundStyle(gold)
                    }
                    .disabled(sending)
                }
                Picker("Lighting mode", selection: $editor.tab) {
                    Text("White").tag(LightingTab.white)
                    Text("Color").tag(LightingTab.color)
                    Text("Scenes").tag(LightingTab.scenes)
                }
                .pickerStyle(.segmented)
                .onChange(of: editor.tab) { _, _ in persist() }
                Group {
                    switch editor.tab {
                    case .white: whiteEditor
                    case .color: colorEditor
                    case .scenes: sceneEditor
                    }
                }
                if editor.hasUnconfirmedChanges {
                    Label("Selected values saved locally; device has not confirmed them.",
                          systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
                if !status.isEmpty {
                    Text(status).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(18)
        }
        .background(Color(red: 0.055, green: 0.065, blue: 0.09))
        .foregroundStyle(.white)
        .task { await restoreAndQuery() }
    }

    private var whiteEditor: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label("WHITE TEMPERATURE", systemImage: "thermometer.medium")
                    .font(.caption.bold()).foregroundStyle(gold)
                Spacer()
                Text("\(editor.whiteKelvin) K").monospacedDigit().font(.headline)
            }
            LinearGradient(colors: [.orange, Color(red: 1, green: 0.89, blue: 0.66),
                                     .white, Color(red: 0.64, green: 0.81, blue: 1)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(height: 22).clipShape(Capsule())
            Slider(value: Binding(get: { Double(editor.whiteKelvin) },
                                  set: { editor.whiteKelvin = Int($0); persist() }),
                   in: Double(schema.minKelvin)...Double(schema.maxKelvin), step: 50) { editing in
                if !editing { commitWhite() }
            }
            .tint(gold)
            HStack(spacing: 7) {
                presetTemperature("Candle", min(schema.maxKelvin, max(schema.minKelvin, 2700)))
                presetTemperature("Warm", min(schema.maxKelvin, max(schema.minKelvin, 3300)))
                presetTemperature("Neutral", min(schema.maxKelvin, max(schema.minKelvin, 4500)))
                presetTemperature("Daylight", min(schema.maxKelvin, max(schema.minKelvin, 6500)))
            }
            labeledSlider("Brightness", value: $editor.whiteBrightness) {
                commitWhite()
            }
        }
        .padding(16)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 19))
    }

    private func presetTemperature(_ name: String, _ kelvin: Int) -> some View {
        Button {
            editor.whiteKelvin = kelvin
            commitWhite()
        } label: {
            VStack(spacing: 5) {
                Circle().fill(Color(red: kelvin < 3500 ? 1 : 0.86,
                                    green: kelvin < 3500 ? 0.68 : 0.91,
                                    blue: kelvin < 3500 ? 0.37 : 1))
                    .frame(width: 30, height: 30)
                Text(name).font(.system(size: 10)).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .buttonStyle(.plain)
    }

    private func commitWhite() {
        persist()
        submit(LightingCodec.white(kelvin: editor.whiteKelvin,
                                   brightness: editor.whiteBrightness, schema: schema))
    }

    private var colorEditor: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("HUE & SATURATION", systemImage: "paintpalette")
                .font(.caption.bold()).foregroundStyle(gold)
            HSBColorWheel(hue: Binding(get: { Double(editor.color.hue) },
                                           set: { editor.color.hue = Int($0); persist() }),
                          saturation: Binding(get: { editor.color.saturation },
                                              set: { editor.color.saturation = $0; persist() }),
                          onEnded: { commitColor() })
                .frame(height: 248)
            labeledSlider("Saturation", value: Binding(get: { editor.color.saturation },
                                                       set: { editor.color.saturation = $0; persist() })) {
                commitColor()
            }
            labeledSlider("Color brightness", value: Binding(get: { editor.color.brightness },
                                                             set: { editor.color.brightness = $0; persist() })) {
                commitColor()
            }
        }
        .padding(16)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 19))
    }

    private func commitColor() {
        persist()
        do { submit(try LightingCodec.color(editor.color, schema: schema)) }
        catch { status = error.localizedDescription }
    }

    private var sceneEditor: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("DEVICE SCENES", systemImage: "sparkles")
                .font(.caption.bold()).foregroundStyle(gold)
            if scenes.isEmpty {
                Text("No scene presets were reported by this device.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 9) {
                        ForEach(scenes) { preset in
                            Button {
                                selectedScene = preset
                                editor.selectedSceneID = preset.id
                                sceneDraft = TuyaSceneCodec.parse(preset.rawDevicePayload)
                                editor.sceneDraftPayload = sceneDraft?.raw
                                selectedSceneUnit = 0
                                persist()
                            } label: {
                                VStack(spacing: 7) {
                                    Circle().fill(.angularGradient(colors:
                                        [.purple, .cyan, .yellow, .pink, .purple], center: .center))
                                        .frame(width: 62, height: 62)
                                        .overlay(Circle().stroke(selectedScene?.id == preset.id ? gold : .clear, lineWidth: 3))
                                    Text(preset.title).font(.caption)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            if let scene = sceneDraft {
                HStack {
                    Text("Colors").font(.headline)
                    Spacer()
                    Button("Add color") {
                        if let revised = try? TuyaSceneCodec.appendColor(scene,
                            color: HSVState(hue: 0, saturation: 1, brightness: 1)) {
                            sceneDraft = revised
                            editor.sceneDraftPayload = revised.raw
                            selectedSceneUnit = revised.units.count - 1
                            persist()
                        }
                    }
                    .disabled(scene.units.count >= 8)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(scene.units.indices, id: \.self) { index in
                            Button {
                                selectedSceneUnit = index
                            } label: {
                                Circle().fill(Color(hue: Double(scene.units[index].color.hue)/360,
                                                    saturation: scene.units[index].color.saturation,
                                                    brightness: scene.units[index].color.brightness))
                                    .frame(width: 35, height: 35)
                                    .overlay(Circle().stroke(selectedSceneUnit == index ? gold : .white.opacity(0.2), lineWidth: 3))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if scene.units.indices.contains(selectedSceneUnit) {
                    let current = scene.units[selectedSceneUnit]
                    Picker("Effect", selection: Binding(get: { current.effect },
                        set: { newMode in editUnit(effect: newMode) })) {
                        ForEach(SceneEffect.allCases, id: \.self) { effect in
                            Text(effect.name).tag(effect)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text(current.effect == .flash ? "Flash interval" : "Transition duration")
                        .font(.caption)
                    Slider(value: Binding(get: {
                        Double(current.effect == .flash ? current.switchDuration : current.gradientDuration)
                    }, set: { value in
                        if current.effect == .flash { editUnit(switchDuration: Int(value)) }
                        else { editUnit(gradientDuration: Int(value)) }
                    }), in: 0...100, step: 1)
                    .tint(gold)
                    Text("Timing uses this device's Tuya 0–100 units, not guessed seconds.")
                        .font(.caption2).foregroundStyle(.secondary)
                    HSBColorWheel(hue: Binding(get: { Double(current.color.hue) }, set: {
                        editUnit(color: HSVState(hue: Int($0), saturation: current.color.saturation,
                                                 brightness: current.color.brightness))
                    }), saturation: Binding(get: { current.color.saturation }, set: {
                        editUnit(color: HSVState(hue: current.color.hue, saturation: $0,
                                                 brightness: current.color.brightness))
                    }), onEnded: {})
                    .frame(height: 210)
                    if scene.units.count > 1 {
                        Button("Remove this color", role: .destructive) {
                            if let revised = try? TuyaSceneCodec.removeColor(scene, at: selectedSceneUnit) {
                                sceneDraft = revised
                                editor.sceneDraftPayload = revised.raw
                                selectedSceneUnit = min(selectedSceneUnit, revised.units.count - 1)
                                persist()
                            }
                        }
                    }
                }
                Button {
                    do { submit(try LightingCodec.scene(rawPayload: scene.raw, schema: schema)) }
                    catch { status = error.localizedDescription }
                } label: {
                    Label("Apply device scene", systemImage: "play.fill")
                        .frame(maxWidth: .infinity).padding(11)
                }
                .buttonStyle(.borderedProminent).tint(gold)
                .disabled(sending)
            } else if let selectedScene {
                Text("This preset's legacy format cannot be safely edited. It can still be applied unchanged.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Apply \(selectedScene.title)") {
                    do { submit(try LightingCodec.scene(rawPayload: selectedScene.rawDevicePayload, schema: schema)) }
                    catch { status = error.localizedDescription }
                }
            }
        }
        .padding(16)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 19))
    }

    private func editUnit(color: HSVState? = nil, effect: SceneEffect? = nil,
                          switchDuration: Int? = nil, gradientDuration: Int? = nil) {
        guard let sceneDraft else { return }
        self.sceneDraft = try? TuyaSceneCodec.update(sceneDraft, unit: selectedSceneUnit,
            color: color, effect: effect, switchDuration: switchDuration,
            gradientDuration: gradientDuration)
        editor.sceneDraftPayload = self.sceneDraft?.raw
        persist()
    }

    private func labeledSlider(_ name: String, value: Binding<Double>,
                               onFinished: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text(name).font(.subheadline)
                Spacer()
                Text("\(Int((value.wrappedValue * 100).rounded()))%")
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: value, in: 0...1, onEditingChanged: { editing in
                if !editing { onFinished() }
            }).tint(gold)
        }
    }

    private func persist() {
        try? LightingEditorStore(folder: stateFolder).save(editor, id: deviceID)
    }

    private func restoreAndQuery() async {
        if let saved = try? LightingEditorStore(folder: stateFolder).load(id: deviceID) {
            editor = saved
        }
        if let savedID = editor.selectedSceneID,
           let preset = scenes.first(where: { $0.id == savedID }) {
            selectedScene = preset
            sceneDraft = editor.sceneDraftPayload.flatMap(TuyaSceneCodec.parse)
                         ?? TuyaSceneCodec.parse(preset.rawDevicePayload)
        }
        do {
            let dp = try await read()
            editor.ingest(dp, schema: schema)
            status = "Current state refreshed from light"
            persist()
        } catch {
            status = "LAN status unavailable: \(error.localizedDescription)"
        }
    }

    private func submit(_ command: [String: LightDP]) {
        guard !sending else { return }
        sending = true
        editor.hasUnconfirmedChanges = true
        editor.lastError = nil
        status = "Sending directly over local Wi-Fi…"
        persist()
        Task {
            defer { sending = false; persist() }
            do {
                try await send(command)
                for attempt in 0..<3 {
                    if attempt > 0 {
                        try? await Task.sleep(for: .milliseconds(250 * attempt))
                    }
                    guard let dp = try? await read() else { continue }
                    if editor.confirmRequestedState(expected: command, readings: dp, schema: schema) {
                        status = "Confirmed by device"
                        return
                    }
                }
                status = "Sent over LAN, but the device hasn't confirmed the new state."
            } catch {
                editor.lastError = error.localizedDescription
                status = "Local control failed: \(error.localizedDescription). No cloud request sent."
            }
        }
    }
}

/// Picker appearance is intentionally independent of the Smart Life UI.
/// Hue is angular; saturation is radial. Brightness is a separate control.
public struct HSBColorWheel: View {
    @Binding var hue: Double
    @Binding var saturation: Double
    var onEnded: () -> Void
    private let spectral: [Color] = stride(from: 0.0, through: 1.0, by: 1.0/24).map {
        Color(hue: $0, saturation: 1, brightness: 1)
    }
    public var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let center = side / 2
            let angle = hue * Double.pi / 180
            ZStack {
                Circle().fill(AngularGradient(colors: spectral, center: .center))
                Circle().fill(RadialGradient(colors: [.white, .clear], center: .center,
                                             startRadius: 0, endRadius: center))
                Circle().stroke(.white.opacity(0.25), lineWidth: 1)
                Circle().fill(.white)
                    .frame(width: 24, height: 24)
                    .overlay(Circle().stroke(.black.opacity(0.55), lineWidth: 2))
                    .shadow(radius: 3)
                    .position(x: center + CGFloat(cos(angle) * saturation) * center * 0.90,
                              y: center + CGFloat(sin(angle) * saturation) * center * 0.90)
            }
            .frame(width: side, height: side)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { gesture in
                    let cx = gesture.location.x - geo.size.width/2
                    let cy = gesture.location.y - geo.size.height/2
                    hue = (atan2(Double(cy), Double(cx)) * 180 / .pi + 360)
                        .truncatingRemainder(dividingBy: 360)
                    saturation = min(1, hypot(cx, cy) / (side/2))
                }
                .onEnded { _ in onEnded() })
        }
    }
}
#endif
