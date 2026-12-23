import Testing
@testable import tmt

/// How tmt reads tmux's output. No tmux is run here.
struct TmuxTests {
    private let mark = Tmux.mark + "\n"

    @Test func listsSessionsWithTheirIds() {
        let snapshot = Tmux.parse("812\t$0\t17\tfood\n812\t$3\t18\twith\ttab\n", screensOf: [], rows: 4)
        #expect(snapshot.server == "812")
        #expect(snapshot.sessions == [Session(id: "$0", name: "food"), Session(id: "$3", name: "with\ttab")])
        #expect(snapshot.screens.isEmpty)
        #expect(snapshot.activity == ["$0": 17, "$3": 18])
    }

    @Test func keepsTheLastNonBlankRowsOfEachScreen() {
        let output = "812\t$0\t1\ta\n812\t$1\t1\tb\n" + mark + "one\n\n  two  \nthree\n\n" + mark + "\n\n"
        let snapshot = Tmux.parse(output, screensOf: ["$0", "$1"], rows: 2)
        #expect(snapshot.screens == ["$0": ["  two", "three"], "$1": []])       // indented as on screen
    }

    @Test func leavesOutTheLinesSettingsHides() {
        let output = "812\t$0\t1\ta\n" + mark + "one\n──────────\ntwo\n  ---- \n> status\n"
        #expect(Tmux.parse(output, screensOf: ["$0"], rows: 2, hiding: Prefs.defaultHidden).screens == ["$0": ["two", "> status"]])
        #expect(Tmux.parse(output, screensOf: ["$0"], rows: 2, hiding: Prefs.defaultHidden + "|^>").screens == ["$0": ["one", "two"]])
        #expect(Tmux.parse(output, screensOf: ["$0"], rows: 2, hiding: "(").screens == ["$0": ["  ----", "> status"]])
        // The line under Claude Code's prompt says which mode it is in, never what it is doing.
        let claude = "812\t$0\t1\ta\n" + mark + "done\n❯\n⏵⏵ auto mode on (shift+tab to cycle)\n⏸ plan mode on · 1 shell\n? for shortcuts\n"
        #expect(Tmux.parse(claude, screensOf: ["$0"], rows: 2, hiding: Prefs.defaultHidden).screens == ["$0": ["done", "❯"]])
    }

    @Test func pinsTheLowestRowThatMatchesAndTakesItOutOfTheRows() {
        let output = "812\t$0\t1\ta\n812\t$1\t1\tb\n" + mark + "#1 old\nwork\n  #5 \"roadmap\" 1/2 implement · CON-0\n❯\n" + mark + "nothing\n"
        let whole = Tmux.parse(output, screensOf: ["$0", "$1"], rows: 4, pinning: "^#\\d+ ")
        #expect(whole.pins == ["$0": "#5 \"roadmap\" 1/2 implement · CON-0"])
        #expect(whole.screens == ["$0": ["#1 old", "work", "❯"], "$1": ["nothing"]])
        // With parentheses, the pin is what they capture.
        #expect(Tmux.parse(output, screensOf: ["$0", "$1"], rows: 4, pinning: #"^(#\d+ "[^"]*")"#).pins == ["$0": "#5 \"roadmap\""])
        #expect(Tmux.parse(output, screensOf: ["$0", "$1"], rows: 4, pinning: "(").pins.isEmpty)
    }

    @Test func aSessionThatEndedLeavesLaterScreensOut() {
        // tmux stops a chain of commands at the first one that fails.
        let snapshot = Tmux.parse("812\t$1\t1\tb\n" + mark, screensOf: ["$0", "$1"], rows: 2)
        #expect(snapshot.screens == ["$0": []])
    }

    @Test func quotesTheAttachCommandForAShell() {
        #expect(Tmux.attachCommand("$3").hasSuffix("'attach-session' '-t' '$3'"))
    }
}
