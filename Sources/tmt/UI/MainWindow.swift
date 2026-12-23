import AppKit
import Combine
import SwiftUI

final class MainWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let model: Model
    private let stage = NSView()                                // holds the selected tab's terminal
    private let hint = NSTextField(labelWithString: "")         // what to do when no terminal is showing
    private var terminals: [Session.ID: TerminalView] = [:]     // attached on first use, then kept
    private var watching: Set<AnyCancellable> = []
    private let ink = Ghostty.shared.color("foreground") ?? .white
    private let cup = NSButton()                                // the "Keep Mac Awake" switch
    private let boxes = NSButton()                              // arranges the tabs or not; a right click chooses how
    let notice = Notice()                                       // what the sidebar says when tmt refuses something
    private var peek: Peek!                                     // the panel that shows more of a tab under the pointer

    init(model: Model) {
        self.model = model
        let paper = Ghostty.shared.color("background") ?? .black
        window = Self.makeWindow(background: paper)
        super.init()
        window.delegate = self
        let sidebar = layOut(ink: ink)
        addButtons(at: sidebar)
        floatScrollBar(of: sidebar)
        follow()
    }

    // MARK: Building

    /// No title bar strip: the terminal runs to the top edge, and the window is dragged by the sidebar's top.
    private static func makeWindow(background: NSColor) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 760),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "tmt"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false     // MainWindow owns it
        window.backgroundColor = background
        let dark = (background.usingColorSpace(.sRGB)?.brightnessComponent ?? 0) < 0.5
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.center()
        window.setFrameAutosaveName(Profile.debug ? "debug" : "main")
        return window
    }

    private func layOut(ink: NSColor) -> NSView {
        let paper = Color(window.backgroundColor)
        let cards = Sidebar(model: model, notice: notice, ink: Color(ink), paper: paper) { [unowned self] id, top in
            if let top { peek.enter(id, at: top) } else { peek.leave(id) }
        }
        let sidebar = NSHostingView(rootView: cards.defaultAppStorage(Prefs.store))
        let rule = Rule(color: ink.withAlphaComponent(0.08))
        hint.textColor = ink.withAlphaComponent(0.45)
        hint.font = .systemFont(ofSize: 13)

        let content = window.contentView!
        for view in [sidebar, stage, hint, rule] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        let width = sidebar.widthAnchor.constraint(equalToConstant: Prefs.sidebarWidth)
        rule.onDrag = { x in
            Prefs.sidebarWidth = x
            width.constant = Prefs.sidebarWidth     // as Prefs allows it
        }
        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: content.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            width,
            rule.centerXAnchor.constraint(equalTo: sidebar.trailingAnchor),
            rule.topAnchor.constraint(equalTo: content.topAnchor),
            rule.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            rule.widthAnchor.constraint(equalToConstant: Rule.grip),
            stage.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: Rule.grip),
            stage.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stage.topAnchor.constraint(equalTo: content.topAnchor, constant: 6),
            stage.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            hint.centerXAnchor.constraint(equalTo: stage.centerXAnchor),
            hint.centerYAnchor.constraint(equalTo: stage.centerYAnchor),
        ])
        peek = Peek(model: model, ink: Color(ink), paper: paper, in: content, beside: sidebar)     // last, so above the stage
        return sidebar
    }

    /// What a right click at a point of the terminal on screen would offer; `x` and `y` are in points from the window's top left.
    func choices(atX x: CGFloat, y: CGFloat) -> [String] {
        guard let terminal = stage.subviews.first as? TerminalView else { return [] }
        let point = terminal.convert(NSPoint(x: x, y: window.frame.height - y), from: nil)
        return terminal.link(at: point).map { Opener.choices(for: $0).map(\.title) } ?? []
    }

    func peek(at name: String, top: CGFloat? = nil) throws {
        guard let tab = model.tabs.first(where: { $0.name == name }) else { throw Refusal("There is no tab named “\(name)”.") }
        peek.show(tab.id, at: top ?? 40)
    }

    /// The scroll bar floats over the gutter right of the cards. With a mouse attached macOS gives it a strip
    /// of its own, which covered the cards' edge.
    private func floatScrollBar(of sidebar: NSView) {
        func float() {
            var views = [sidebar]
            while let view = views.popLast() {
                (view as? NSScrollView)?.scrollerStyle = .overlay
                views += view.subviews
            }
        }
        // The list is built at the first layout, and macOS sets the style again when a mouse comes or goes.
        DispatchQueue.main.async(execute: float)
        NotificationCenter.default.publisher(for: NSScroller.preferredScrollerStyleDidChangeNotification)
            .receive(on: RunLoop.main).sink { _ in float() }.store(in: &watching)
    }

    /// AppKit buttons, because the title bar area treats SwiftUI content as a place to drag the window,
    /// so a SwiftUI control there never sees the click.
    private func addButtons(at sidebar: NSView) {
        let plus = NSButton(image: Self.symbol("plus", "Add session"), target: self, action: #selector(showAddMenu(_:)))
        plus.contentTintColor = ink.withAlphaComponent(0.7)
        cup.target = NSApp.delegate
        cup.action = #selector(AppDelegate.toggleAwake)
        cup.toolTip = "Keep Mac awake"
        showAwake()
        boxes.target = NSApp.delegate
        boxes.action = #selector(AppDelegate.toggleOrder)
        boxes.menu = Menus.orderMenu()
        let content = window.contentView!
        for button in [plus, cup, boxes] {
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.sendAction(on: .leftMouseDown)   // act on press, like a menu
            button.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(button)
            NSLayoutConstraint.activate([
                button.centerYAnchor.constraint(equalTo: content.topAnchor, constant: 16),
                button.widthAnchor.constraint(equalToConstant: 24),
                button.heightAnchor.constraint(equalToConstant: 24),
            ])
        }
        NSLayoutConstraint.activate([
            plus.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -6),
            cup.trailingAnchor.constraint(equalTo: plus.leadingAnchor),
            boxes.trailingAnchor.constraint(equalTo: cup.leadingAnchor),
        ])
    }

    private static func symbol(_ name: String, _ description: String) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: description)!
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))!
    }

    private func show(_ on: Bool, at button: NSButton, _ symbol: String, _ description: String) {
        button.image = Self.symbol(on ? symbol + ".fill" : symbol, description)
        button.contentTintColor = on ? .controlAccentColor : ink.withAlphaComponent(0.7)
    }

    /// The switch shows the order it turns on, lit while that order is on.
    private func show(_ order: Order, of arranged: Order) {
        let symbol = switch arranged {
        case .flat, .grouped: "rectangle.3.group"
        case .input: "keyboard"
        case .output: "text.bubble"
        }
        show(order != .flat, at: boxes, symbol, "Arrange tabs")
        boxes.toolTip = "Arrange tabs: \(arranged.title). Right-click to choose."
    }

    func showAwake() { show(Awake.on, at: cup, "cup.and.saucer", "Keep Mac awake") }

    // MARK: Following the model

    private func follow() {
        model.$selected.removeDuplicates().sink { [weak self] in self?.show($0) }.store(in: &watching)
        // A tab that left the sidebar gives up its terminal, which detaches from tmux.
        model.$tabs.sink { [weak self] tabs in
            guard let self else { return }
            terminals = terminals.filter { id, _ in tabs.contains { $0.id == id } }
        }.store(in: &watching)
        model.$shown.combineLatest(model.$selected).sink { [weak self] in self?.list($0, selected: $1) }.store(in: &watching)
        model.$order.combineLatest(model.$arranged).sink { [weak self] in self?.show($0, of: $1) }.store(in: &watching)
        // The model announces a change before making it, so read it on the next turn of the run loop.
        model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in self?.updateHint() }.store(in: &watching)
        updateHint()
    }

    private func show(_ id: Session.ID?) {
        stage.subviews.forEach { $0.removeFromSuperview() }
        guard let id else { return }
        let terminal = terminals[id] ?? attach(id)
        terminal.frame = stage.bounds
        terminal.autoresizingMask = [.width, .height]
        stage.addSubview(terminal)
        window.makeFirstResponder(terminal)
    }

    private func attach(_ id: Session.ID) -> TerminalView {
        let terminal = TerminalView(command: Tmux.attachCommand(id))
        // `tmux attach` ended, because the user detached or the session was killed: drop the
        // terminal and let the model find out whether the session is still there.
        terminal.onExit = { [weak self] in
            guard let self else { return }
            terminals[id] = nil
            if model.selected == id { model.deselect() }
            model.refresh()
        }
        terminal.onInput = { [weak self] in self?.model.input(in: id) }
        terminal.folder = { Tmux.folder(of: id) }
        terminals[id] = terminal
        return terminal
    }

    private func updateHint() {
        hint.isHidden = model.selected != nil
        hint.stringValue = !model.tmuxFound ? "tmt cannot find tmux. Install it with “brew install tmux”, or set its path in Settings."
            : model.tabs.isEmpty ? "Click + to open a tmux session." : "Select a session in the sidebar."
    }

    // MARK: The "+" menu

    @objc private func showAddMenu(_ button: NSButton) {
        let menu = NSMenu(), sessions = model.available, groups = model.availableGroups
        for session in sessions {
            let item = menu.addItem(withTitle: session.name, action: #selector(open(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = session.name
        }
        if !sessions.isEmpty { menu.addItem(.separator()) }
        for group in groups {
            let item = menu.addItem(withTitle: "All of \(group.name) (\(group.count))", action: #selector(openGroup(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = group.name
        }
        if !groups.isEmpty { menu.addItem(.separator()) }
        menu.addItem(withTitle: "New session…", action: #selector(newSession), keyEquivalent: "").target = self
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 6), in: button)
    }
    @objc private func open(_ item: NSMenuItem) {
        notice.attempt { () throws(Refusal) in try model.open(item.representedObject as! String) }
    }
    @objc private func openGroup(_ item: NSMenuItem) {
        notice.attempt { () throws(Refusal) in try model.open(group: item.representedObject as! String) }
    }
    @objc private func newSession() { Dialogs.newSession(in: model) }

    // MARK: The tabs in the Window menu

    /// The first nine tabs have ⌘1 to ⌘9.
    private func list(_ tabs: [Session], selected: Session.ID?) {
        guard let menu = NSApp.windowsMenu else { return }
        menu.items.filter { $0.action == #selector(selectTab(_:)) }.forEach(menu.removeItem)
        let first = menu.index(of: Menus.aboveTabs) + 1
        for (position, tab) in tabs.enumerated() {
            let item = NSMenuItem(title: tab.name, action: #selector(selectTab(_:)), keyEquivalent: position < 9 ? "\(position + 1)" : "")
            item.target = self
            item.representedObject = tab.name
            item.state = tab.id == selected ? .on : .off
            menu.insertItem(item, at: first + position)
        }
    }
    @objc private func selectTab(_ item: NSMenuItem) {
        notice.attempt { () throws(Refusal) in try model.select(item.representedObject as! String) }
    }

    // MARK: Window events

    // tmt is this window. Closing it quits, also while Settings is open; the tmux sessions go on.
    func windowWillClose(_ note: Notification) { NSApp.terminate(nil) }

    // The cursor is solid only while the window is key and the terminal has focus.
    func windowDidBecomeKey(_ note: Notification) { (window.firstResponder as? TerminalView)?.focus(true) }
    func windowDidResignKey(_ note: Notification) { (window.firstResponder as? TerminalView)?.focus(false) }
    /// Whether there is any point in drawing. A debug copy sits behind other windows and still
    /// has to draw, for its screenshots.
    var showing: Bool { Profile.debug || window.occlusionState.contains(.visible) }

    // A minimized or covered window stops the terminal's renderer, as a hidden tab does.
    func windowDidChangeOcclusionState(_ note: Notification) {
        (stage.subviews.first as? TerminalView)?.visible(showing)
    }
}

/// Wider than the line it draws, so that it is easy to grab.
private final class Rule: NSView {
    static let grip: CGFloat = 9
    var onDrag: ((CGFloat) -> Void)?    // gets the pointer's x in the window
    private let color: NSColor

    init(color: NSColor) {
        self.color = color
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirty: NSRect) {
        color.setFill()
        NSRect(x: bounds.midX.rounded(.down), y: 0, width: 1, height: bounds.height).fill()
    }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }   // drags also while tmt is in the background
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) { onDrag?(event.locationInWindow.x) }
}
