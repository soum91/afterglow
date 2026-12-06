import UIKit
import SwiftUI

/// UIKit is responsible for iOS app-icon quick actions, not SwiftUI
/// contextMenu or the App Shortcuts provider.
@MainActor
enum HomeScreenActions {
    static let allOn = "com.soum91.afterglow.lights.on"
    static let allOff = "com.soum91.afterglow.lights.off"
    static let mainOn = "com.soum91.afterglow.main.on"
    static let mainOff = "com.soum91.afterglow.main.off"
    private static let lightIDKey = "lightID"

    /// Only generate targeted quick actions for a stable, persisted light ID.
    /// Never put a light's local key, credentials, or personal device name
    /// into an iOS shortcut's title or userInfo.
    static func refresh() {
        // UIApplication.shortcutItems replaces the dynamic list. Never write
        // [] here: that erased the power actions when the device list was
        // empty or temporarily unavailable during first launch.
        var items: [UIApplicationShortcutItem] = [
            UIApplicationShortcutItem(
                type: allOn, localizedTitle: "Turn on lights",
                localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(systemImageName: "lightbulb.fill"),
                userInfo: nil
            ),
            UIApplicationShortcutItem(
                type: allOff, localizedTitle: "Turn off lights",
                localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(systemImageName: "lightbulb.slash"),
                userInfo: nil
            )
        ]
        if let light = LightStore.visible()
            .filter({ $0.powerCode != nil && $0.belongsToAllLights })
            .sorted(by: { a, b in
                let aCeiling = a.name.localizedCaseInsensitiveContains("ceiling")
                let bCeiling = b.name.localizedCaseInsensitiveContains("ceiling")
                if aCeiling != bCeiling { return aCeiling }
                if a.order != b.order { return a.order < b.order }
                return a.id < b.id
            }).first {
            let info: [String: NSSecureCoding] = [lightIDKey: light.id as NSString]
            items.append(UIApplicationShortcutItem(
                type: mainOn, localizedTitle: "Main light on",
                localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(systemImageName: "lightbulb.fill"),
                userInfo: info
            ))
            items.append(UIApplicationShortcutItem(
                type: mainOff, localizedTitle: "Main light off",
                localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(systemImageName: "lightbulb.slash"),
                userInfo: info
            ))
        }
        // iOS displays at most four app-icon actions. These are all real
        // SpringBoard shortcut items, NOT SwiftUI tile context menus.
        UIApplication.shared.shortcutItems = items
    }

    @discardableResult
    static func handle(_ item: UIApplicationShortcutItem) async -> Bool {
        let on: Bool
        let ids: [String]?
        switch item.type {
        case allOn:
            on = true
            ids = nil
        case allOff:
            on = false
            ids = nil
        case mainOn, mainOff:
            on = item.type == mainOn
            guard let id = item.userInfo?[lightIDKey] as? String,
                  LightStore.load().contains(where: {
                    $0.id == id && !$0.hidden && $0.powerCode != nil && $0.belongsToAllLights
                  }) else {
                AppStore.shared.show("Main light changed. Open Afterglow to refresh the app icon actions.")
                refresh()
                return false
            }
            ids = [id]
        default:
            return false
        }

        do {
            // Reuse the same live LAN-first/cloud-fallback command path used
            // by the main dashboard, widgets and Siri, with no second driver.
            let failed = try await Lights.set(ids, on: on)
            AppStore.shared.lights = LightStore.load()
            if failed.isEmpty {
                // Tuya accepting the command does not prove the physical light
                // switched; do not emit a success haptic prematurely.
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                AppStore.shared.show("Sent lights \(on ? "on" : "off").")
                return true
            }
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            AppStore.shared.show("Lights not switched: \(failed.joined(separator: ", ")).")
            return false
        } catch {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            AppStore.shared.show("Light command failed: \(error.localizedDescription)")
            return false
        }
    }
}

/// SwiftUI's scene lifecycle still owns the visible window. Register this
/// scene delegate through UIApplicationDelegateAdaptor, as supported by Apple.
final class AfterglowAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        if connectingSceneSession.role == .windowApplication {
            config.delegateClass = AfterglowSceneDelegate.self
        }
        return config
    }
}

final class AfterglowSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(
        _ scene: UIScene, willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        // A quick action that launches a stopped app arrives here, not via
        // windowScene(_:performActionFor:completionHandler:).
        guard let item = connectionOptions.shortcutItem else { return }
        Task { @MainActor in _ = await HomeScreenActions.handle(item) }
    }

    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        // Handles quick actions while the scene already exists.
        Task { @MainActor in
            completionHandler(await HomeScreenActions.handle(shortcutItem))
        }
    }
}
