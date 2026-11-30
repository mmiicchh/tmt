import AppKit

let words = CommandLine.arguments.dropFirst().filter { $0 != Profile.flag }
if words.first == "ctl" { exit(Control.client(Array(words.dropFirst()))) }

// One copy at a time: when tmt is already running, bring it forward and leave.
if LineSocket.ask(Profile.socketPath, #"{"op":"activate"}"#) != nil { exit(0) }

// tmux cannot attach from inside tmux, so the app refuses to start in a pane. TMUX is also set after
// `open` from a pane (the parent is then launchd) and for a debug copy, which scripts start in panes.
if getenv("TMUX") != nil {
    guard Profile.debug || getppid() == 1 else {
        FileHandle.standardError.write(Data("tmt does not start inside tmux. Open it from the Dock, or with “open -a tmt”.\n".utf8))
        exit(1)
    }
    unsetenv("TMUX")
    unsetenv("TMUX_PANE")
}

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
// A debug copy has no Dock icon and no menu bar: nothing that could take the user's attention.
NSApplication.shared.setActivationPolicy(Profile.debug ? .accessory : .regular)
NSApplication.shared.run()
