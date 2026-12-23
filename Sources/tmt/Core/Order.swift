import Foundation

/// How the sidebar orders its tabs. `flat` is the order the user gave them, and `grouped` sorts them into
/// groups. `input` and `output` put first the session that was last typed into, or that last printed.
enum Order: String, CaseIterable, Decodable {
    case flat, grouped, input, output

    static let names = allCases.map(\.rawValue)

    /// Reads an order that a request names. An unknown name is refused with the list of the orders there are.
    init(from decoder: Decoder) throws {
        guard let order = Order(rawValue: try decoder.singleValueContainer().decode(String.self)) else {
            throw Refusal("“\(decoder.codingPath.last?.stringValue ?? "?")” is one of \(Order.names.joined(separator: ", ")).")
        }
        self = order
    }

    var title: String {
        switch self {
        case .flat: "As Arranged by Hand"
        case .grouped: "Grouped"
        case .input: "Latest Input First"
        case .output: "Latest Output First"
        }
    }

    /// Why a tab cannot be dragged, or nil when it can.
    var fixed: String? {
        switch self {
        case .flat: nil
        case .grouped: "Tabs are sorted while they are grouped."
        case .input: "Tabs are sorted by their latest input."
        case .output: "Tabs are sorted by their latest output."
        }
    }

    /// Sessions that print every second would trade places all the time. Output less than `calm` seconds
    /// after the last belongs to the same run, and a session goes to the top when a run begins.
    static let calm = 10

    /// Sorts the tabs by `rank`: a higher tier comes first, then a later time. Tabs of equal rank keep the
    /// places they have in `shown`, and a tab that is not in `shown` goes last.
    static func latest(_ tabs: [Session], shown: [Session.ID], rank: (Session.ID) -> (tier: Int, time: Int)) -> [Session] {
        func key(_ tab: Session, _ position: Int) -> (Int, Int, Int) {
            let rank = rank(tab.id)
            return (-rank.tier, -rank.time, shown.firstIndex(of: tab.id) ?? shown.count + position)
        }
        return tabs.enumerated().map { (key($1, $0), $1) }.sorted { $0.0 < $1.0 }.map(\.1)
    }
}
