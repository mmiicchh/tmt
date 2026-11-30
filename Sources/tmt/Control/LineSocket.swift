import Foundation

final class LineSocket {
    private let listener: Int32
    private let accepting: DispatchSourceRead

    /// nil when it cannot listen at `path`. Only this user can connect.
    init?(path: String, on queue: DispatchQueue = .main, answer: @escaping (String) -> String) {
        let folder = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        unlink(path)                // a file left by a copy that did not exit cleanly
        signal(SIGPIPE, SIG_IGN)    // a client that hangs up early must not take tmt down with it

        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        guard listener >= 0, Self.address(path, { bind(listener, $0, $1) }) == 0,
              chmod(path, 0o600) == 0, listen(listener, 8) == 0 else {
            close(listener)
            return nil
        }
        self.listener = listener
        accepting = DispatchSource.makeReadSource(fileDescriptor: listener, queue: .global(qos: .userInitiated))
        accepting.setEventHandler {
            let client = accept(listener, nil, nil)
            guard client >= 0 else { return }
            // Each client gets a thread of its own, since reading blocks until it sends something.
            Thread.detachNewThread {
                let io = FileHandle(fileDescriptor: client, closeOnDealloc: true)
                while let line = Self.readLine(io) {
                    let reply = queue.sync { answer(line) }
                    guard Self.write(reply, to: io) else { return }
                }
            }
        }
        accepting.resume()
    }

    deinit {
        accepting.cancel()
        close(listener)
    }

    /// nil when nobody listens at `path`.
    static func ask(_ path: String, _ line: String) -> String? {
        let server = socket(AF_UNIX, SOCK_STREAM, 0)
        guard server >= 0 else { return nil }
        let io = FileHandle(fileDescriptor: server, closeOnDealloc: true)
        var patience = timeval(tv_sec: 5, tv_usec: 0)     // a listener that hangs counts as not listening
        setsockopt(server, SOL_SOCKET, SO_RCVTIMEO, &patience, socklen_t(MemoryLayout<timeval>.size))
        guard address(path, { connect(server, $0, $1) }) == 0, write(line, to: io) else { return nil }
        return readLine(io)
    }

    private static func write(_ line: String, to io: FileHandle) -> Bool {
        (try? io.write(contentsOf: Data((line + "\n").utf8))) != nil
    }

    private static func readLine(_ io: FileHandle) -> String? {
        var line = Data()
        while let byte = (try? io.read(upToCount: 1))?.first {
            if byte == UInt8(ascii: "\n") { return String(decoding: line, as: UTF8.self) }
            line.append(byte)
        }
        return nil
    }

    private static func address(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else { return -1 }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }
}
