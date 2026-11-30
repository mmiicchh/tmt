import Foundation

enum Commands {
    static let all: [any Command<Model>.Type] = [State.self, Describe.self, Clear.self]

    /// Each entry has the fields a `session` request takes, so that it can be sent back as one.
    struct State: Command {
        static let op = "state"
        func run(on model: Model) {}
        func report(on model: Model) -> [String: Any] {
            let sessions = model.tabs.map { tab in
                var entry: [String: Any] = ["name": tab.name]
                if tab.id == model.selected { entry["selected"] = true }
                if let mark = model.marks[tab.id] { entry[mark == .working ? "working" : "unread"] = true }
                return entry
            }
            return ["protocol": Control.version, "sessions": sessions]
        }
    }

    /// Says how one session should be, and tmt makes it so. Asking twice changes nothing the second time.
    struct Describe: Command {
        static let op = "session"
        let name: String
        let newName: String?, selected: Bool?
        let create: Bool?, remove: Bool?
        enum CodingKeys: String, CodingKey { case name, newName = "new_name", selected, create, remove }

        func run(on model: Model) throws {
            if remove == true {
                guard newName == nil, selected == nil, create == nil else { throw Refusal("“remove” goes with “name” only.") }
                if model.tabs.contains(where: { $0.name == name }) { try model.remove(name) }
                return
            }
            let tab = try model.add(name, create: create == true)
            if let newName { try model.rename(tab.name, to: newName) }
            // tmux may have adjusted a name it was given, so find the tab as it is called now.
            guard let name = model.tabs.first(where: { $0.id == tab.id })?.name else { return }
            if selected == true { try model.select(name) }
            if selected == false, model.selectedName == name { model.deselect() }
        }
    }

    struct Clear: Command {
        static let op = "clear"
        func run(on model: Model) { model.clear() }
    }
}
