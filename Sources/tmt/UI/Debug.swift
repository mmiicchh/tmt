import AppKit

/// Only for a copy started with `--debug`: seeing the windows and acting like a user, so that a script can check a build.
enum Debug {
    static let commands: [any Command<AppDelegate>.Type] = [Shot.self, Event.self, TypeText.self, PeekAt.self, Refuse.self, Links.self, Quit.self]

    struct Shot: Command {
        static let op = "shot"
        let path: String
        func run(on app: AppDelegate) throws { try shoot(app.main.window, to: path) }
    }

    /// Opens the panel that resting the pointer on a tab's card opens. A script has no pointer to rest.
    struct PeekAt: Command {
        static let op = "panel"
        let name: String, y: Double?     // `y`: where the card's top would be, in points below the window's
        func run(on app: AppDelegate) throws { try app.main.peek(at: name, top: y.map { CGFloat($0) }) }
    }

    /// Says what a right click there would offer, without opening the menu.
    struct Links: Command {
        static let op = "link"
        let x: Double, y: Double
        func run(on app: AppDelegate) {}
        func report(on app: AppDelegate) -> [String: Any] { ["choices": app.main.choices(atX: x, y: y)] }
    }

    struct Refuse: Command {
        static let op = "refuse"
        let text: String
        func run(on app: AppDelegate) { app.main.notice.say(text) }
    }

    struct TypeText: Command {
        static let op = "type"
        let text: String
        func run(on app: AppDelegate) throws {
            guard let focus = app.main.window.firstResponder as? NSTextInputClient else { throw Refusal("Nothing in the window takes text.") }
            focus.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
    }

    /// The fields are NSEvent's own; `x` and `y` are in points from the window's top left corner.
    struct Event: Command {
        static let op = "event"
        let type: String
        let x: Double?, y: Double?, keyCode: UInt16?, characters: String?, modifiers: [String]?
        enum CodingKeys: String, CodingKey { case type, x, y, keyCode = "key_code", characters, modifiers }

        func run(on app: AppDelegate) throws {
            let window = app.main.window, now = ProcessInfo.processInfo.systemUptime
            guard let type = Debug.types[type] else { throw Refusal("There is no event “\(self.type)”.") }
            var flags: NSEvent.ModifierFlags = []
            for name in modifiers ?? [] {
                guard let flag = Debug.flags[name] else { throw Refusal("There is no modifier “\(name)”.") }
                flags.insert(flag)
            }
            guard type == .keyDown || type == .keyUp else {
                guard let x, let y else { throw Refusal("“\(self.type)” needs “x” and “y”.") }
                let event = NSEvent.mouseEvent(
                    with: type, location: NSPoint(x: x, y: window.frame.height - y), modifierFlags: flags, timestamp: now,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                // Handed over a moment later, so that a click that opens a menu cannot hold the answer. Not through
                // the app's queue: drags posted there do not always reach the window.
                return DispatchQueue.main.async { window.sendEvent(event) }
            }
            // The terminal reads the key code and the menu bar the characters, so a key needs both.
            guard let keyCode, let characters else { throw Refusal("“\(self.type)” needs “key_code” and “characters”.") }
            let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: flags, timestamp: now, windowNumber: window.windowNumber,
                context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)!
            // AppKit sends keys to the key window, which a debug copy never has. So do what it
            // would do: offer a key press to the menu bar, then give it to whatever has the focus.
            if type == .keyDown, NSApp.mainMenu?.performKeyEquivalent(with: event) == true { return }
            type == .keyDown ? window.firstResponder?.keyDown(with: event) : window.firstResponder?.keyUp(with: event)
        }
    }

    private static let types: [String: NSEvent.EventType] = [
        "leftMouseDown": .leftMouseDown, "leftMouseUp": .leftMouseUp, "leftMouseDragged": .leftMouseDragged,
        "rightMouseDown": .rightMouseDown, "rightMouseUp": .rightMouseUp, "keyDown": .keyDown, "keyUp": .keyUp,
    ]
    private static let flags: [String: NSEvent.ModifierFlags] = [
        "command": .command, "shift": .shift, "control": .control, "option": .option,
    ]

    struct Quit: Command {
        static let op = "quit"
        // A moment later, so that the socket's thread can send the answer first.
        func run(on app: AppDelegate) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { NSApp.terminate(nil) } }
    }

    /// Any other open window goes to the same path with a number before the extension (shot.1.png).
    private static func shoot(_ main: NSWindow, to path: String) throws(Refusal) {
        // The Swift SDK hides CGWindowListCreateImage, but it still captures this app's own windows,
        // and needs no screen-recording permission for them.
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else {
            throw Refusal("This macOS cannot capture windows.")
        }
        let capture = unsafeBitCast(symbol, to: Capture.self), onlyThisWindow: UInt32 = 1 << 3, withoutShadow: UInt32 = 1
        let first = URL(fileURLWithPath: path)
        let others = NSApp.windows.filter { $0.isVisible && $0 != main }
        for (number, window) in ([main] + others).enumerated() {
            let url = number == 0 ? first
                : first.deletingPathExtension().appendingPathExtension("\(number)").appendingPathExtension(first.pathExtension)
            guard let image = capture(.null, onlyThisWindow, UInt32(window.windowNumber), withoutShadow)?.takeRetainedValue(),
                  let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
                  (try? png.write(to: url)) != nil else { throw Refusal("Could not write \(url.path).") }
        }
    }
}
