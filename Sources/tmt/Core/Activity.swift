import Foundation

enum Mark { case working, unread }

/// Gives tabs their marks. A tab that printed after the user last saw it is "working" while the output
/// is recent and "unread" once it has gone quiet. The tab on screen never has one.
struct Activity {
    /// `settle`: seconds after a tab was added or left in which output is its shell starting or a redraw, not news.
    /// `fresh`: output younger than this many seconds counts as printing now.
    static let settle = 2, fresh = 3

    private var seen: [Session.ID: Int] = [:]

    /// The user stopped looking at the tab, so they have seen what it printed up to now.
    mutating func left(_ id: Session.ID, at time: Int) { seen[id] = time + Self.settle }

    mutating func marks(of tabs: [Session], selected: Session.ID?, printed: [Session.ID: Int], at time: Int) -> [Session.ID: Mark] {
        var marks: [Session.ID: Mark] = [:]
        seen = seen.filter { id, _ in tabs.contains { $0.id == id } }
        for tab in tabs {
            // A tab met for the first time counts as seen: what it printed before is not news.
            let seen = seen[tab.id] ?? time + Self.settle
            self.seen[tab.id] = seen
            guard tab.id != selected, let last = printed[tab.id], last > seen else { continue }
            marks[tab.id] = time - last < Self.fresh ? .working : .unread
        }
        return marks
    }
}
