import Foundation
import Testing
@testable import tmt

/// The parts of the control socket that need neither tmux nor the app.
struct ControlTests {
    @Test func aSocketAnswersEachLineAndOnlyWhileItListens() {
        let path = NSTemporaryDirectory() + "tmt-\(UUID().uuidString.prefix(8)).sock"
        var socket = LineSocket(path: path, on: DispatchQueue(label: "answers")) { $0.uppercased() }
        #expect(socket != nil)
        #expect(LineSocket.ask(path, "hello") == "HELLO")
        #expect(LineSocket.ask(path, "again") == "AGAIN")
        socket = nil
        #expect(LineSocket.ask(path, "hello") == nil)
        unlink(path)
    }
}
