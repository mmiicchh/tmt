import Foundation
import Testing
@testable import tmt

/// How the model follows tmux, fed with made-up snapshots. No tmux is run here.
final class ModelTests {
    private let store = ScratchStore()

    private func snapshot(server: String = "1", _ sessions: [(String, String)]) -> Snapshot {
        Snapshot(server: server, sessions: sessions.map { Session(id: $0.0, name: $0.1) })
    }

    /// A model whose last run left these tabs, with tmux reporting these sessions.
    private func model(saved: [String], selected: String? = nil, tmux: [(String, String)]) -> Model {
        store.set(saved, forKey: Prefs.Key.tabs)
        store.set(selected, forKey: Prefs.Key.selected)
        let model = Model(store: store)
        model.apply(snapshot(tmux))
        return model
    }

    @Test func restoresLastRunsTabsInOrderAndDropsEndedOnes() {
        let model = model(saved: ["b", "gone", "a"], selected: "a", tmux: [("$0", "a"), ("$1", "b"), ("$2", "c")])
        #expect(model.tabs.map(\.name) == ["b", "a"])
        #expect(model.selected == "$0")
        #expect(store.stringArray(forKey: Prefs.Key.tabs) == ["b", "a"])
    }

    @Test func keepsTheSavedTabsWhileTmuxCannotBeAsked() {
        store.set(["a"], forKey: Prefs.Key.tabs)
        let model = Model(store: store)
        model.apply(nil)
        #expect(!model.tmuxFound)
        #expect(store.stringArray(forKey: Prefs.Key.tabs) == ["a"])
        model.apply(snapshot([("$0", "a")]))
        #expect(model.tmuxFound)
        #expect(model.tabs.map(\.name) == ["a"])
    }

    @Test func followsARenameMadeInTmux() {
        let model = model(saved: ["a", "b"], selected: "a", tmux: [("$0", "a"), ("$1", "b")])
        model.apply(snapshot([("$0", "renamed"), ("$1", "b")]))
        #expect(model.tabs.map(\.name) == ["renamed", "b"])
        #expect(model.selected == "$0")
        #expect(store.string(forKey: Prefs.Key.selected) == "renamed")
    }

    @Test func dropsATabWhoseSessionEnded() {
        let model = model(saved: ["a", "b"], selected: "a", tmux: [("$0", "a"), ("$1", "b")])
        model.apply(Snapshot(server: "1", sessions: [Session(id: "$1", name: "b")], screens: ["$1": ["hi"]]))
        #expect(model.tabs.map(\.name) == ["b"])
        #expect(model.selected == nil)
        #expect(model.previews == ["$1": ["hi"]])
    }

    @Test func findsTabsByNameAgainAfterTmuxRestarts() {
        let model = model(saved: ["a", "b"], selected: "b", tmux: [("$0", "a"), ("$1", "b")])
        // The new server gave a's old id to another session.
        model.apply(snapshot(server: "2", [("$0", "other"), ("$1", "a")]))
        #expect(model.tabs == [Session(id: "$1", name: "a")])
        #expect(model.selected == nil)
    }

    @Test func movesSelectsAndRemoves() throws {
        let model = model(saved: ["a", "b", "c"], tmux: [("$0", "a"), ("$1", "b"), ("$2", "c")])
        try model.move("c", to: 0)
        #expect(model.tabs.map(\.name) == ["c", "a", "b"])
        try model.move("c", to: 2)
        #expect(model.tabs.map(\.name) == ["a", "b", "c"])
        try model.select("b")
        #expect(model.selected == "$1")
        try model.remove("b")
        #expect(model.tabs.map(\.name) == ["a", "c"])
        #expect(model.selected == nil)
        #expect(store.stringArray(forKey: Prefs.Key.tabs) == ["a", "c"])
    }

    @Test func refusesWhatItCannotDo() {
        let model = model(saved: ["a"], tmux: [("$0", "a")])
        #expect(throws: Refusal("There is no tab named “x”.")) { try model.select("x") }
        #expect(throws: Refusal("There is no tab at position 1.")) { try model.move("a", to: 1) }
        #expect(throws: Refusal("Enter a name.")) { try model.new("  ") }
        #expect(model.tabs.map(\.name) == ["a"])
    }

    // MARK: Activity

    /// tmux reporting that a and b last printed at these times, asked at `time`.
    private func printed(_ a: Int, _ b: Int, at time: Int, on model: Model) {
        model.apply(Snapshot(server: "1", sessions: model.tabs, activity: ["$0": a, "$1": b]), at: time)
    }

    @Test func lookingAtATabClearsItsMark() throws {
        let model = model(saved: ["a", "b"], selected: "a", tmux: [("$0", "a"), ("$1", "b")])
        let start = Model.clock() - 100     // in the past, because leaving a tab reads the real clock
        printed(start, start, at: start, on: model)
        printed(start, start + 10, at: start + 30, on: model)
        try model.select("b")
        #expect(model.marks.isEmpty)
        // Leaving a redraws nothing worth a mark, and what b printed has been seen.
        printed(start + 1, start + 10, at: start + 31, on: model)
        try model.select("a")
        printed(start + 1, start + 10, at: start + 40, on: model)
        #expect(model.marks.isEmpty)
        printed(start + 1, start + 200, at: start + 201, on: model)
        #expect(model.marks == ["$1": .working])
    }
}
