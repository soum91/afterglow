import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

enum Route: String, Codable { case local, cloud }

/// Sends commands to lights: straight over Wi-Fi when we know where the light is, otherwise
/// (or if that fails) through Tuya's cloud. Used by the app, the widget, Control Center and Siri.
actor LightControl {
    static let shared = LightControl()

    /// The app sets this to hear status pushes from open local connections.
    nonisolated(unsafe) static var onStatus: (@Sendable (String, [String: JSONValue]) -> Void)?

    private var links: [String: LocalLink] = [:]
    private var closers: [String: Task<Void, Never>] = [:]
    private var lastRoute: [String: Route] = [:]
    /// Lights whose local connection failed recently: go straight to the cloud for a bit.
    private var localCooldown: [String: Date] = [:]
    // Cached only after the bulb itself reports its numeric LAN DP family.
    // White/color sliders then send immediately without an extra preflight query.
    private var verifiedLANMap: [String: [String: String]] = [:]
    // Actor methods become reentrant across await. Serialize queries and writes
    // on each physical TCP connection: otherwise polling consumes the command
    // response and makes sliders/scenes appear slow or unconfirmed.
    private var activeDevices: Set<String> = []
    private var deviceWaiters: [String: [CheckedContinuation<Void, Never>]] = [:]

    private func acquire(_ id: String) async {
        if activeDevices.contains(id) {
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                deviceWaiters[id, default: []].append(c)
            }
        } else {
            activeDevices.insert(id)
        }
    }

    private func release(_ id: String) {
        if var queue = deviceWaiters[id], !queue.isEmpty {
            let next = queue.removeFirst()
            deviceWaiters[id] = queue.isEmpty ? nil : queue
            next.resume()
        } else {
            activeDevices.remove(id)
        }
    }

    /// How long an idle local connection stays open. The app keeps it longer for live updates.
    var idleSeconds: Double = 8

    func setIdle(_ s: Double) { idleSeconds = s }
    func route(_ id: String) -> Route? { lastRoute[id] }

    // MARK: Commands

    /// Takes a light to `target`. Returns how it got there.
    @discardableResult
    func apply(_ target: LightState, to light: Light, force: Bool = false) async throws -> Route {
        let cmds = light.commands(for: target, force: force)
        guard !cmds.isEmpty else { return lastRoute[light.id] ?? .local }
        return try await send(cmds, to: light)
    }

    @discardableResult
    func send(_ cmds: [(String, JSONValue)], to light: Light) async throws -> Route {
        var localError: Error?
        if canTryLocal(light) {
            await acquire(light.id)
            defer { release(light.id) }
            do {
                let link = try await link(for: light)
                // Numeric DP IDs should come from the actual device. On the
                // first connection, learn them before any local command.
                let raw = verifiedLANMap[light.id] == nil ? (try? await link.query()) : nil
                let mapping = verifiedLANMap[light.id] ?? light.codeMap(seen: raw)
                guard raw == nil || !(raw?.isEmpty ?? true) else {
                    throw LocalError("Device did not return numeric LAN data points.")
                }
                var addressed = light
                addressed.dpMap = mapping
                guard let dps = addressed.localDPS(cmds), !dps.isEmpty else {
                    throw LocalError("No verified local data-point mapping.")
                }
                verifiedLANMap[light.id] = mapping
                if mapping != light.dpMap {
                    LightStore.update(light.id) { $0.dpMap = mapping }
                }
                let echoed = try await link.setConfirmed(dps, timeout: 0.65)
                touch(light.id)
                localCooldown[light.id] = nil
                lastRoute[light.id] = .local
                var updated = light.applying(cmds)
                if let echoed, !echoed.isEmpty {
                    updated = updated.applying(status: light.cloudStatus(echoed))
                }
                save(updated)
                return .local
            } catch {
                localError = error
                await drop(light.id)
                localCooldown[light.id] = Date().addingTimeInterval(8)
            }
        }
        guard let token = TokenStore.load() else {
            throw localError ?? TuyaError(message: "Open Afterglow and sign in first.")
        }
        do {
            try await (await TuyaClientPool.shared.client(token: token)).send(id: light.id, cmds)
        } catch {
            if let localError { throw TuyaError(message: "Wi-Fi: \(localError.localizedDescription) Cloud: \(error.localizedDescription)") }
            throw error
        }
        lastRoute[light.id] = .cloud
        save(light.applying(cmds))
        return .cloud
    }

    /// Advanced editor: direct authenticated Tuya LAN ONLY.
    /// Never substitute a cloud response or optimistically mark DPs confirmed.
    /// The editor queries physical status separately before saving it.
    func sendLocalOnly(_ cmds: [(String, JSONValue)], to light: Light) async throws {
        // A cooldown generated by background polling is not proof that a
        // user-requested LAN action is impossible. Retry the known endpoint
        // directly; still never switch implicitly to the cloud.
        guard light.hasLocal, let host = light.host, !host.isEmpty else {
            throw LocalError("Missing local address or key. Recover this light's Wi-Fi pairing.")
        }
        await acquire(light.id)
        defer { release(light.id) }
        do {
            let link = try await link(for: light)
            // The cloud's "bright_value" and "scene_data" names can correspond
            // to numeric DPs 22/25, not 3/6. Query actual DP IDs once before
            // sending an advanced control, and retain the mapping.
            let raw = verifiedLANMap[light.id] == nil ? (try await link.query()) : [:]
            guard !raw.isEmpty || verifiedLANMap[light.id] != nil else {
                throw LocalError("No authenticated Tuya DP response; cannot safely address color or scene.")
            }
            let mapping = verifiedLANMap[light.id] ?? light.codeMap(seen: raw)
            var addressed = LightStore.load().first(where: { $0.id == light.id }) ?? light
            addressed.dpMap = mapping
            guard let dps = addressed.localDPS(cmds), !dps.isEmpty else {
                throw LocalError("The bulb did not expose matching numeric LAN DPs for this command.")
            }
            verifiedLANMap[light.id] = mapping
            if mapping != light.dpMap {
                LightStore.update(light.id) { $0.dpMap = mapping }
            }
            try await link.set(dps)
            touch(light.id)
            lastRoute[light.id] = .local
            localCooldown[light.id] = nil
        } catch {
            await drop(light.id)
            localCooldown[light.id] = Date().addingTimeInterval(2)
            throw error
        }
    }

    /// Runs one target per light at the same time.
    func apply(_ targets: [(Light, LightState)], force: Bool = false) async -> [String: Error] {
        // Serialize commands to the Tuya cloud. Sending every socket/light at once
        // can race token rotation and trigger rate limits, leaving only one controlled.
        var errors: [String: Error] = [:]
        for (light, target) in targets {
            do { try await apply(target, to: light, force: force) }
            catch { errors[light.id] = error }
        }
        return errors
    }

    // MARK: Status

    /// Fresh status over Wi-Fi, or nil if the light isn't reachable locally.
    func localStatus(_ light: Light, explicit: Bool = false) async -> [String: JSONValue]? {
        guard explicit ? light.hasLocal : canTryLocal(light) else { return nil }
        await acquire(light.id)
        defer { release(light.id) }
        do {
            let link = try await link(for: light)
            let dps = try await link.query()
            let mapping = light.codeMap(seen: dps)
            if !dps.isEmpty { verifiedLANMap[light.id] = mapping }
            if mapping != light.dpMap && !dps.isEmpty {
                LightStore.update(light.id) { $0.dpMap = mapping }
            }
            touch(light.id)
            lastRoute[light.id] = .local
            localCooldown[light.id] = nil
            return light.cloudStatus(dps)
        } catch {
            await drop(light.id)
            localCooldown[light.id] = Date().addingTimeInterval(explicit ? 2 : 15)
            return nil
        }
    }

    // MARK: Connections

    private func canTryLocal(_ light: Light) -> Bool {
        guard light.hasLocal, let host = light.host else { return false }
        if let until = localCooldown[light.id], until > Date() { return false }
        // Off home Wi-Fi a LAN address just times out, so don't wait for it.
        guard let me = LocalScan.wifiAddress() else { return false }
        return Self.sameSubnet(me, host)
    }

    static func sameSubnet(_ a: String, _ b: String) -> Bool {
        let x = a.split(separator: "."), y = b.split(separator: ".")
        guard x.count == 4, y.count == 4 else { return true }
        return x[0..<3] == y[0..<3]
    }

    private func link(for light: Light) async throws -> LocalLink {
        if let l = links[light.id], await l.isOpen { return l }
        links[light.id] = nil
        guard let host = light.host, let key = light.localKey else { throw LocalError("No local address.") }
        let id = light.id
        let onDPS: @Sendable ([String: JSONValue]) -> Void = { dps in
            Task { await LightControl.shared.pushed(id, dps) }
        }
        let onClose: @Sendable (String) -> Void = { _ in
            Task { await LightControl.shared.forget(id) }
        }
        let known = Array(light.codeMap().keys)
        var link: LocalLink
        if let v = light.version {
            link = LocalLink(devId: id, host: host, localKey: key, version: v, knownDPs: known, timeout: 3, onDPS: onDPS, onClose: onClose)
            do {
                try await link.open()
            } catch {
                await link.close()
                let found = try await LocalLink.detect(devId: id, host: host, localKey: key, knownDPs: known, timeout: 3, onDPS: onDPS, onClose: onClose)
                link = found.0
            }
        } else {
            let found = try await LocalLink.detect(devId: id, host: host, localKey: key, knownDPs: known, timeout: 3, onDPS: onDPS, onClose: onClose)
            link = found.0
        }
        if light.version != link.version {
            let v = link.version
            LightStore.update(id) { $0.version = v }
        }
        links[id] = link
        touch(id)
        return link
    }

    private func touch(_ id: String) {
        closers[id]?.cancel()
        let wait = idleSeconds
        closers[id] = Task {
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            if Task.isCancelled { return }
            await self.drop(id)
        }
    }

    func drop(_ id: String) async {
        closers[id]?.cancel()
        closers[id] = nil
        if let l = links.removeValue(forKey: id) { await l.close() }
    }

    func dropAll() async {
        for id in Array(links.keys) { await drop(id) }
    }

    func invalidatePairing(_ id: String) async {
        // An explicit cloud-authorized key rotation invalidates the cached
        // session, DP mapping and 8-second cooldown. Next tap handshakes with
        // the new key; do not attempt a stale encrypted control command.
        await drop(id)
        verifiedLANMap[id] = nil
        localCooldown[id] = nil
    }

    private func forget(_ id: String) {
        links[id] = nil
        closers[id]?.cancel()
        closers[id] = nil
    }

    private func pushed(_ id: String, _ dps: [String: JSONValue]) {
        guard let light = LightStore.load().first(where: { $0.id == id }) else { return }
        let status = light.cloudStatus(dps)
        guard !status.isEmpty else { return }
        save(light.applying(status: status))
        Self.onStatus?(id, status)
    }

    private func save(_ light: Light) {
        var list = LightStore.load()
        if let i = list.firstIndex(where: { $0.id == light.id }) {
            list[i].info.status.merge(light.info.status) { _, new in new }
            list[i].updated = light.updated
            LightStore.save(list)
        }
    }
}

extension Light {
    func applying(status: [String: JSONValue]) -> Light {
        applying(status.map { ($0.key, $0.value) })
    }
}

/// Entry points for code outside the app's UI (widget, Control Center, Siri, background).
enum Lights {
    static func all() -> [Light] { LightStore.visible() }
    static func groupedLights() -> [Light] { LightStore.visible().filter(\.belongsToAllLights) }
    static func find(_ id: String) -> Light? { LightStore.load().first { $0.id == id } }

    /// Returns the names of lights that didn't answer (throws only if none did).
    @discardableResult
    static func set(_ ids: [String]?, on: Bool) async throws -> [String] {
        let pool = ids == nil ? groupedLights() : all()
        let targets = (ids.map { wanted in pool.filter { wanted.contains($0.id) } } ?? pool).filter { $0.powerCode != nil }
        guard !targets.isEmpty else { throw TuyaError(message: "No lights found. Open Afterglow first.") }
        let errors = await LightControl.shared.apply(targets.map { ($0, LightState(on: on)) }, force: true)
        reloadWidgets()
        if errors.count == targets.count, let e = errors.values.first { throw e }
        return targets.filter { errors[$0.id] != nil }.map(\.name)
    }

    static func toggle(_ id: String?) async throws -> Bool {
        if let id, let l = find(id) {
            let on = !l.isOn
            try await LightControl.shared.apply(LightState(on: on), to: l, force: true)
            reloadWidgets()
            return on
        }
        let anyOn = groupedLights().contains { $0.isOn }
        try await set(nil, on: !anyOn)
        return !anyOn
    }

    /// Explicit targets must NEVER silently fall back to 'all lights' when a
    /// named light was deleted, renamed, hidden, or is the wrong device type.
    private static func targets(_ id: String?, supports: (Light) -> Bool,
                                capability: String) throws -> [Light] {
        let pool: [Light]
        if let id {
            guard let chosen = all().first(where: { $0.id == id }) else {
                throw TuyaError(message: "That light is not available in Afterglow. Re-select it in Shortcuts.")
            }
            pool = [chosen]
        } else {
            pool = groupedLights()
        }
        let matching = pool.filter(supports)
        guard !matching.isEmpty else {
            throw TuyaError(message: "The selected light doesn't support \(capability).")
        }
        return matching
    }

    private static func applyChanges(_ targets: [(Light, LightState)]) async throws {
        let errors = await LightControl.shared.apply(targets, force: true)
        reloadWidgets()
        if !errors.isEmpty {
            let details = targets.compactMap { item -> String? in
                guard let error = errors[item.0.id] else { return nil }
                return "\(item.0.name): \(error.localizedDescription)"
            }
            throw TuyaError(message: "Could not change \(details.joined(separator: "; ")).")
        }
    }

    static func setBrightness(_ id: String?, percent: Int) async throws {
        guard (1...100).contains(percent) else { throw TuyaError(message: "Brightness must be 1 to 100 percent.") }
        let selected = try targets(id, supports: \.canDim, capability: "brightness")
        let b = Double(percent) / 100
        try await applyChanges(selected.map { ($0, LightState(on: true, brightness: b)) })
    }

    static func setColour(_ id: String?, hue: Double, saturation: Double) async throws {
        let selected = try targets(id, supports: \.canColour, capability: "RGB colours")
        let h = hue.truncatingRemainder(dividingBy: 360)
        let s = min(1, max(0, saturation))
        try await applyChanges(selected.map { light in
            (light, LightState(on: true, hue: h, saturation: s))
        })
    }

    /// The existing UI's temperature scale approximates 2700 K (warm) to
    /// 6500 K (daylight). The device maps that to its actual Tuya DP range.
    static func setTemperature(_ id: String?, kelvin: Int) async throws {
        guard (2700...6500).contains(kelvin) else {
            throw TuyaError(message: "Choose a white temperature from 2700 to 6500 Kelvin.")
        }
        let normalized = Double(kelvin - 2700) / 3800
        let selected = try targets(id, supports: \.canTemp, capability: "adjustable white temperature")
        try await applyChanges(selected.map { ($0, LightState(on: true, temperature: normalized)) })
    }

    static func adjustTemperature(_ id: String?, warmer: Bool) async throws {
        // Read the latest cloud/LAN state so repeated voice commands step from
        // the current temperature rather than a stale cached slider position.
        await refresh()
        let selected = try targets(id, supports: \.canTemp, capability: "adjustable white temperature")
        try await applyChanges(selected.map { light in
            let prior = light.temperature ?? 0.5
            let next = min(1, max(0, prior + (warmer ? -0.15 : 0.15)))
            return (light, LightState(on: true, temperature: next))
        })
    }

    /// Pulls fresh state for widgets: local first, then one cloud call for everything else.
    static func refresh() async {
        var list = LightStore.load()
        var missing: [String] = []
        for i in list.indices where !list[i].hidden {
            if let st = await LightControl.shared.localStatus(list[i]) {
                list[i].info.status.merge(st) { _, n in n }
                list[i].info.online = true
                list[i].updated = .now
            } else {
                missing.append(list[i].id)
            }
        }
        if !missing.isEmpty, let token = TokenStore.load() {
            let client = await TuyaClientPool.shared.client(token: token)
            if let infos = try? await client.devices(ids: missing) {
                for info in infos {
                    if let i = list.firstIndex(where: { $0.id == info.id }) {
                        let key = list[i].info.localKey
                        list[i].info = info
                        if info.localKey == nil { list[i].info.localKey = key }
                        list[i].updated = .now
                    }
                }
            }
        }
        // Merge onto whatever changed meanwhile.
        var latest = LightStore.load()
        for l in list {
            if let i = latest.firstIndex(where: { $0.id == l.id }) {
                latest[i].info.status.merge(l.info.status) { _, n in n }
                latest[i].info.online = l.info.online
                latest[i].updated = l.updated
            }
        }
        LightStore.save(latest)
    }

    static func reloadWidgets() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        if #available(iOS 18.0, *) { ControlCenter.shared.reloadAllControls() }
        #endif
    }
}
