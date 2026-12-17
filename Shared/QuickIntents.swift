import AppIntents
import WidgetKit

struct FavouriteLightConfig: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Favourite light"
    @Parameter(title: "Light") var light: LightEntity?
}
/// Dedicated widget picker: unlike Siri's LightQuery, this lists real,
/// visible, controllable devices only (including user-added wall switches
/// and power strips). "All lights" is a separate widget action, not a slot.
struct WidgetSwitchEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Switch"
    static var defaultQuery = WidgetSwitchQuery()

    var id: String
    var name: String
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct WidgetSwitchQuery: EntityStringQuery {
    private func choices() -> [WidgetSwitchEntity] {
        LightStore.visible()
            .filter { $0.powerCode != nil }
            .map { WidgetSwitchEntity(id: $0.id, name: $0.name) }
    }

    func entities(for identifiers: [String]) async throws -> [WidgetSwitchEntity] {
        choices().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [WidgetSwitchEntity] {
        let needle = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return choices().filter { needle.isEmpty || $0.name.localizedCaseInsensitiveContains(needle) }
    }

    func suggestedEntities() async throws -> [WidgetSwitchEntity] { choices() }
}

/// iOS provides the native "Edit Widget" sheet from these App Intent
/// parameters. Each placed widget/Smart Stack instance keeps its own values.
struct LightsWidgetConfig: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Configure Afterglow"
    static var description = IntentDescription("Choose the switches and bulk actions shown in this widget.")

    @Parameter(title: "Show switches", default: true)
    var showSwitches: Bool

    // Explicit slots preserve the user's ordering. Empty slots are skipped;
    // no user preference is written into the app's global light ordering.
    @Parameter(title: "Switch 1")
    var switch1: WidgetSwitchEntity?
    @Parameter(title: "Switch 2")
    var switch2: WidgetSwitchEntity?
    @Parameter(title: "Switch 3")
    var switch3: WidgetSwitchEntity?
    @Parameter(title: "Switch 4")
    var switch4: WidgetSwitchEntity?
    @Parameter(title: "Switch 5")
    var switch5: WidgetSwitchEntity?
    @Parameter(title: "Switch 6")
    var switch6: WidgetSwitchEntity?

    @Parameter(title: "Show All On", default: true)
    var showAllOn: Bool
    @Parameter(title: "Show All Off", default: true)
    var showAllOff: Bool

    init() {}

    var selectedIDs: [String] {
        var seen = Set<String>()
        return [switch1, switch2, switch3, switch4, switch5, switch6]
            .compactMap { $0?.id }
            .filter { seen.insert($0).inserted }
    }
}

enum LightStep: String, AppEnum {
    case brighter, dimmer
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Brightness"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [.brighter: "Brighter", .dimmer: "Dimmer"]
}
@available(iOS 18.0, *) struct BrightnessConfig: ControlConfigurationIntent {
    static var title: LocalizedStringResource = "Light brightness"
    @Parameter(title: "Light") var light: LightEntity?
    @Parameter(title: "Direction", default: .brighter) var direction: LightStep
}
struct StepLightIntent: AppIntent {
    #if WIDGET_EXTENSION
    // The widget extension cannot be launched to run intents on this iOS, so
    // Shortcuts must only see (and run) the copy inside the app.
    static let isDiscoverable = false
    #endif
    static var title: LocalizedStringResource = "Adjust Light Brightness"
    @Parameter(title: "Light") var light: LightEntity?
    @Parameter(title: "Direction") var direction: LightStep
    init() { direction = .brighter }
    init(_ light: LightEntity?, _ direction: LightStep) { self.light = light; self.direction = direction }
    func perform() async throws -> some IntentResult {
        await Lights.refresh()
        let targets = LightStore.snaps().filter { ($0.id == light?.id || light == nil || light?.isAll == true) && $0.canDim }
        guard !targets.isEmpty else { throw TuyaError(message: "No dimmable light found for this control.") }
        for target in targets { try await Lights.setBrightness(target.id, percent: max(1, min(100, target.percent + (direction == .brighter ? 10 : -10)))) }
        return .result()
    }
}
