import Foundation

/// An empty setting means "decide for me". Read them with `defaults read one.mich.tmt`.
enum Prefs {
    enum Key {
        static let tmuxPath = "tmuxPath", sessionDir = "sessionDir", previewRows = "previewRows"
        static let tabs = "tabs", selected = "selected", typed = "typed", back = "back", sidebarWidth = "sidebarWidth", awake = "awake"
        static let order = "order", arranged = "arranged", grouping = "grouping", groupBy = "groupBy", groupsFirst = "groupsFirst", folded = "folded"
        static let lastDir = "lastDir", hideLines = "hideLines", pinLine = "pinLine"
    }

    static let store = Profile.store

    /// In Ghostty's syntax; read after the user's Ghostty config.
    static let configPath = NSHomeDirectory() + "/.config/tmt/config"

    static var tmuxPath: String? { path(Key.tmuxPath) }
    static var sessionDir: String { path(Key.sessionDir) ?? NSHomeDirectory() }
    /// Where the last session made with the New Session dialog was started.
    static var offeredDir: String { path(Key.lastDir) ?? sessionDir }
    static let defaultRows = 4, rowRange = 1...12
    static var previewRows: Int { rows(store.integer(forKey: Key.previewRows)) }
    /// Nothing stored is the default; anything else is kept in range.
    static func rows(_ stored: Int) -> Int {
        stored == 0 ? defaultRows : min(max(stored, rowRange.lowerBound), rowRange.upperBound)
    }

    /// Enough rows for a card, and for the panel that shows more.
    static let peekRows = 16
    static var keptRows: Int { max(previewRows, peekRows) }

    static var sidebarWidth: Double {
        get {
            let width = store.double(forKey: Key.sidebarWidth)
            return width == 0 ? 232 : min(max(width, 160), 420)
        }
        set { store.set(newValue, forKey: Key.sidebarWidth) }
    }

    /// Lines drawn only to separate, like "─────", and the line under Claude Code's prompt, which names its
    /// mode ("⏵⏵ auto mode on") or offers "? for shortcuts".
    static let defaultHidden = #"^[\s\-─━═_=~]+$|^[⏵⏸]+ |^\? for shortcuts"#
    static var hiddenLines: String {
        let pattern = text(Key.hideLines)
        return pattern.isEmpty ? defaultHidden : pattern
    }

    /// A screen row that matches is shown under the tab's name and not among its rows. Empty pins nothing.
    static var pinnedLine: String { text(Key.pinLine) }

    private static func path(_ key: String) -> String? {
        let text = text(key)
        return text.isEmpty ? nil : (text as NSString).expandingTildeInPath
    }

    private static func text(_ key: String) -> String { (store.string(forKey: key) ?? "").trimmingCharacters(in: .whitespaces) }
}
