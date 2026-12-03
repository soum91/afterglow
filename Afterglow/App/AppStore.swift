import Foundation
import SwiftUI
import UIKit
import WidgetKit

@MainActor
final class AppStore: ObservableObject {
    static let shared = AppStore()
    static let refreshID = "com.soum91.afterglow.refresh"

    @Published var token: TuyaToken? = TokenStore.load()
    @Published var lights: [Light] = LightStore.load()
    @Published var scenes: [LightScene] = SceneStore.load()
    @Published var routes: [String: Route] = [:]
    @Published var error: String?
    @Published var loading = false
    @Published var toast: String?
    @Published var finding: String?
    @Published var tvPower: TVPower?
    /// Switches and plugs on the account that aren't shown as lights (yet). Filled by reloadDevices.
    @Published var addable: [DeviceInfo] = []
    @Published var removedDevices: [DeviceInfo] = []
    /// Switches and plugs that appeared in Smart Life since last time, to ask whether a light is on them.
    @Published var newSwitches: [DeviceInfo] = []
    private var lastReload = Date.distantPast

    private var pollTask: Task<Void, Never>?
    private var pending: [String: LightState] = [:]
    private var sending: Set<String> = []
    private var toastTask: Task<Void, Never>?

    init() {
        LightControl.onStatus = { id, status in
            Task { @MainActor in AppStore.shared.received(id, status) }
        }
    }

    var visible: [Light] { lights.filter { !$0.hidden } }
    var groupLights: [Light] { visible.filter(\.belongsToAllLights) }
    var otherDevices: [Light] { visible.filter { !$0.belongsToAllLights } }
    var anyOn: Bool { groupLights.contains { $0.isOn } }

    // MARK: Account

    func signedIn(_ t: TuyaToken) async {
        TokenStore.save(t)
        token = t
        await TuyaClientPool.shared.reset()
        await reloadDevices()
    }

    func signOut() {
        TokenStore.clear()
        token = nil
        Task {
            await TuyaClientPool.shared.reset()
            await LightControl.shared.dropAll()
        }
    }

    // MARK: Devices

    func reloadDevices() async {
        guard let t = TokenStore.load() ?? token else { return }
        loading = true
        defer { loading = false }
        do {
            let client = await TuyaClientPool.shared.client(token: t)
            let all = try await client.allDevices()
            let found = all.filter(\.isLight)
            removedDevices = all.filter { DeviceInfo.excluded.contains($0.id) }.sorted { $0.name < $1.name }
            addable = all.filter { !DeviceInfo.excluded.contains($0.id) && !$0.isLight && $0.isSwitchLike }.sorted { $0.name < $1.name }
            lastReload = .now
            // Spot devices added to Smart Life since last time (not on the very first load).
            let knownKey = "knownDeviceIDs"
            let known = Set(UserDefaults.standard.stringArray(forKey: knownKey) ?? [])
            if !known.isEmpty {
                let fresh = addable.filter { !known.contains($0.id) }
                if !fresh.isEmpty { newSwitches = fresh }
            } else {
                // First time: ask about wall switches only (plugs are usually not lights).
                let walls = addable.filter { ["kg", "tdq", "kgq"].contains($0.category) }
                if !walls.isEmpty { newSwitches = walls }
            }
            UserDefaults.standard.set(all.map(\.id), forKey: knownKey)
            var list = LightStore.load()
            var newOnes: [Light] = []
            // Re-pairing after a Wi-Fi password change can rotate the local
            // Tuya AES key. The home-list response sometimes omits that key;
            // fetch authenticated device detail in one batch before reusing an
            // old key, without making control commands go through the cloud.
            var detailKeys: [String: String] = [:]
            if let details = try? await client.devices(ids: found.map { $0.id }) {
                for detail in details {
                    if let key = detail.localKey, key.utf8.count == 16 {
                        detailKeys[detail.id] = key
                    }
                }
            }
            var changedPairings: [String] = []
            for info in found {
                var updatedInfo = info
                if let fresh = detailKeys[info.id] {
                    updatedInfo.localKey = fresh
                }
                if let i = list.firstIndex(where: { $0.id == info.id }) {
                    let oldKey = list[i].info.localKey
                    if let incoming = updatedInfo.localKey, incoming != oldKey {
                        changedPairings.append(info.id)
                    }
                    list[i].info = updatedInfo
                    if updatedInfo.localKey == nil { list[i].info.localKey = oldKey }
                } else {
                    newOnes.append(Light(info: updatedInfo, order: list.count + newOnes.count))
                }
            }
            // Specs and data point maps for anything we haven't described yet.
            let needSpec = (list + newOnes).filter { $0.functions.isEmpty || $0.dpMap.isEmpty }.map(\.id)
            let specs = await withTaskGroup(of: (String, [String: DPSpec], [String: DPSpec], [String: String]).self) { group in
                for id in needSpec {
                    group.addTask {
                        let spec = try? await client.specification(id: id)
                        let map = (try? await client.dpMap(id: id)) ?? [:]
                        return (id, spec?.functions ?? [:], spec?.status ?? [:], map)
                    }
                }
                var out: [String: ([String: DPSpec], [String: DPSpec], [String: String])] = [:]
                for await r in group { out[r.0] = (r.1, r.2, r.3) }
                return out
            }
            list += newOnes
            for i in list.indices {
                // Migrate legacy switches explicitly added as lighting to the
                // self-contained record used by Siri/App Intents. Never override
                // the user's explicit Off choice or reclassify sockets/strips.
                if list[i].includeInAllLights == nil,
                   DeviceInfo.included.contains(list[i].id) {
                    let category = list[i].info.category
                    if ["kg", "kgq", "tdq", "dlq", "znjdq"].contains(category) {
                        list[i].includeInAllLights = true
                    } else if ["pc", "cz"].contains(category) {
                        list[i].includeInAllLights = false
                    }
                }
                if let s = specs[list[i].id] {
                    if !s.0.isEmpty { list[i].functions = s.0 }
                    if !s.1.isEmpty { list[i].statusSpec = s.1 }
                    if !s.2.isEmpty { list[i].dpMap = s.2 }
                }
            }
            // Lights removed from Smart Life go away here too.
            list.removeAll { l in !found.contains { $0.id == l.id } }
            LightStore.save(list)
            for id in changedPairings {
                await LightControl.shared.invalidatePairing(id)
            }
            lights = LightStore.load()
            Lights.reloadWidgets()
            HomeScreenActions.refresh()
            AfterglowShortcuts.updateAppShortcutParameters()
            if lights.contains(where: { !$0.hasLocal }) && LocalScan.wifiAddress() != nil && finding == nil {
                Task { await findOnWiFi(quiet: true) }
            }
        } catch let e as TuyaError where e.isAuth {
            // An expired/invalid cloud token must never delete the saved credentials,
            // Wi-Fi pairings or local light configuration. Allow explicit reauthorization.
            token = TokenStore.load() ?? token
            error = "Tuya Smart authorization needs renewal: \(e.message). Open Settings → Reconnect Tuya Smart. Your devices remain saved."
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Add a manually selected switch/plug without placing it into the All Lights group.
    func include(_ id: String, _ on: Bool) async {
        if !on { await removeDevice(id); return }
        var excluded = DeviceInfo.excluded
        excluded.remove(id)
        DeviceInfo.excluded = excluded
        var set = DeviceInfo.included
        set.insert(id)
        DeviceInfo.included = set
        await reloadDevices()
        // Persist the user's lighting designation INSIDE the Light record that
        // the Siri AppIntent and widget independently decode. Do not depend
        // solely on included-devices.json surviving app-group re-signing.
        // Ordinary plugs/strips must never join an all-lights command by default.
        if let device = lights.first(where: { $0.id == id }),
           device.includeInAllLights == nil {
            let lightingSwitch = ["kg", "kgq", "tdq", "dlq", "znjdq"].contains(device.info.category)
            updateLight(id) { $0.includeInAllLights = lightingSwitch }
        }
        // The bridge only talks to devices on the Wi-Fi, so find this one first, then send.
        if let l = lights.first(where: { $0.id == id }), !l.hasLocal, LocalScan.wifiAddress() != nil {
            await findOnWiFi(quiet: true)
        }
        let sent = await BridgeSync.pushIfChanged()
        guard let l = lights.first(where: { $0.id == id }) else { show("Added."); return }
        if let why = bridgeProblem(l) {
            show("Added in Afterglow, through the cloud. Not on the bridge: \(why)")
        } else {
            show(sent.map { $0.hasPrefix("Couldn't") ? "Added. The bridge gets it next time Afterglow is open at home." : "Added and sent to the bridge." } ?? "Added and on the bridge.")
        }
    }

    /// Remove the app's reference without turning the real Tuya device off.
    /// Exclusion is persisted BEFORE any network request so cloud reload cannot
    /// restore the device if the user is offline or the token refresh fails.
    func removeDevice(_ id: String) async {
        var excluded = DeviceInfo.excluded
        excluded.insert(id)
        DeviceInfo.excluded = excluded
        var included = DeviceInfo.included
        included.remove(id)
        DeviceInfo.included = included

        let deleted = lights.first(where: { $0.id == id })
        var saved = LightStore.load()
        saved.removeAll { $0.id == id }
        LightStore.save(saved)
        lights = LightStore.load()
        addable.removeAll { $0.id == id }
        if let info = deleted?.info {
            removedDevices.removeAll { $0.id == id }
            removedDevices.append(info)
            removedDevices.sort { $0.name < $1.name }
        }
        newSwitches.removeAll { $0.id == id }
        await LightControl.shared.drop(id)
        Lights.reloadWidgets()
        AfterglowShortcuts.updateAppShortcutParameters()
        // An Afterglow-managed Home accessory is removed from its bridge config.
        // Keystone-managed accessories must still be removed through Keystone.
        let outcome = await BridgeSync.pushIfChanged(force: true)
        if let outcome, outcome.hasPrefix("Couldn't") {
            show("Removed from Afterglow. Bridge sync failed; open Apple Home bridge and retry. Your real device was not switched off.")
        } else {
            show("Removed from Afterglow and Shortcuts. The Tuya device stays paired; manage any separate Keystone Apple Home accessory in Keystone.")
        }
    }

    func restoreDevice(_ id: String) async {
        var excluded = DeviceInfo.excluded
        excluded.remove(id)
        DeviceInfo.excluded = excluded
        removedDevices.removeAll { $0.id == id }
        await reloadDevices()
        if !lights.contains(where: { $0.id == id }) {
            await include(id, true)
        } else {
            _ = await BridgeSync.pushIfChanged(force: true)
            show("Restored in Afterglow.")
        }
    }

    /// Why a device can't go to the bridge (Apple Home, Keystone), or nil if it can.
    func bridgeProblem(_ l: Light) -> String? {
        if (l.localKey ?? "").isEmpty {
            return "Tuya doesn't give out a local key for it, so only the cloud can control it. Matter switches are often like this: add it to Apple Home with its Matter code instead."
        }
        if (l.host ?? "").isEmpty {
            return "it never answered Tuya's local protocol on your Wi-Fi (port 6668). Matter switches often don't: add it to Apple Home with its Matter code instead. If it does have an address, type it under the light in Settings."
        }
        if l.powerCode == nil { return "Afterglow can't find its on/off control." }
        return nil
    }

    /// Picks up devices added in Smart Life (at most every 5 minutes) and sends any change to the bridge.
    func syncDevices(force: Bool = false) async {
        if force || lights.isEmpty || Date().timeIntervalSince(lastReload) > 300 {
            await reloadDevices()
        }
        if let r = await BridgeSync.pushIfChanged(), force { show(r) }
    }

    // MARK: Polling

    func startPolling() {
        pollTask?.cancel()
        Task { await LightControl.shared.setIdle(45) }
        pollTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                await self?.poll(cloud: tick % 5 == 0)
                tick += 1
                try? await Task.sleep(nanoseconds: 4_000_000_000)
            }
        }
        Task { await refreshTV() }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
        Task {
            await LightControl.shared.setIdle(8)
            await LightControl.shared.dropAll()
        }
    }

    private func poll(cloud: Bool) async {
        var missing: [String] = []
        for l in visible {
            if sending.contains(l.id) || pending[l.id] != nil { continue }
            if let st = await LightControl.shared.localStatus(l) {
                merge(l.id, st, online: true)
                routes[l.id] = .local
            } else {
                missing.append(l.id)
            }
        }
        guard cloud, !missing.isEmpty, let t = TokenStore.load() ?? token else { return }
        if let infos = try? await (await TuyaClientPool.shared.client(token: t)).devices(ids: missing) {
            for info in infos where !sending.contains(info.id) && pending[info.id] == nil {
                merge(info.id, info.status, online: info.online)
                if routes[info.id] == nil || routes[info.id] == .local { routes[info.id] = .cloud }
            }
        }
    }

    private func received(_ id: String, _ status: [String: JSONValue]) {
        guard !sending.contains(id), pending[id] == nil else { return }
        merge(id, status, online: true)
    }

    private func merge(_ id: String, _ status: [String: JSONValue], online: Bool) {
        guard let i = lights.firstIndex(where: { $0.id == id }) else { return }
        var l = lights[i]
        l.info.status.merge(status) { _, n in n }
        l.info.online = online
        l.updated = .now
        if l != lights[i] {
            lights[i] = l
            LightStore.update(id) { $0.info.status = l.info.status; $0.info.online = online; $0.updated = l.updated }
        }
    }

    // MARK: Control

    /// Optimistic: the UI moves now, the command follows. Slider drags coalesce so a light
    /// only ever has one command in flight and always ends on the last value.
    func set(_ light: Light, _ target: LightState) {
        guard let i = lights.firstIndex(where: { $0.id == light.id }) else { return }
        let before = lights[i]
        let cmds = before.commands(for: target)
        guard !cmds.isEmpty else { return }
        lights[i] = before.applying(cmds)
        pending[light.id] = target
        pump(light.id)
    }

    private func pump(_ id: String) {
        guard !sending.contains(id), let target = pending.removeValue(forKey: id),
              let light = LightStore.load().first(where: { $0.id == id }) else { return }
        sending.insert(id)
        Task {
            do {
                let route = try await LightControl.shared.apply(target, to: light)
                routes[id] = route
                // Success haptics require an actual physical status readback.
                // A cloud request accepted by the API is not proof the light
                // switched, so give a neutral warning signal instead.
                if pending[id] == nil {
                    if route == .local, let power = light.powerCode,
                       let result = await LightControl.shared.localStatus(light, explicit: true),
                       let observed = result[power]?.boolValue {
                        UINotificationFeedbackGenerator().notificationOccurred(
                            observed == target.on ? .success : .error)
                    } else {
                        UINotificationFeedbackGenerator().notificationOccurred(.warning)
                    }
                }
            } catch {
                if pending[id] == nil {
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
                show("\(light.name): \(error.localizedDescription)")
                if let fresh = LightStore.load().first(where: { $0.id == id }), let i = lights.firstIndex(where: { $0.id == id }) {
                    lights[i] = fresh
                }
            }
            sending.remove(id)
            if pending[id] != nil {
                pump(id)
            } else {
                // Reload the stored copy, which includes what the light echoed back.
                if let fresh = LightStore.load().first(where: { $0.id == id }), let i = lights.firstIndex(where: { $0.id == id }) {
                    var merged = lights[i]
                    merged.info.status.merge(fresh.info.status) { _, n in n }
                    lights[i] = merged
                }
                Lights.reloadWidgets()
            }
        }
    }

    func toggle(_ light: Light) {
        set(light, LightState(on: !light.isOn))
        if light.isOn && visible.filter({ $0.isOn }).count == 1 { Donate.lightsOff() }
    }

    func setAll(on: Bool) {
        Task {
            do {
                let failed = try await Lights.set(nil, on: on)
                lights = mergedWithStore()
                if !failed.isEmpty {
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                    show("Could not switch: \(failed.joined(separator: ", ")). Check Tuya Smart authorization and Wi-Fi.")
                } else {
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                    show("Sent \(on ? "on" : "off") to \(Lights.groupedLights().filter { $0.powerCode != nil }.count) lights. Other devices were left unchanged.")
                }
                if on { Donate.lightsOn() } else { Donate.lightsOff() }
            } catch { show(error.localizedDescription) }
        }
    }

    func run(_ scene: LightScene) async {
        // Optimistic update first, then let the engine send everything in parallel.
        for (l, t) in scene.targets(lights) {
            if let i = lights.firstIndex(where: { $0.id == l.id }) { lights[i] = lights[i].applying(l.commands(for: t)) }
        }
        do {
            if !(await BridgeFadeHandoff.start(scene)) { try await SceneEngine.run(scene) }
            Donate.scene(scene)
        } catch {
            show(error.localizedDescription)
        }
        lights = mergedWithStore()
        scenes = SceneStore.load()
    }

    private func mergedWithStore() -> [Light] {
        let stored = LightStore.load()
        return lights.map { l in
            guard let s = stored.first(where: { $0.id == l.id }) else { return l }
            var m = l
            m.info.status.merge(s.info.status) { _, n in n }
            return m
        }
    }

    // MARK: Editing

    func saveLights(_ list: [Light]) {
        var ordered = list
        for i in ordered.indices { ordered[i].order = i }
        LightStore.save(ordered)
        lights = LightStore.load()
        Lights.reloadWidgets()
        HomeScreenActions.refresh()
        AfterglowShortcuts.updateAppShortcutParameters()
    }

    func updateLight(_ id: String, _ change: (inout Light) -> Void) {
        LightStore.update(id, change)
        lights = LightStore.load()
        Lights.reloadWidgets()
        HomeScreenActions.refresh()
        AfterglowShortcuts.updateAppShortcutParameters()
        Task { await LightControl.shared.drop(id) }
    }

    func renameLight(_ id: String, to proposed: String) {
        guard let current = lights.first(where: { $0.id == id }) else { return }
        let trimmed = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > 48 { show("Use a name shorter than 49 characters."); return }
        let effective = trimmed.isEmpty ? current.info.name : trimmed
        if lights.contains(where: {
            $0.id != id && $0.name.caseInsensitiveCompare(effective) == .orderedSame
        }) {
            show("Another device already has that name. Choose a distinct name for Siri.")
            return
        }
        updateLight(id) { $0.customName = trimmed.isEmpty ? nil : trimmed }
        Task { await BridgeSync.pushIfChanged(force: true) }
        show("Renamed to \(effective). Siri and widgets will use this name.")
    }

    func moveLight(_ sourceID: String, before targetID: String) {
        guard sourceID != targetID else { return }
        var ordered = lights
        guard let from = ordered.firstIndex(where: { $0.id == sourceID }),
              let to = ordered.firstIndex(where: { $0.id == targetID }) else { return }
        let moving = ordered.remove(at: from)
        let destination = ordered.firstIndex(where: { $0.id == targetID }) ?? to
        ordered.insert(moving, at: destination)
        saveLights(ordered)
    }

    func stepLight(_ id: String, forward: Bool) {
        guard let from = lights.firstIndex(where: { $0.id == id }) else { return }
        let target = from + (forward ? 1 : -1)
        guard lights.indices.contains(target), lights[target].belongsToAllLights == lights[from].belongsToAllLights else { return }
        var ordered = lights
        ordered.swapAt(from, target)
        saveLights(ordered)
    }

    func saveScene(_ s: LightScene) {
        var list = SceneStore.load()
        if let i = list.firstIndex(where: { $0.id == s.id }) { list[i] = s } else { list.append(s) }
        SceneStore.save(list)
        scenes = list
        Geo.shared.sync()
        Lights.reloadWidgets()
        AfterglowShortcuts.updateAppShortcutParameters()
        Task { await BridgeSync.pushIfChanged() }
    }

    func deleteScene(_ s: LightScene) {
        var list = SceneStore.load()
        list.removeAll { $0.id == s.id }
        SceneStore.save(list)
        scenes = list
        Geo.shared.sync()
        AfterglowShortcuts.updateAppShortcutParameters()
        Task { await BridgeSync.pushIfChanged() }
    }

    func moveScenes(_ list: [LightScene]) {
        SceneStore.save(list)
        scenes = list
    }

    // MARK: TV

    func refreshTV() async {
        guard TVConfig.stored.isSet else { tvPower = nil; return }
        tvPower = await TV.power()
    }

    // MARK: Messages

    func show(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled { toast = nil }
        }
    }
}
