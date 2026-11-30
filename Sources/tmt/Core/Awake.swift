import Foundation

/// Like `caffeinate`: the display may still sleep, and so does a Mac whose lid is closed. macOS drops
/// the request when tmt ends.
enum Awake {
    private static var request: NSObjectProtocol?

    static var on: Bool {
        get { request != nil }
        set {
            guard newValue != on else { return }
            if let request { ProcessInfo.processInfo.endActivity(request) }
            request = newValue ? ProcessInfo.processInfo.beginActivity(options: .idleSystemSleepDisabled, reason: "Keep Mac Awake is on") : nil
            Prefs.store.set(newValue, forKey: Prefs.Key.awake)
        }
    }

    static func restore() { on = Prefs.store.bool(forKey: Prefs.Key.awake) }
}
