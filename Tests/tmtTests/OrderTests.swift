import Foundation
import Testing
@testable import tmt

/// The orders that follow what the sessions did last. No tmux is run here.
final class OrderTests {
    private let store = ScratchStore()
    private let sessions = ["a", "b", "c"].enumerated().map { Session(id: "$\($0)", name: $1) }

    /// Tabs a, b and c in that order, as tmux reports them with these times.
    private func model(printed: [Int] = [0, 0, 0], at time: Int = 100) -> Model {
        store.set(sessions.map(\.name), forKey: Prefs.Key.tabs)
        let model = Model(store: store)
        model.apply(Snapshot(server: "1", sessions: sessions), at: time)
        report(model, printed: printed, at: time)
        return model
    }

    private func report(_ model: Model, printed: [Int], at time: Int) {
        func times(_ values: [Int]) -> [Session.ID: Int] { Dictionary(uniqueKeysWithValues: zip(sessions.map(\.id), values)) }
        model.apply(Snapshot(server: "1", sessions: sessions, activity: times(printed)), at: time)
    }

    @Test func theLatestComesFirstAndEqualsKeepTheirPlaces() {
        let times = ["$0": 5, "$1": 9, "$2": 5]
        let latest = Order.latest(sessions, shown: ["$2", "$0", "$1"]) { (0, times[$0] ?? 0) }
        #expect(latest.map(\.name) == ["b", "c", "a"])
        // A tab that is new to the sidebar goes below its equals.
        #expect(Order.latest(sessions, shown: ["$2"]) { _ in (0, 0) }.map(\.name) == ["c", "a", "b"])
    }

    @Test func sessionsThatPrintNowDoNotTradePlaces() {
        let model = model(printed: [10, 30, 20], at: 100)
        model.arrange(by: .output)
        #expect(model.shown.map(\.name) == ["b", "c", "a"])
        // c begins to print and then a: each goes to the top at once. While both go on, they stay.
        report(model, printed: [10, 30, 100], at: 100)
        #expect(model.shown.map(\.name) == ["c", "b", "a"])
        report(model, printed: [101, 30, 101], at: 101)
        #expect(model.shown.map(\.name) == ["a", "c", "b"])
        report(model, printed: [102, 30, 105], at: 105)
        #expect(model.shown.map(\.name) == ["a", "c", "b"])
        // Once both are quiet, the one that printed last is first.
        report(model, printed: [102, 30, 105], at: 105 + Order.calm)
        #expect(model.shown.map(\.name) == ["c", "a", "b"])
    }

    @Test func aSortedOrderLeavesTheUsersOwnAloneAndRefusesADrag() throws {
        let model = model()
        model.arrange(by: .input)
        #expect(model.shown.map(\.name) == ["a", "b", "c"])       // nothing typed yet
        model.input(in: "$2", at: 101)
        model.input(in: "$1", at: 102)
        #expect(model.shown.map(\.name) == ["b", "c", "a"])
        try model.select("a")                                       // looking at a tab is not typing into it
        #expect(model.shown.map(\.name) == ["b", "c", "a"])
        // A tab sent to the back goes below those never typed into, and the next one below it.
        try model.sendToBack("b")
        #expect(model.shown.map(\.name) == ["c", "a", "b"])
        try model.sendToBack("c")
        #expect(model.shown.map(\.name) == ["a", "b", "c"])
        model.input(in: "$2", at: 103)
        #expect(model.shown.map(\.name) == ["c", "a", "b"])
        model.input(in: "$1", at: 104)
        // The next run finds the tabs where they were.
        let next = Model(store: store)
        next.apply(Snapshot(server: "2", sessions: sessions), at: 200)
        #expect(next.order == .input && next.shown.map(\.name) == ["b", "c", "a"])
        #expect(next.typed == ["$1": 104, "$2": 103])
        // So does a tab that was sent to the back, which keeps the time it was typed into.
        try model.sendToBack("b")
        let third = Model(store: store)
        third.apply(Snapshot(server: "3", sessions: sessions), at: 300)
        #expect(third.shown.map(\.name) == ["c", "a", "b"] && third.typed["$1"] == 104)
        model.input(in: "$1", at: 104)
        // Only the order by input has a back.
        model.arrange(by: .flat)
        #expect(throws: Refusal("A tab goes to the back only while tabs are sorted by their latest input.")) { try model.sendToBack("a") }
        model.arrange(by: .input)
        #expect(model.clusters.map(\.group) == [nil, nil, nil])
        #expect(throws: Refusal("Tabs are sorted by their latest input.")) { try model.move("a", to: 0) }
        #expect(store.stringArray(forKey: Prefs.Key.tabs) == ["a", "b", "c"])
        // The switch goes between the user's own order and the one they chose last.
        model.toggleOrder()
        #expect(model.order == .flat && model.shown.map(\.name) == ["a", "b", "c"])
        #expect(Model(store: store).arranged == .input)
        model.toggleOrder()
        #expect(model.order == .input)
    }

    @Test func peekPrintsEachTabUnderARuleAndCutsRowsAtTheTerminalsWidth() {
        let answer: [String: Any] = ["sessions": [
            ["name": "WEB-0", "group": "WEB", "unread": true, "printed": 760, "typed": 1000 - 7200, "rows": ["Tests passed", "A row that is longer than the terminal"]],
            ["name": "WEB-1", "group": "WEB", "working": true, "pin": "#5 \"roadmap\"", "printed": 999, "rows": []],
            ["name": "notes", "selected": true, "rows": ["$"]],
        ]]
        #expect(PeekClient.text(answer, width: 24, at: 1000) == """
            ══ WEB ═════════════════
            ── WEB-0 ───────────────
            unread · printed 4m · typed 2h
              Tests passed
              A row that is longer …
            ── WEB-1 ───────────────
            working · printed 1s
            #5 "roadmap"
            ── notes ───────────────
            selected
              $

            """)
    }
}

@Suite struct LinkTests {
    private let there: Set = ["/w/Sources/App.swift", "/w/my file.txt", "/Users/x/LICENSE", "/w/docs"]
    private func find(_ text: String) -> Link? { Link.find(text, in: "/w") { there.contains($0) } }

    @Test func aLinkIsAURLOrAPathThatIsThere() {
        #expect(find("https://example.com/a?x=1") == .url(URL(string: "https://example.com/a?x=1")!))
        #expect(find("Sources/App.swift") == .file("/w/Sources/App.swift"))
        #expect(find("./Sources/App.swift:75:3") == .file("/w/Sources/App.swift"))
        #expect(find("my file.txt") == .file("/w/my file.txt"))
        #expect(find("(docs/).") == .file("/w/docs") && find("tel:+15551234") == .url(URL(string: "tel:+15551234")!))
        #expect(find("file:///w/docs") == .file("/w/docs") && find("file:///w/gone") == nil)
        // A word is not a path because a file has its name.
        #expect(find("docs") == nil && find("LICENSE") == nil && find("~") == nil && find(".") == nil && find("/") == nil)
        // What follows a path on its line is not part of it.
        #expect(find("/w/Sources/App.swift end") == .file("/w/Sources/App.swift"))
        #expect(find("here") == nil && find("") == nil && find("Sources/Gone.swift") == nil)
        // Without a folder only a whole path can be found.
        #expect(Link.find("Sources/App.swift", in: nil) { _ in true } == nil)
    }

    @Test func aClickOpensOnlyWhatCanBeLookedAt() throws {
        let folder = NSTemporaryDirectory() + "tmt-shows-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: folder + "/Some.app", withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        for name in ["a.txt", "a.md", "a.swift", "a.png", "a.pdf", "a.sh", "a.py", "a.command", "a.terminal", "a.jar", "a.webloc", "run.txt", "plain"] {
            FileManager.default.createFile(atPath: "\(folder)/\(name)", contents: nil)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder + "/run.txt")
        try FileManager.default.createSymbolicLink(atPath: folder + "/link", withDestinationPath: "/System/Applications/Calculator.app")
        let shown = try FileManager.default.contentsOfDirectory(atPath: folder).filter { Opener.shows("\(folder)/\($0)") }
        #expect(shown.sorted() == ["a.md", "a.pdf", "a.png", "a.swift", "a.txt"] && Opener.shows(folder))
        #expect(!Opener.shows("/bin/ls") && !Opener.shows("/System/Applications/Calculator.app") && !Opener.shows(folder + "/gone"))
    }

    @Test func chromesProfilesComeFromItsOwnFileWithTheDefaultOneFirst() {
        let state = """
            {"profile": {"info_cache": {
                "Profile 1": {"name": "work", "gaia_name": "Ada Lovelace", "hosted_domain": "example.com"},
                "Default": {"name": "Ada", "gaia_name": "", "hosted_domain": "NO_HOSTED_DOMAIN"}}}}
            """
        #expect(Chrome.profiles(in: Data(state.utf8)) == [
            Chrome.Profile(directory: "Default", title: "Ada"),
            Chrome.Profile(directory: "Profile 1", title: "Ada Lovelace (example.com)"),
        ])
        #expect(Chrome.profiles(in: nil).isEmpty && Chrome.profiles(in: Data("{}".utf8)).isEmpty)
    }
}
