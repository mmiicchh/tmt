import Testing
@testable import tmt

/// The text the views work out: what the panel says, and what a dropped file types.
struct TextTests {
    @Test func thePanelDropsTheIndentationEveryRowShares() {
        #expect(Peek.rows(["  one", "    two", "", "  three"]) == ["one", "  two", "", "three"])
        #expect(Peek.rows(["  one", "", "  three"]) == ["one", "", "three"])
    }

    @Test func thePanelSaysHowLongAgoTheSessionPrinted() {
        #expect([0, 4, 5, 59, 60, 3599, 3600, 86399, 86400 * 3].map(Peek.ago) == [
            "printing now", "printing now", "printed 5s ago", "printed 59s ago", "printed 1m ago", "printed 59m ago",
            "printed 1h ago", "printed 23h ago", "printed 3d ago",
        ])
    }

    @Test func aDroppedPathIsOneWordToAShell() {
        #expect(TerminalView.escaped("/Users/me/a-b_c.txt") == "/Users/me/a-b_c.txt")
        #expect(TerminalView.escaped("/tmp/my file (1)'s.png") == #"/tmp/my\ file\ \(1\)\'s.png"#)
    }
}
