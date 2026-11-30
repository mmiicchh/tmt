import Testing
@testable import tmt

/// Which tabs get a mark, fed with made-up times. No tmux is run here.
struct ActivityTests {
    private let tabs = [Session(id: "$0", name: "a"), Session(id: "$1", name: "b")]

    @Test func marksATabThatPrintsAndThenTheOneThatPrinted() {
        var activity = Activity()
        // What was there when the tabs arrived is not news.
        #expect(activity.marks(of: tabs, selected: "$0", printed: ["$0": 100, "$1": 100], at: 100).isEmpty)
        // a is on screen, so it has nothing to tell.
        #expect(activity.marks(of: tabs, selected: "$0", printed: ["$0": 110, "$1": 110], at: 110) == ["$1": .working])
        #expect(activity.marks(of: tabs, selected: "$0", printed: ["$0": 130, "$1": 110], at: 130) == ["$1": .unread])
    }

    @Test func whatATabPrintsRightAfterItWasLeftIsNotNews() {
        var activity = Activity()
        _ = activity.marks(of: tabs, selected: "$0", printed: [:], at: 100)
        activity.left("$0", at: 200)
        #expect(activity.marks(of: tabs, selected: "$1", printed: ["$0": 200 + Activity.settle], at: 210).isEmpty)
        #expect(activity.marks(of: tabs, selected: "$1", printed: ["$0": 205], at: 210) == ["$0": .unread])
    }

    @Test func aTabThatComesBackToTheSidebarStartsOver() {
        var activity = Activity()
        _ = activity.marks(of: tabs, selected: nil, printed: [:], at: 100)
        _ = activity.marks(of: [tabs[0]], selected: nil, printed: [:], at: 200)
        #expect(activity.marks(of: tabs, selected: nil, printed: ["$1": 150], at: 300).isEmpty)
    }
}
