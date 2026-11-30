import Foundation

/// `tmt --debug` is a second copy for testing that shares nothing with the normal one.
enum Profile {
    static let flag = "--debug"
    static let debug = CommandLine.arguments.contains(flag)
    static let store = debug ? UserDefaults(suiteName: "tmt-debug")! : UserDefaults.standard
    static let tmuxServer: String? = debug ? "tmt-debug" : nil
    static let socketPath = NSHomeDirectory() + "/Library/Application Support/tmt/" + (debug ? "debug.sock" : "control.sock")
}
