import Foundation
import Testing
@testable import tmt

/// The rule that groups tabs, and how the model keeps the sidebar by it. No tmux is run here.
final class GroupsTests {
    private let store = ScratchStore()

    private func sessions(_ names: [String]) -> [Session] { names.enumerated().map { Session(id: "$\($0)", name: $1) } }

    /// A model with these tabs, in this order, and grouping off.
    private func model(_ names: [String]) -> Model {
        store.set(names, forKey: Prefs.Key.tabs)
        let model = Model(store: store)
        model.apply(Snapshot(server: "1", sessions: sessions(names)))
        return model
    }

    @Test func theGroupIsWhatThePatternCaptures() {
        let groups = Groups(pattern: nil, first: nil)
        #expect(groups.group(of: "WEB-2-old") == "WEB")
        #expect(groups.group(of: "notes") == nil)
        #expect(groups.group(of: "lower-1") == nil)
        #expect(Groups(pattern: "^(.*)_", first: nil).group(of: "a_b_1") == "a_b")
    }

    @Test func aPatternThatFindsNothingUsableGroupsNothing() {
        #expect(Groups(pattern: "^[A-Z]+-", first: nil).group(of: "WEB-2") == nil)     // no capture
        #expect(Groups(pattern: "^([A-Z]*)", first: nil).group(of: "notes") == nil)      // an empty one
        #expect(Groups.compile("(") == nil)
        #expect(Groups(pattern: "(", first: nil).group(of: "WEB-2") == nil)
    }

    @Test func sortsNamedGroupsFirstThenTheOthersThenTabsWithoutAGroup() {
        let groups = Groups(pattern: nil, first: "WEB; API")
        let sorted = groups.sorted(sessions(["zed", "ZZZ-1", "BB-2", "API-1", "abc", "AA-0", "BB-10", "API-0"]))
        #expect(sorted.map(\.name) == ["API-0", "API-1", "AA-0", "BB-10", "BB-2", "ZZZ-1", "abc", "zed"])
    }

    @Test func groupingSortsTheTabsAndSwitchingItOffKeepsThatOrder() throws {
        let model = model(["notes", "WEB-1", "DB-0", "WEB-0"])
        #expect(model.clusters.map(\.group) == [nil, nil, nil, nil])
        model.arrange(by: .grouped)
        #expect(model.tabs.map(\.name) == ["DB-0", "WEB-0", "WEB-1", "notes"])
        #expect(model.clusters.map(\.group) == ["DB", "WEB", nil])
        #expect(model.clusters[1].tabs.map(\.name) == ["WEB-0", "WEB-1"])
        #expect(throws: Refusal("Tabs are sorted while they are grouped.")) { try model.move("notes", to: 0) }
        model.arrange(by: .flat)
        #expect(model.tabs.map(\.name) == ["DB-0", "WEB-0", "WEB-1", "notes"])
        #expect(store.stringArray(forKey: Prefs.Key.tabs) == ["DB-0", "WEB-0", "WEB-1", "notes"])
    }

    @Test func aRenamedTabMovesToItsGroup() {
        let model = model(["WEB-0", "notes"])
        model.arrange(by: .grouped)
        model.apply(Snapshot(server: "1", sessions: [Session(id: "$0", name: "WEB-0"), Session(id: "$1", name: "AA-0")]))
        #expect(model.tabs.map(\.name) == ["AA-0", "WEB-0"])
    }

    @Test func aChangedRuleIsFollowedAtTheNextAnswerFromTmux() {
        let model = model(["AA-0", "WEB-0"])
        model.arrange(by: .grouped)
        store.set("WEB", forKey: Prefs.Key.groupsFirst)
        model.apply(Snapshot(server: "1", sessions: sessions(["AA-0", "WEB-0"])))
        #expect(model.tabs.map(\.name) == ["WEB-0", "AA-0"])
    }

    @Test func selectingATabOpensItsFoldedGroupAndFoldingKeepsTheSelection() throws {
        let model = model(["WEB-0", "WEB-1"])
        model.arrange(by: .grouped)
        try model.select("WEB-1")
        model.fold("WEB", true)
        #expect(model.selectedName == "WEB-1")
        #expect(store.stringArray(forKey: Prefs.Key.folded) == ["WEB"])
        try model.select("WEB-0")
        #expect(model.folded.isEmpty)
        #expect(Model(store: store).grouping)
    }

    @Test func removingAGroupTakesItsTabsOutAndLeavesTheRest() throws {
        let model = model(["WEB-0", "notes", "API-0", "WEB-1"])
        try model.select("WEB-1")
        try model.remove(group: "WEB")
        #expect(model.tabs.map(\.name) == ["notes", "API-0"])
        #expect(model.selected == nil)
        #expect(model.availableGroups.isEmpty)                      // grouping is off, so there are no groups to bring back
        #expect(throws: Refusal("There is no group “WEB” in the sidebar.")) { try model.remove(group: "WEB") }
        #expect(model.tabs.map(\.name) == ["notes", "API-0"])
        model.arrange(by: .grouped)
        #expect(model.availableGroups.map(\.name) == ["WEB"])      // two of them are outside, so they can come back together
        #expect(model.availableGroups.map(\.count) == [2])
    }
}
