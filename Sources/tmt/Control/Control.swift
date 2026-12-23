import Foundation

/// One operation of the control protocol. A request's JSON decodes into the command, which runs on its target.
protocol Command<Target>: Decodable {
    associatedtype Target
    static var op: String { get }
    func run(on target: Target) throws      // throws a Refusal
    /// What the answer says besides "ok".
    func report(on target: Target) -> [String: Any]
}

extension Command {
    func report(on target: Target) -> [String: Any] { [:] }

    /// What to say to a request that does not decode: “session” needs “name”, a string.
    static func complaint(about error: Error) -> String {
        switch error as? DecodingError {
        case .keyNotFound(let key, _):
            return "“\(op)” needs “\(key.stringValue)”."
        case .typeMismatch(let type, let context):
            let kind = type == String.self ? "string" : type == Int.self || type == Double.self ? "number" : "list"
            return "“\(op)” needs “\(context.codingPath.last?.stringValue ?? "?")”, a \(kind)."
        default:
            return "“\(op)” has a field that tmt cannot read."
        }
    }
}

/// One JSON object per line comes in and one goes out. docs/control.md is the contract.
struct Control {
    static let version = 1

    let model: Model
    private var commands: [String: (Data) throws -> [String: Any]] = [:]

    init(model: Model) {
        self.model = model
        add(Commands.all, on: model)
    }

    mutating func add<Target>(_ types: [any Command<Target>.Type], on target: Target) {
        for type in types { add(type, on: target) }
    }

    private mutating func add<C: Command>(_ type: C.Type, on target: C.Target) {
        commands[C.op] = { request in
            let command: C
            do { command = try JSONDecoder().decode(C.self, from: request) } catch { throw error as? Refusal ?? Refusal(C.complaint(about: error)) }
            try command.run(on: target)
            return command.report(on: target)
        }
    }

    /// A line is one request or a list of them. A list stops at the first refusal: what was done stays
    /// done, and the requests after it are answered as skipped.
    func answer(_ line: String) -> String {
        let parsed = try? JSONSerialization.jsonObject(with: Data(line.utf8))
        // The last tick may be long past (there is none while the window is hidden): work on tmux as it is now.
        model.sync()
        if let request = parsed as? [String: Any] { return Self.json(answer(request)) }
        guard let requests = parsed as? [[String: Any]] else {
            return Self.json(Self.refusal("Send one JSON object per line, with an “op”, or a list of them."))
        }
        var refused = false
        return Self.json(requests.map { request in
            if refused { return Self.refusal("skipped") }
            let answer = answer(request)
            refused = answer["ok"] as? Bool == false
            return answer
        })
    }

    private func answer(_ request: [String: Any]) -> [String: Any] {
        do {
            guard let op = request["op"] as? String else { throw Refusal("A request needs an “op”.") }
            guard let run = commands[op] else { throw Refusal("There is no operation “\(op)”.") }
            return try run(JSONSerialization.data(withJSONObject: request)).merging(["ok": true]) { $1 }
        } catch {
            return Self.refusal((error as? Refusal)?.message ?? "\(error)")
        }
    }

    private static func refusal(_ message: String) -> [String: Any] { ["ok": false, "error": message] }

    static func json(_ answer: Any) -> String {
        let data = try! JSONSerialization.data(withJSONObject: answer, options: [.sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: The command line client

    static let notRunning = "tmt is not running"

    /// Sends one request for a command that prints no JSON. Without an answer it says why and leaves:
    /// with 2 when tmt is not running and 1 when it refused.
    static func ask(_ request: [String: Any]) -> [String: Any] {
        guard let line = LineSocket.ask(Profile.socketPath, json(request)) else { exit(complain(notRunning, 2)) }
        let answer = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] ?? [:]
        guard answer["ok"] as? Bool == true else { exit(complain(answer["error"] as? String ?? line, 1)) }
        return answer
    }

    /// Says why on standard error and returns the exit status.
    static func complain(_ message: String, _ status: Int32) -> Int32 {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        return status
    }

    /// `tmt ctl state` is short for an operation without fields. Returns the exit status: 0 done,
    /// 1 refused (for a list: any of it), 2 tmt is not running, 64 not one request.
    static func client(_ words: [String]) -> Int32 {
        guard words.count == 1, let word = words.first else {
            return complain("usage: tmt ctl '<request as JSON>', or tmt ctl <operation>; see docs/control.md", 64)
        }
        // A request is one line. Outside a JSON string a line break is only space.
        let written = word.hasPrefix("{") || word.hasPrefix("[")
        let request = written ? word.replacingOccurrences(of: "\n", with: " ") : json(["op": word])
        guard let answer = LineSocket.ask(Profile.socketPath, request) else { return complain(notRunning, 2) }
        print(answer)
        let parsed = try? JSONSerialization.jsonObject(with: Data(answer.utf8))
        let answers = (parsed as? [[String: Any]]) ?? (parsed as? [String: Any]).map { [$0] } ?? [[:]]
        let done = answers.allSatisfy { $0["ok"] as? Bool == true }
        return done ? 0 : 1
    }
}
