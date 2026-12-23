import Combine
import Foundation

/// The message is written for the person or program who asked.
struct Refusal: Error, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
}

/// The sidebar's state. Between runs it keeps the tabs' names, the selection, the order and when each tab
/// was typed into; the rest is read from tmux. Use it from the main thread.
final class Model: ObservableObject {
    /// The tabs in the user's own order. Grouping sorts this list itself; the orders by input and output leave it alone.
    @Published private(set) var tabs: [Session] = [] { didSet { arrange(); save() } }
    @Published private(set) var shown: [Session] = []       // the tabs from top to bottom, as `order` has them
    @Published private(set) var selected: Session.ID? { didSet { look(from: oldValue); save() } }
    @Published private(set) var previews: [Session.ID: [String]] = [:]
    @Published private(set) var marks: [Session.ID: Mark] = [:]
    @Published private(set) var pins: [Session.ID: String] = [:]    // the line each tab shows under its name
    @Published private(set) var printed: [Session.ID: Int] = [:]    // when each tab last printed, in seconds since 1970
    @Published private(set) var tmuxFound = true
    @Published private(set) var order: Order
    @Published private(set) var arranged: Order     // the order the user last chose over their own, which the switch turns on
    @Published private(set) var folded: Set<String>     // the groups shown as a list of names, without previews
    private(set) var sessions: [Session] = []       // every tmux session, as of the last answer
    /// When the user last typed into each tab here, in seconds since 1970. tmux has no such time: its own
    /// also moves when a client attaches, as tmt does at the first click on a tab.
    private(set) var typed: [Session.ID: Int] = [:]
    private var back: [Session.ID] = []     // the tabs sent to the back, the last one last
    private var began: [Session.ID: Int] = [:]          // the output each tab's run of printing began with, by its time

    /// Tabs are sorted into groups, by the rule in Groups.
    var grouping: Bool { order == .grouped }

    var selectedName: String? { tabs.first { $0.id == selected }?.name }
    var available: [Session] { sessions.filter { !isTab($0.id) } }
    /// The groups that two or more of those belong to. None while grouping is off: the sidebar shows no groups then.
    var availableGroups: [(name: String, count: Int)] {
        guard grouping else { return [] }
        let rule = groups
        let counts = Dictionary(grouping: available.compactMap { rule.group(of: $0.name) }) { $0 }.mapValues(\.count)
        return counts.filter { $1 > 1 }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    private let store: UserDefaults
    private var server: String?     // the tmux server the tabs' ids belong to; nil until tmux first answers
    private var version = 0         // counts changes, so that a background answer can tell it is stale
    private var busy = false
    private var activity = Activity()

    init(store: UserDefaults = Prefs.store) {
        self.store = store
        // tmt 0.0.1 stored only whether tabs were grouped.
        let order = Order(rawValue: store.string(forKey: Prefs.Key.order) ?? "") ?? (store.bool(forKey: Prefs.Key.grouping) ? .grouped : .flat)
        self.order = order
        arranged = Order(rawValue: store.string(forKey: Prefs.Key.arranged) ?? "") ?? .grouped
        folded = Set(store.stringArray(forKey: Prefs.Key.folded) ?? [])
    }

    private func isTab(_ id: Session.ID) -> Bool { tabs.contains { $0.id == id } }

    /// The store holds names, because ids do not outlive the tmux server.
    private func save() {
        version += 1
        guard server != nil else { return }     // nothing was restored yet, so there is nothing newer to store
        store.set(tabs.map(\.name), forKey: Prefs.Key.tabs)
        store.set(selectedName, forKey: Prefs.Key.selected)
        keepTyped()
    }

    /// Stores when each tab was typed into and which tabs were sent back, by name. It is apart from `save`,
    /// which also marks answers from tmux that are under way as stale: typing does not make them stale.
    private func keepTyped() {
        let times = Dictionary(uniqueKeysWithValues: tabs.compactMap { tab in typed[tab.id].map { (tab.name, $0) } })
        store.set(times, forKey: Prefs.Key.typed)
        store.set(back.compactMap { id in tabs.first { $0.id == id }?.name }, forKey: Prefs.Key.back)
    }

    // MARK: Groups

    /// The rule as Settings has it now.
    private var groups: Groups {
        Groups(pattern: store.string(forKey: Prefs.Key.groupBy), first: store.string(forKey: Prefs.Key.groupsFirst))
    }

    var clusters: [Cluster] { clusters(in: order) }

    /// The tabs in the given order, in groups when that order groups them. `tmt peek --sort` asks for an
    /// order that is not the sidebar's.
    func clusters(in order: Order) -> [Cluster] {
        let tabs = order == self.order ? shown : line(order, at: Model.clock())
        guard order == .grouped else { return tabs.map { Cluster(group: nil, tabs: [$0]) } }
        let groups = groups
        return tabs.reduce(into: []) { clusters, tab in
            let group = groups.group(of: tab.name)
            if group != nil, clusters.last?.group == group { clusters[clusters.count - 1].tabs.append(tab) }
            else { clusters.append(Cluster(group: group, tabs: [tab])) }
        }
    }

    /// While grouping is on the tabs themselves stay sorted, so that a group's tabs are next to each other.
    private func arrange(at time: Int = Model.clock()) {
        let shown = line(order, at: time)
        if grouping, shown != tabs { return tabs = shown }      // which arranges again
        if shown != self.shown { self.shown = shown }
    }

    private func line(_ order: Order, at time: Int) -> [Session] {
        switch order {
        case .flat: return tabs
        case .grouped: return groups.sorted(tabs)
        case .input:
            return Order.latest(tabs, shown: shown.map(\.id)) { id in back.firstIndex(of: id).map { (-1, -$0) } ?? (0, typed[id] ?? 0) }
        case .output:
            // A session that prints counts from where its run began, and is above those that are quiet.
            return Order.latest(tabs, shown: shown.map(\.id)) { id in
                guard let last = printed[id] else { return (0, 0) }
                return time - last < Order.calm ? (1, began[id] ?? last) : (0, last)
            }
        }
    }

    /// Leaving grouping keeps the order it gave the tabs. Leaving the other orders brings back the user's own.
    func arrange(by order: Order) {
        guard order != self.order else { return }
        self.order = order
        store.set(order.rawValue, forKey: Prefs.Key.order)
        if order != .flat {
            arranged = order
            store.set(order.rawValue, forKey: Prefs.Key.arranged)
        }
        arrange()
    }

    /// Switches between the user's own order and the arranged order they chose last.
    func toggleOrder() { arrange(by: order == .flat ? arranged : .flat) }

    func fold(_ group: String, _ on: Bool) {
        guard on != folded.contains(group) else { return }
        if on { folded.insert(group) } else { folded.remove(group) }
        store.set(folded.sorted(), forKey: Prefs.Key.folded)
    }

    /// Select the tab. Its group opens, so that a tab chosen by name or number shows its card.
    private func choose(_ tab: Session) {
        selected = tab.id
        if grouping, let group = groups.group(of: tab.name) { fold(group, false) }
    }

    // MARK: Activity

    static func clock() -> Int { Int(Date().timeIntervalSince1970) }

    /// The user looks elsewhere: the tab they left is seen up to now, and the one they reached loses its mark at once.
    private func look(from old: Session.ID?) {
        guard old != selected else { return }
        if let old { activity.left(old, at: Self.clock()) }
        if let selected, marks[selected] != nil { marks[selected] = nil }
    }

    /// The user typed into the tab's terminal, pasted or dropped something there.
    func input(in id: Session.ID, at time: Int = Model.clock()) {
        guard isTab(id), typed[id] != time || back.contains(id) else { return }
        typed[id] = time
        back.removeAll { $0 == id }
        keepTyped()
        if order == .input { arrange(at: time) }
    }

    /// Moves the tab below every other while tabs are ordered by input. It stays there until the user
    /// types into it again, and a tab sent back later goes below it.
    func sendToBack(_ name: String) throws(Refusal) {
        let tab = tabs[try index(of: name)]
        guard order == .input else { throw Refusal("A tab goes to the back only while tabs are sorted by their latest input.") }
        back = back.filter { $0 != tab.id } + [tab.id]
        keepTyped()
        arrange()
    }

    /// The rows a tab's card shows: the last of its screen, without their indentation.
    func rows(of id: Session.ID) -> [String] {
        (previews[id] ?? []).suffix(Prefs.previewRows).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// A span of time in its largest unit: "4m".
    static func age(_ seconds: Int) -> String {
        switch seconds {
        case ..<60: "\(max(seconds, 0))s"
        case ..<3600: "\(seconds / 60)m"
        case ..<86400: "\(seconds / 3600)h"
        default: "\(seconds / 86400)d"
        }
    }

    // MARK: Reading tmux

    /// The once-a-second tick: asks tmux in the background.
    func refresh() {
        guard !busy else { return }
        busy = true
        let ids = tabs.map(\.id), rows = Prefs.keptRows, hidden = Prefs.hiddenLines, pinned = Prefs.pinnedLine, asked = version
        DispatchQueue.global(qos: .utility).async {
            let now = Tmux.snapshot(screensOf: ids, rows: rows, hiding: hidden, pinning: pinned)
            DispatchQueue.main.async {
                self.busy = false
                // The model moved on while tmux was asked, so the answer is stale; the next tick asks again.
                if self.version == asked { self.apply(now) }
            }
        }
    }

    /// Ask tmux and wait for the answer, for callers that need the model to be current right now.
    func sync() { apply(Tmux.snapshot(screensOf: tabs.map(\.id), rows: Prefs.keptRows, hiding: Prefs.hiddenLines, pinning: Prefs.pinnedLine)) }

    /// nil means tmux could not be asked.
    func apply(_ now: Snapshot?, at time: Int = Model.clock()) {
        version += 1
        if tmuxFound != (now != nil) { tmuxFound = now != nil }
        guard let now else { return }
        sessions = now.sessions

        // Session ids belong to one tmux server. On the first answer, and when another server replaced it, the
        // tabs are found by their stored names. No server at all is no replacement: tmt's first session starts one.
        let foreign = server.map { !$0.isEmpty && $0 != now.server } ?? true
        server = now.server
        if foreign {
            let names = store.stringArray(forKey: Prefs.Key.tabs) ?? [], selectedName = store.string(forKey: Prefs.Key.selected)
            let times = store.object(forKey: Prefs.Key.typed) as? [String: Int] ?? [:], behind = store.stringArray(forKey: Prefs.Key.back) ?? []
            let restored = names.compactMap { name in sessions.first { $0.name == name } }
            typed = Dictionary(uniqueKeysWithValues: restored.compactMap { tab in times[tab.name].map { (tab.id, $0) } })
            back = behind.compactMap { name in restored.first { $0.name == name }?.id }
            tabs = restored     // which arranges and stores them, with the times already in place
            selected = tabs.first { $0.name == selectedName }?.id
            return
        }

        // A session that ended loses its tab; one that was renamed keeps it under the new name.
        let current = tabs.compactMap { tab in sessions.first { $0.id == tab.id } }
        if current != tabs { tabs = current }
        if let selected, !isTab(selected) { self.selected = nil }
        let previews = self.previews.merging(now.screens) { $1 }.filter { id, _ in isTab(id) }
        if previews != self.previews { self.previews = previews }
        // A screen that was read says whether it has a pin; one that was not keeps the pin it had.
        let pins = self.pins.filter { id, _ in isTab(id) && now.screens[id] == nil }.merging(now.pins) { $1 }
        if pins != self.pins { self.pins = pins }
        let printed = now.activity.filter { id, _ in isTab(id) }
        began = Dictionary(uniqueKeysWithValues: printed.map { id, last in
            (id, self.printed[id].map { last - $0 < Order.calm } == true ? began[id] ?? last : last)
        })
        if printed != self.printed { self.printed = printed }
        typed = typed.filter { id, _ in isTab(id) }
        back = back.filter(isTab)
        let marks = activity.marks(of: tabs, selected: selected, printed: now.activity, at: time)
        if marks != self.marks { self.marks = marks }
        arrange(at: time)       // the rule may have changed in Settings, and the times have
    }

    // MARK: Operations
    // Sessions are named, not numbered, because a name is what a person or a script has in hand.

    /// Makes the session a tab without selecting it. `create` allows creating the tmux session when there is none.
    @discardableResult
    func add(_ name: String, create: Bool = false) throws(Refusal) -> Session {
        if let tab = tabs.first(where: { $0.name == name }) { return tab }
        sync()      // the session may be younger than the last tick
        var session = sessions.first { $0.name == name }
        if session == nil, create {
            if name.trimmingCharacters(in: .whitespaces).isEmpty { throw Refusal("Enter a name.") }
            session = Tmux.create(name, in: Prefs.sessionDir)
            if session == nil { throw Refusal("tmux could not create “\(name)”.") }
        }
        guard let session else { throw Refusal("There is no tmux session named “\(name)”.") }
        tabs.append(session)
        return session
    }

    func open(_ name: String) throws(Refusal) { choose(try add(name)) }

    /// An existing name is refused, never reused. Without `directory` the session starts where Settings says.
    func new(_ name: String, in directory: String? = nil) throws(Refusal) {
        let name = try unused(name)
        let typed = (directory ?? "").trimmingCharacters(in: .whitespaces)
        let path = typed.isEmpty ? Prefs.sessionDir : (typed as NSString).expandingTildeInPath
        var folder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &folder), folder.boolValue else {
            throw Refusal("There is no folder at \(typed).")
        }
        guard let session = Tmux.create(name, in: path) else { throw Refusal("tmux could not create “\(name)”.") }
        if !typed.isEmpty { store.set(path, forKey: Prefs.Key.lastDir) }
        tabs.append(session)
        choose(session)
    }

    func select(_ name: String) throws(Refusal) { choose(tabs[try index(of: name)]) }

    /// The tmux sessions keep running.
    func clear() {
        selected = nil
        tabs = []
    }

    /// The selected tab's terminal went away (the user detached); the tab itself stays.
    func deselect() { selected = nil }

    /// The tmux session keeps running.
    func remove(_ name: String) throws(Refusal) {
        let index = try index(of: name)
        let tab = tabs.remove(at: index)
        if selected == tab.id { selected = nil }
    }

    /// Their tmux sessions keep running, and "+" brings them back.
    func remove(group: String) throws(Refusal) {
        let rule = groups
        let kept = tabs.filter { rule.group(of: $0.name) != group }
        guard kept.count < tabs.count else { throw Refusal("There is no group “\(group)” in the sidebar.") }
        if let selected, !kept.contains(where: { $0.id == selected }) { self.selected = nil }
        tabs = kept
    }

    /// Shows the group's sessions that are not tabs yet, and selects the first of them.
    func open(group: String) throws(Refusal) {
        sync()      // sessions may have come or gone since the last tick
        let rule = groups
        let found = available.filter { rule.group(of: $0.name) == group }
        guard let first = found.first else { throw Refusal("tmux has no session of the group “\(group)” outside the sidebar.") }
        tabs.append(contentsOf: found)
        choose(first)
    }

    /// `position` counts from 0.
    func move(_ name: String, to position: Int) throws(Refusal) {
        let from = try index(of: name)
        if let fixed = order.fixed { throw Refusal(fixed) }
        guard tabs.indices.contains(position) else { throw Refusal("There is no tab at position \(position).") }
        var order = tabs
        order.insert(order.remove(at: from), at: position)
        tabs = order
    }

    func rename(_ name: String, to new: String) throws(Refusal) {
        let tab = tabs[try index(of: name)]
        guard new.trimmingCharacters(in: .whitespaces) != name else { return }
        let new = try unused(new)
        guard Tmux.rename(tab.id, to: new) else { throw Refusal("tmux could not rename “\(name)”.") }
        sync()      // take the name as tmux has it, which may not be letter for letter what was asked
    }

    /// End the tmux session and everything running in it.
    func kill(_ name: String) throws(Refusal) {
        guard Tmux.kill(tabs[try index(of: name)].id) else { throw Refusal("tmux could not kill “\(name)”.") }
        try remove(name)
    }

    private func index(of name: String) throws(Refusal) -> Int {
        guard let index = tabs.firstIndex(where: { $0.name == name }) else { throw Refusal("There is no tab named “\(name)”.") }
        return index
    }

    private func unused(_ name: String) throws(Refusal) -> String {
        let name = name.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { throw Refusal("Enter a name.") }
        sync()      // the name may have been taken since the last tick
        if sessions.contains(where: { $0.name == name }) { throw Refusal("A session named “\(name)” already exists.") }
        return name
    }
}
