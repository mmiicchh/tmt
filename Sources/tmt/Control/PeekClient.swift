import Foundation

/// `tmt peek` lets you look into the sessions that are open in tmt from any other terminal, for example
/// over SSH: it prints each session's name, its state and its latest lines.
enum PeekClient {
    /// Returns the exit status, which is `tmt ctl`'s: 0 done, 1 refused, 2 tmt is not running, 64 not understood.
    static func run(_ words: [String]) -> Int32 {
        var request: [String: Any] = ["op": Commands.Peek.op]
        if words.count == 2, words[0] == "--sort" { request["sort"] = words[1] }
        else if !words.isEmpty { return Control.complain("usage: tmt peek [--sort \(Order.names.joined(separator: "|"))]", 64) }
        print(text(Control.ask(request), width: columns ?? 60, at: Model.clock()), terminator: "")
        return 0
    }

    /// The terminal's width in columns, or nil when the text does not go to a terminal.
    static var columns: Int? {
        var size = winsize()
        return ioctl(STDOUT_FILENO, TIOCGWINSZ, &size) == 0 && size.ws_col > 0 ? Int(size.ws_col) : nil
    }

    /// Turns the answer into text. Each session starts with a line that carries its name; its state, its
    /// pinned line and its latest lines follow on lines of their own, cut at `width` for a narrow terminal.
    static func text(_ answer: [String: Any], width: Int, at time: Int) -> String {
        func rule(_ name: String, _ line: Character) -> String {
            let start = "\(line)\(line) \(name) "
            return start + String(repeating: line, count: max(width - start.count, 2))
        }
        func cut(_ row: String) -> String { row.count > width ? row.prefix(max(width - 1, 0)) + "…" : row }
        var lines: [String] = [], group: String?
        for session in answer["sessions"] as? [[String: Any]] ?? [] {
            let own = session["group"] as? String
            if let own, own != group { lines.append(rule(own, "═")) }
            group = own
            lines.append(rule(session["name"] as? String ?? "?", "─"))
            let mark = ["working", "unread", "selected"].filter { session[$0] as? Bool == true }.prefix(1)
            let ages = ["printed", "typed"].compactMap { key in (session[key] as? Int).map { "\(key) \(Model.age(time - $0))" } }
            let facts = (mark + ages).joined(separator: " · ")
            if !facts.isEmpty { lines.append(facts) }
            if let pin = session["pin"] as? String { lines.append(cut(pin)) }
            for row in session["rows"] as? [String] ?? [] { lines.append(cut("  " + row)) }
        }
        return lines.map { $0 + "\n" }.joined()
    }
}
