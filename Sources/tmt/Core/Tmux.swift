import Foundation

/// `id` is tmux's own ("$3"), which a rename does not change.
struct Session: Equatable, Identifiable {
    let id: String
    var name: String
}

struct Snapshot: Equatable {
    var server = ""                         // the tmux server's process id; session ids mean nothing outside it
    var sessions: [Session] = []
    var screens: [Session.ID: [String]] = [:]   // the last rows worth showing of each requested session's active pane, indented as they are
    var activity: [Session.ID: Int] = [:]       // when each session's active window last printed, in seconds since 1970
}

enum Tmux {
    /// A Finder launch has a bare PATH, so look in the usual places first.
    static let detected = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/opt/local/bin/tmux", "/usr/bin/tmux"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }
    static var bin: String { Prefs.tmuxPath ?? detected ?? "tmux" }

    /// Names a tmux server other than the user's (`tmux -L`), so that tests cannot touch real sessions.
    static var server = Profile.tmuxServer
    /// `-u` because an app started from the Dock has no locale, and tmux without a UTF-8 locale
    /// rewrites what it prints: the tabs between fields come out as underscores.
    private static var command: [String] { [bin, "-u"] + (server.map { ["-L", $0] } ?? []) }

    /// nil when tmux could not be run at all, or did not finish: callers wait on the main thread, so a tmux
    /// that hangs is stopped.
    static func run(_ args: [String]) -> (ok: Bool, out: String, err: String)? {
        let process = Process(), out = Pipe(), err = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = command + args
        process.standardOutput = out
        process.standardError = err
        guard (try? process.run()) != nil else { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { if process.isRunning { process.terminate() } }
        let output = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let errors = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        // env answers 126 or 127 when what it was given is not a program it can run.
        if process.terminationReason == .uncaughtSignal || [126, 127].contains(process.terminationStatus) { return nil }
        return (process.terminationStatus == 0, output, errors)
    }

    // MARK: Reading

    static let mark = "\u{1e}"      // a line tmux prints between the outputs of chained commands
    private static let format = "#{pid}\t#{session_id}\t#{window_activity}\t#{session_name}"

    /// Every session and the screens of the ones named, in one tmux call. nil when tmux could not be asked,
    /// which must not be mistaken for "there are no sessions".
    static func snapshot(screensOf ids: [Session.ID] = [], rows: Int = 0, hiding: String = "") -> Snapshot? {
        let captures = ids.flatMap { [";", "display-message", "-p", mark, ";", "capture-pane", "-p", "-t", "\($0):"] }
        guard let asked = run(["list-sessions", "-F", format] + captures) else { return nil }
        // Only tmux saying that no server is running means "no sessions". Any other answer without a session
        // in it is a failure, and must not empty the sidebar.
        let noServer = asked.err.contains("no server running") || asked.err.contains("error connecting")
        let snapshot = parse(asked.out, screensOf: ids, rows: rows, hiding: hiding)
        guard !snapshot.sessions.isEmpty || noServer else { return nil }
        return snapshot
    }

    static func parse(_ output: String, screensOf ids: [Session.ID], rows: Int, hiding: String = "") -> Snapshot {
        // A pattern that is not a regular expression hides nothing.
        let hidden = hiding.isEmpty ? nil : try? Regex(hiding)
        let chunks = output.components(separatedBy: mark + "\n")
        var snapshot = Snapshot()
        for line in chunks[0].split(separator: "\n") {
            let fields = line.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 4 else { continue }
            snapshot.server = fields[0]
            snapshot.sessions.append(Session(id: fields[1], name: fields[3]))
            snapshot.activity[fields[1]] = Int(fields[2])
        }
        // A session that just ended stops the chain there, so later ones simply have no screen this time.
        for (id, screen) in zip(ids, chunks.dropFirst()) {
            // A row keeps its indentation, which a preview may want; the pattern is tried on its text.
            let telling = screen.split(separator: "\n").filter { row in
                let text = row.trimmingCharacters(in: .whitespaces)
                return !text.isEmpty && (hidden.map { (try? $0.firstMatch(in: text)) == nil } ?? true)
            }
            snapshot.screens[id] = telling.suffix(rows).map { String($0.replacing(#/\s+$/#, with: "")) }
        }
        return snapshot
    }

    // MARK: Changing

    /// tmux may adjust the name, so the session comes back as tmux has it.
    static func create(_ name: String, in directory: String) -> Session? {
        guard let made = run(["new-session", "-d", "-s", name, "-c", directory, "-P", "-F", format]), made.ok else { return nil }
        return parse(made.out, screensOf: [], rows: 0).sessions.first
    }

    static func rename(_ id: Session.ID, to name: String) -> Bool { run(["rename-session", "-t", id, name])?.ok ?? false }

    static func kill(_ id: Session.ID) -> Bool { run(["kill-session", "-t", id])?.ok ?? false }

    /// The command a terminal runs to show a session. Each word is quoted because a shell runs it,
    /// and to a shell the `$3` of a session id is a variable.
    static func attachCommand(_ id: Session.ID) -> String {
        (command + ["attach-session", "-t", id])
            .map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
            .joined(separator: " ")
    }
}
