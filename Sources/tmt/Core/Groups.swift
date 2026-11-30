import Foundation

/// A session's group is what the pattern's first capture finds in its name: "WEB" in "WEB-2".
struct Groups {
    static let defaultPattern = "^([A-Z]+)-"

    private let pattern: Regex<AnyRegexOutput>?
    private let first: [String]

    /// As the user typed them in Settings: a regular expression, and the groups that go to the top, in order.
    init(pattern: String?, first: String?) {
        self.pattern = Self.compile(pattern ?? "")
        self.first = (first ?? "").split { ";, ".contains($0) }.map(String.init)
    }

    /// nil for a pattern that is not a regular expression. An empty one is the default.
    static func compile(_ pattern: String) -> Regex<AnyRegexOutput>? {
        let pattern = pattern.trimmingCharacters(in: .whitespaces)
        return try? Regex(pattern.isEmpty ? defaultPattern : pattern)
    }

    func group(of name: String) -> String? {
        guard let pattern, let match = try? pattern.firstMatch(in: name), match.output.count > 1,
              let found = match.output[1].substring, !found.isEmpty else { return nil }
        return String(found)
    }

    /// The groups named in `first` in that order, then the other groups by name, then the tabs without one.
    func sorted(_ tabs: [Session]) -> [Session] {
        func key(_ tab: Session) -> (Int, Int, String, String) {
            guard let group = group(of: tab.name) else { return (1, 0, "", tab.name) }
            return (0, first.firstIndex(of: group) ?? first.count, group, tab.name)
        }
        return tabs.sorted { key($0) < key($1) }
    }
}

/// A stretch of the sidebar: the tabs of one group, or a single tab that has none.
struct Cluster: Identifiable, Equatable {
    let group: String?
    var tabs: [Session]
    var id: String { group.map { "group " + $0 } ?? tabs[0].id }
}
