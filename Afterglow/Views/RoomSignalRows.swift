import SwiftUI

/// Room-level arrive/leave: the bridge compares the phone's Wi-Fi signal at the router with this threshold.
struct RoomSignalRows: View {
    @Binding var signal: Int?
    @State private var live: BridgeInfo.Presence?
    @State private var problem: String?
    @State private var misses = 0

    private var liveText: String {
        if let problem { return problem }
        guard let p = live else { return "Checking…" }
        if let e = p.error, !e.isEmpty { return e }
        guard let s = p.signal else { return "No reading yet" }
        var t = "\(s) dBm"
        if let ms = p.heardMs { t += ms <= 15000 ? " (now)" : " (\(ms / 1000) s ago)" }
        return t
    }

    private func read() async {
        guard BridgeConfig.stored.isSet else { problem = "Set up Keystone first"; return }
        do { live = try await BridgeAPI.info().presence; problem = nil; misses = 0 }
        catch {
            // The bridge can be busy for a moment (router or light polling); only complain if it keeps missing.
            misses += 1
            if misses >= 3 || live == nil { problem = misses >= 3 ? "Bridge not answering" : "Checking…" }
        }
    }

    var body: some View {
        if let s = signal {
            Stepper("Signal \(s) dBm or stronger", value: Binding(get: { s }, set: { signal = $0 }), in: -90 ... -30)
            LabeledContent("Router hears this phone at", value: liveText)
                .task {
                    while !Task.isCancelled {
                        await read()
                        try? await Task.sleep(for: .seconds(4))
                    }
                }
            Button {
                if let now = live?.signal { signal = max(-90, min(-30, now - 4)) }
            } label: {
                Label("Set from where I'm standing", systemImage: "scope")
            }
            .disabled(live?.signal == nil || (live?.heardMs ?? 0) > 15000)
            if let dark = live?.dark, let sun = live?.sun {
                LabeledContent("Sun at Home", value: "\(sun.formatted(.number.precision(.fractionLength(1))))°, \(dark ? "dark" : "light")")
            }
            Text("Stand just inside your room, wake the phone and tap Set. Lights come on when the router hears the phone that strongly twice in a row (about 10 to 20 seconds). Leaving runs after 5 minutes of a clearly weaker signal or no Wi-Fi. With the screen off the phone talks less, so it can lag; waking it updates right away. Walls make signal rough, so test the line from both sides.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
