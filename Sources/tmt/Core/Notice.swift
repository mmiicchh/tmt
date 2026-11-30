import Combine
import Foundation

/// Without it a refused click or drag looks as if tmt had ignored the user.
final class Notice: ObservableObject {
    static let stay: TimeInterval = 5
    @Published private(set) var text: String?
    private var said = 0    // counts the messages, so that an old one's timer leaves a newer one alone

    /// Returns whether the work was done, and says why when it was refused.
    @discardableResult
    func attempt(_ work: () throws(Refusal) -> Void) -> Bool {
        do { try work() } catch {
            say(error.message)
            return false
        }
        return true
    }

    func say(_ message: String) {
        text = message
        said += 1
        let mine = said
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.stay) { [weak self] in
            if self?.said == mine { self?.text = nil }
        }
    }
}
