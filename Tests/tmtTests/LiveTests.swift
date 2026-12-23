import Foundation
import Testing
@testable import tmt

/// The operations that change tmux, run against a tmux server of the tests' own.
@Suite(.serialized) final class LiveTests {
    private let store = ScratchStore()
    private let model: Model

    init() {
        Tmux.server = "tmt-tests"
        _ = Tmux.run(["kill-server"])
        model = Model(store: store)
        model.sync()
    }
    deinit {
        _ = Tmux.run(["kill-server"])
    }

    @Test func aNewSessionStartsInTheFolderGiven() throws {
        let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
        try model.new("here", in: folder)
        let started = Tmux.run(["display-message", "-p", "-t", "here:", "#{pane_current_path}"])?.out ?? ""
        #expect(started.hasSuffix(folder + "\n"))      // tmux says /private/var where macOS says /var
        #expect(store.string(forKey: Prefs.Key.lastDir) == folder)
        #expect(throws: Refusal("There is no folder at /no/such/folder.")) { try self.model.new("there", in: "/no/such/folder") }
        #expect(model.tabs.map(\.name) == ["here"])
    }

    @Test func createsOpensRenamesAndKills() throws {
        try model.new("one")
        try model.new("two")
        #expect(model.tabs.map(\.name) == ["one", "two"])
        #expect(model.selected == model.tabs[1].id)
        #expect(throws: Refusal("A session named “one” already exists.")) { try self.model.new("one") }

        try model.rename("one", to: "uno")
        #expect(model.tabs.map(\.name) == ["uno", "two"])
        #expect(throws: Refusal("A session named “two” already exists.")) { try self.model.rename("uno", to: "two") }

        try model.remove("two")
        #expect(model.available.map(\.name) == ["two"])
        try model.open("two")
        #expect(model.tabs.map(\.name) == ["uno", "two"])
        #expect(throws: Refusal("There is no tmux session named “nope”.")) { try self.model.open("nope") }

        try model.kill("uno")
        #expect(model.tabs.map(\.name) == ["two"])
        #expect(Tmux.snapshot()?.sessions.map(\.name) == ["two"])
    }

    @Test func aTmuxThatCannotBeAskedIsNotAnEmptyOne() throws {
        try model.new("kept")
        #expect(Tmux.snapshot() != nil)
        UserDefaults.standard.set("/usr/bin", forKey: Prefs.Key.tmuxPath)      // a folder, as while a path is being typed
        defer { UserDefaults.standard.removeObject(forKey: Prefs.Key.tmuxPath) }
        #expect(Tmux.snapshot() == nil)
        model.sync()
        #expect(!model.tmuxFound)
        #expect(model.tabs.map(\.name) == ["kept"])
    }

    @Test func readsAScreenWithoutAttaching() throws {
        try model.new("screen")
        let id = model.tabs[0].id
        _ = Tmux.run(["send-keys", "-t", id, "-l", "tmt-was-here"])
        var rows: [String] = []
        for _ in 0..<50 where !rows.contains(where: { $0.contains("tmt-was-here") }) {     // the terminal echoes after a moment
            Thread.sleep(forTimeInterval: 0.1)
            model.sync()
            rows = model.previews[id] ?? []
        }
        #expect(rows.contains { $0.contains("tmt-was-here") })
    }

    private func ask(_ control: Control, _ request: String) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(control.answer(request).utf8)) as? [String: Any])
    }

    /// The sidebar as `state` reports it, with * on the selected session: ["a", "b*"].
    private func sessions(_ control: Control) throws -> [String] {
        let sessions = try #require(try ask(control, #"{"op":"state"}"#)["sessions"] as? [[String: Any]])
        return sessions.map { ($0["name"] as! String) + ($0["selected"] as? Bool == true ? "*" : "") }
    }

    @Test func aSessionRequestMakesTheSessionAsDescribed() throws {
        let control = Control(model: model)
        _ = Tmux.run(["new-session", "-d", "-s", "elsewhere"])

        let done = try ask(control, #"{"op":"session","name":"a","create":true,"selected":true}"#)
        #expect(done.keys.sorted() == ["ok"] && done["ok"] as? Bool == true)       // a command only says it was done
        let state = try ask(control, #"{"op":"state"}"#)
        #expect(state.keys.sorted() == ["ok", "protocol", "sessions"] && state["protocol"] as? Int == 1)
        #expect(try sessions(control) == ["a*"])

        // Naming a session makes it a tab, but does not select it. Saying so twice changes nothing.
        _ = try ask(control, #"{"op":"session","name":"elsewhere"}"#)
        _ = try ask(control, #"{"op":"session","name":"elsewhere"}"#)
        #expect(try sessions(control) == ["a*", "elsewhere"])

        _ = try ask(control, #"{"op":"session","name":"elsewhere","new_name":"here","selected":true}"#)
        #expect(try sessions(control) == ["a", "here*"])
        _ = try ask(control, #"{"op":"session","name":"here","selected":false}"#)
        #expect(try sessions(control) == ["a", "here"])

        _ = try ask(control, #"{"op":"session","name":"here","remove":true}"#)
        #expect(try sessions(control) == ["a"])
        #expect(try ask(control, #"{"op":"session","name":"here","remove":true}"#)["ok"] as? Bool == true)     // already so

        _ = try ask(control, #"{"op":"clear"}"#)
        #expect(try sessions(control) == [])
        #expect(Tmux.snapshot()?.sessions.map(\.name).sorted() == ["a", "here"])
    }

    @Test func peekReportsEachTabsRowsAndTimesInTheOrderThatSortChose() throws {
        let control = Control(model: model)
        _ = try ask(control, #"{"op":"session","name":"notes","create":true}"#)
        _ = try ask(control, #"{"op":"session","name":"WEB-0","create":true}"#)
        let peek = try ask(control, #"{"op":"peek"}"#)
        #expect(peek["order"] as? String == "flat")
        let sessions = try #require(peek["sessions"] as? [[String: Any]])
        #expect(sessions.map { $0["name"] as? String } == ["notes", "WEB-0"])
        #expect(sessions.allSatisfy { $0["printed"] is Int && $0["typed"] == nil && $0["rows"] is [String] && $0["group"] == nil })

        // Another order for one answer, which leaves the sidebar's alone.
        let once = try #require(try ask(control, #"{"op":"peek","sort":"grouped"}"#)["sessions"] as? [[String: Any]])
        #expect(once.map { $0["group"] as? String } == ["WEB", nil] && model.order == .flat)
        #expect(try ask(control, #"{"op":"peek","sort":"newest"}"#)["error"] as? String == "“sort” is one of flat, grouped, input, output.")
        #expect(try ask(control, #"{"op":"sort","by":"grouped"}"#)["ok"] as? Bool == true)
        #expect(model.order == .grouped)
        let grouped = try #require(try ask(control, #"{"op":"peek"}"#)["sessions"] as? [[String: Any]])
        #expect(grouped.map { $0["name"] as? String } == ["WEB-0", "notes"])
        #expect(grouped.map { $0["group"] as? String } == ["WEB", nil])
        #expect(try ask(control, #"{"op":"sort","by":"newest"}"#)["error"] as? String == "“by” is one of flat, grouped, input, output.")
    }

    @Test func aRequestTmtCannotCarryOutSaysWhy() throws {
        struct Fail: Command {
            static let op = "fail"
            func run(on reason: String) throws { throw Refusal(reason) }
        }
        var control = Control(model: model)
        control.add([Fail.self], on: "No.")
        func error(_ request: String) throws -> String? { try ask(control, request)["error"] as? String }

        #expect(try error(#"{"op":"session","name":"x"}"#) == "There is no tmux session named “x”.")
        #expect(try error(#"{"op":"session"}"#) == "“session” needs “name”.")
        #expect(try error(#"{"op":"session","name":7}"#) == "“session” needs “name”, a string.")
        #expect(try error(#"{"op":"session","name":"x","new_name":7}"#) == "“session” needs “new_name”, a string.")
        #expect(try error(#"{"op":"session","name":"x","remove":true,"selected":true}"#) == "“remove” goes with “name” only.")
        #expect(try error(#"{"op":"fly"}"#) == "There is no operation “fly”.")
        #expect(try error(#"{"op":"fail"}"#) == "No.")
        #expect(try error(#"{"name":"x"}"#) == "A request needs an “op”.")
        #expect(try error("hello") == "Send one JSON object per line, with an “op”, or a list of them.")
    }

    @Test func aListIsAnsweredRequestByRequestAndStopsAtARefusal() throws {
        let control = Control(model: model)
        func askAll(_ requests: String) throws -> [[String: Any]] {
            try #require(JSONSerialization.jsonObject(with: Data(control.answer(requests).utf8)) as? [[String: Any]])
        }

        // The last request asks for the state, so one line changes the sidebar and reads it.
        var answers = try askAll(#"[{"op":"session","name":"a","create":true},{"op":"session","name":"b","create":true,"selected":true},{"op":"state"}]"#)
        #expect(answers.map { $0["ok"] as? Bool } == [true, true, true])
        #expect(answers[0].keys.sorted() == ["ok"])
        #expect((answers[2]["sessions"] as? [[String: Any]])?.count == 2)

        // The same layout in another order: empty the sidebar, then name the sessions again.
        _ = try askAll(#"[{"op":"clear"},{"op":"session","name":"b"},{"op":"session","name":"a","selected":true}]"#)
        #expect(try sessions(control) == ["b", "a*"])

        // What was done before a refusal stays done; what comes after it is not tried.
        answers = try askAll(#"[{"op":"clear"},{"op":"session","name":"nope"},{"op":"session","name":"a"},{"op":"state"}]"#)
        #expect(answers.map { $0["ok"] as? Bool } == [true, false, false, false])
        #expect(answers.map { $0["error"] as? String } == [nil, "There is no tmux session named “nope”.", "skipped", "skipped"])
        #expect(try sessions(control) == [])
        #expect(try askAll("[]").isEmpty)
    }

    @Test func aGroupComesBackWhole() throws {
        for name in ["WEB-0", "WEB-1", "notes"] { try model.new(name) }
        try model.remove(group: "WEB")
        #expect(model.tabs.map(\.name) == ["notes"])
        try model.open(group: "WEB")
        #expect(model.tabs.map(\.name) == ["notes", "WEB-0", "WEB-1"])
        #expect(model.selectedName == "WEB-0")
        #expect(throws: Refusal("tmux has no session of the group “WEB” outside the sidebar.")) { try self.model.open(group: "WEB") }
    }
}
