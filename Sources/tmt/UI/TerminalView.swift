import AppKit
import GhosttyKit

/// libghostty renders into the view's layer on its own thread; the view only forwards size, focus and input.
final class TerminalView: NSView, NSTextInputClient {
    var onExit: (() -> Void)?
    var onInput: (() -> Void)?       // a key, a paste or a drop; not the mouse
    var folder: (() -> String?)?     // where a relative path printed here starts
    var hovered: String?             // the link the engine sees under the pointer, told only while its link keys are held
    private var surface: ghostty_surface_t?
    private var marked = ""          // IME text being composed
    private var typed: [String]?     // text committed during the current keyDown

    /// Callbacks carry a raw view pointer that may outlive the view; resolve it only if still alive.
    private static var alive = Set<UnsafeMutableRawPointer>()
    static func live(_ p: UnsafeMutableRawPointer) -> TerminalView? {
        alive.contains(p) ? Unmanaged<TerminalView>.fromOpaque(p).takeUnretainedValue() : nil
    }

    init(command: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        wantsLayer = true
        let me = Unmanaged.passUnretained(self).toOpaque()
        var cfg = ghostty_surface_config_new()
        cfg.userdata = me
        cfg.platform_tag = GHOSTTY_PLATFORM_MACOS
        cfg.platform = ghostty_platform_u(macos: ghostty_platform_macos_s(nsview: me))
        cfg.scale_factor = scale
        surface = command.withCString {
            cfg.command = $0
            return ghostty_surface_new(Ghostty.shared.app, &cfg)
        }
        TerminalView.alive.insert(me)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .inVisibleRect, .activeAlways], owner: self))
        registerForDraggedTypes([.fileURL, .string])
    }
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        TerminalView.alive.remove(Unmanaged.passUnretained(self).toOpaque())
        if let surface { ghostty_surface_free(surface) }
    }

    func denyClipboard(_ state: UnsafeMutableRawPointer?) {
        if let surface { ghostty_surface_deny_clipboard_request(surface, state) }
    }

    // MARK: Size and focus

    private var scale: CGFloat { window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }
    private func syncSize() {
        guard let surface else { return }
        ghostty_surface_set_content_scale(surface, scale, scale)
        let px = convertToBacking(bounds.size)
        ghostty_surface_set_size(surface, UInt32(max(px.width, 1)), UInt32(max(px.height, 1)))
    }
    override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); syncSize() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); syncSize() }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let surface else { return }
        visible(window != nil)   // hidden tabs stop rendering
        if let id = window?.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 {
            ghostty_surface_set_display_id(surface, id)
        }
        syncSize()
    }

    func visible(_ on: Bool) { if let surface { ghostty_surface_set_occlusion(surface, on) } }

    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }   // also under the title bar: clicks are ours
    func focus(_ on: Bool) { if let surface { ghostty_surface_set_focus(surface, on) } }
    override func becomeFirstResponder() -> Bool { focus(true); return true }
    override func resignFirstResponder() -> Bool { focus(false); return true }

    // MARK: Copy and paste

    @objc func copy(_ sender: Any?) {
        let action = "copy_to_clipboard"
        if let surface { ghostty_surface_binding_action(surface, action, UInt(action.utf8.count)) }
    }
    @objc func paste(_ sender: Any?) {
        if let text = NSPasteboard.general.string(forType: .string) { send(text) }
    }
    private func send(_ text: String) {
        onInput?()
        if let surface { ghostty_surface_text(surface, text, UInt(text.utf8.count)) }
    }

    // MARK: Drops

    /// A dropped file types its path, as in other terminals; dropped text is typed as it is.
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let board = sender.draggingPasteboard
        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty {
            send(files.map { Self.escaped($0.path) + " " }.joined())
        } else if let text = board.string(forType: .string) {
            send(text)
        } else {
            return false
        }
        window?.makeFirstResponder(self)
        return true
    }

    /// A path as a shell takes it for one word: a backslash before every character that could mean something.
    static func escaped(_ path: String) -> String {
        let plain = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_@%+=:,./-"))
        return path.unicodeScalars.map { plain.contains($0) ? String($0) : "\\" + String($0) }.joined()
    }

    // MARK: Keyboard (follows Ghostty's own macOS key handling)

    override func keyDown(with event: NSEvent) {
        onInput?()
        let wasComposing = !marked.isEmpty
        typed = []
        interpretKeyEvents([event])     // runs the IME; committed text lands in `typed`
        let texts = typed ?? []
        typed = nil
        syncPreedit()
        let action = event.isARepeat ? GHOSTTY_ACTION_REPEAT : GHOSTTY_ACTION_PRESS
        if texts.isEmpty {
            key(action, event, text: characters(event), composing: wasComposing || !marked.isEmpty)
        } else {
            texts.forEach { key(action, event, text: $0) }
        }
    }
    override func keyUp(with event: NSEvent) { key(GHOSTTY_ACTION_RELEASE, event) }
    override func flagsChanged(with event: NSEvent) {
        let bit: ghostty_input_mods_e
        switch event.keyCode {
        case 0x39: bit = GHOSTTY_MODS_CAPS
        case 0x38, 0x3C: bit = GHOSTTY_MODS_SHIFT
        case 0x3B, 0x3E: bit = GHOSTTY_MODS_CTRL
        case 0x3A, 0x3D: bit = GHOSTTY_MODS_ALT
        case 0x37, 0x36: bit = GHOSTTY_MODS_SUPER
        default: return
        }
        let down = mods(event.modifierFlags).rawValue & bit.rawValue != 0
        key(down ? GHOSTTY_ACTION_PRESS : GHOSTTY_ACTION_RELEASE, event)
    }

    private func key(_ action: ghostty_input_action_e, _ event: NSEvent, text: String? = nil, composing: Bool = false) {
        guard let surface else { return }
        var k = ghostty_input_key_s()
        k.action = action
        k.keycode = UInt32(event.keyCode)
        k.mods = mods(event.modifierFlags)
        k.consumed_mods = mods(event.modifierFlags.subtracting([.control, .command]))
        k.composing = composing
        if event.type != .flagsChanged, let cp = event.characters(byApplyingModifiers: [])?.unicodeScalars.first {
            k.unshifted_codepoint = cp.value
        }
        // Control characters are encoded by libghostty from the keycode, not passed as text.
        if let text, let first = text.utf8.first, first >= 0x20 {
            text.withCString { k.text = $0; _ = ghostty_surface_key(surface, k) }
        } else {
            _ = ghostty_surface_key(surface, k)
        }
    }

    private func characters(_ event: NSEvent) -> String? {
        guard let chars = event.characters, chars.count == 1, let scalar = chars.unicodeScalars.first else { return event.characters }
        if scalar.value < 0x20 { return event.characters(byApplyingModifiers: event.modifierFlags.subtracting(.control)) }
        return (0xF700...0xF8FF).contains(scalar.value) ? nil : chars   // function keys carry no text
    }

    private func mods(_ flags: NSEvent.ModifierFlags) -> ghostty_input_mods_e {
        var m = GHOSTTY_MODS_NONE.rawValue
        if flags.contains(.shift) { m |= GHOSTTY_MODS_SHIFT.rawValue }
        if flags.contains(.control) { m |= GHOSTTY_MODS_CTRL.rawValue }
        if flags.contains(.option) { m |= GHOSTTY_MODS_ALT.rawValue }
        if flags.contains(.command) { m |= GHOSTTY_MODS_SUPER.rawValue }
        if flags.contains(.capsLock) { m |= GHOSTTY_MODS_CAPS.rawValue }
        return ghostty_input_mods_e(m)
    }

    // MARK: Text input (IME and dead keys)

    private func plain(_ string: Any) -> String { (string as? NSAttributedString)?.string ?? string as? String ?? "" }
    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = plain(string)
        marked = ""
        if typed != nil { typed?.append(text) } else { send(text) }
    }
    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        marked = plain(string)
        if typed == nil { syncPreedit() }
    }
    func unmarkText() { marked = ""; syncPreedit() }
    private func syncPreedit() {
        guard let surface else { return }
        if marked.isEmpty { ghostty_surface_preedit(surface, nil, 0) }
        else { ghostty_surface_preedit(surface, marked, UInt(marked.utf8.count)) }
    }
    func hasMarkedText() -> Bool { !marked.isEmpty }
    func markedRange() -> NSRange { marked.isEmpty ? NSRange(location: NSNotFound, length: 0) : NSRange(location: 0, length: marked.utf16.count) }
    func selectedRange() -> NSRange { NSRange(location: NSNotFound, length: 0) }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func characterIndex(for point: NSPoint) -> Int { 0 }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let surface, let window else { return .zero }
        var x = 0.0, y = 0.0, w = 0.0, h = 0.0
        ghostty_surface_ime_point(surface, &x, &y, &w, &h)
        return window.convertToScreen(convert(NSRect(x: x, y: bounds.height - y, width: w, height: h), to: nil))
    }
    override func doCommand(by selector: Selector) {}   // no beep for keys the IME does not want

    // MARK: Mouse

    /// The engine counts a point of the view from its top left.
    private func point(_ p: NSPoint, _ mods: ghostty_input_mods_e) {
        if let surface { ghostty_surface_mouse_pos(surface, p.x, bounds.height - p.y, mods) }
    }
    private func position(_ event: NSEvent) { point(convert(event.locationInWindow, from: nil), mods(event.modifierFlags)) }
    private func button(_ state: ghostty_input_mouse_state_e, _ which: ghostty_input_mouse_button_e, _ event: NSEvent) {
        guard let surface else { return }
        position(event)
        _ = ghostty_surface_mouse_button(surface, state, which, mods(event.modifierFlags))
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        button(GHOSTTY_MOUSE_PRESS, GHOSTTY_MOUSE_LEFT, event)
    }
    override func mouseUp(with event: NSEvent) { button(GHOSTTY_MOUSE_RELEASE, GHOSTTY_MOUSE_LEFT, event) }
    /// On a link or a path that is there, a right click is tmt's; anywhere else it is the session's.
    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let link = link(at: point) else { return button(GHOSTTY_MOUSE_PRESS, GHOSTTY_MOUSE_RIGHT, event) }
        // Not as a context menu: over a view that takes text, macOS adds AutoFill to those.
        Opener.menu(for: link).popUp(positioning: nil, at: point, in: self)
    }

    /// What is at a point of the view. The engine reports a link only while its link keys are held, so for
    /// a moment it is told that they are: Command, and Shift for a session that takes the mouse.
    func link(at point: NSPoint) -> Link? {
        guard let surface else { return nil }
        hovered = nil
        // The engine looks for a link only when the pointer moves, and it is already here: off and back.
        ghostty_surface_mouse_pos(surface, -1, -1, GHOSTTY_MODS_NONE)
        let shift = ghostty_surface_mouse_captured(surface) ? GHOSTTY_MODS_SHIFT.rawValue : 0
        self.point(point, ghostty_input_mods_e(GHOSTTY_MODS_SUPER.rawValue | shift))
        let hovered = hovered
        self.point(point, GHOSTTY_MODS_NONE)
        if let hovered, let link = Link.find(hovered, in: folder?()) { return link }
        // Not a link to the engine: the word there may still be a path.
        var word = ghostty_text_s()
        guard ghostty_surface_quicklook_word(surface, &word) else { return nil }
        defer { ghostty_surface_free_text(surface, &word) }
        return Link.find(Ghostty.text(word.text, word.text_len), in: folder?())
    }

    /// The user clicked a link with the link keys held. The text is as printed: a URL, or a path that may be relative.
    func open(_ text: String) {
        if let link = Link.find(text, in: folder?()) { Opener.follow(link) }
    }
    override func rightMouseUp(with event: NSEvent) { button(GHOSTTY_MOUSE_RELEASE, GHOSTTY_MOUSE_RIGHT, event) }
    override func mouseMoved(with event: NSEvent) { position(event) }
    override func mouseDragged(with event: NSEvent) { position(event) }
    override func rightMouseDragged(with event: NSEvent) { position(event) }
    override func scrollWheel(with event: NSEvent) {
        guard let surface else { return }
        let precise = event.hasPreciseScrollingDeltas
        let scale = precise ? 2.0 : 1.0
        ghostty_surface_mouse_scroll(surface, event.scrollingDeltaX * scale, event.scrollingDeltaY * scale, precise ? 1 : 0)
    }
}
