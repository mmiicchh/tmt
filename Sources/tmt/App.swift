import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = Model()
    private(set) var main: MainWindow!
    private var socket: LineSocket?
    private var previous: NSRunningApplication?     // the app that was in front before tmt

    func applicationDidFinishLaunching(_ note: Notification) {
        model.sync()        // find last run's tabs before the window shows them
        Awake.restore()
        NSApp.mainMenu = Menus.main()       // before the window, which lists its tabs in the Window menu
        main = MainWindow(model: model)

        // Keep the previews moving, but only while someone can see them.
        let tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [unowned self] _ in
            if main.showing { model.refresh() }
        }
        tick.tolerance = 0.2
        model.refresh()

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [unowned self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app != .current { previous = app }
        }

        var control = Control(model: model)
        control.add([Activate.self], on: self)
        if Profile.debug { control.add(Debug.commands, on: self) }
        socket = LineSocket(path: Profile.socketPath) { [control] in control.answer($0) }
        present(main.window)
    }

    /// A debug copy stays out of the user's way: behind the other windows, without the keyboard.
    func present(_ window: NSWindow) {
        guard !Profile.debug else { return window.orderBack(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Back to the app that was in front before tmt, and so to its desktop: macOS follows an app to its windows.
    func stepBack() {
        guard let previous, !previous.isTerminated else { return NSApp.hide(nil) }
        NSApp.yieldActivation(to: previous)
        previous.activate()
    }

    // MARK: Menu actions

    @objc func showAbout() {
        let credits = NSAttributedString(
            string: "A terminal whose tabs are tmux sessions.\nInspired by Vesta. The terminal engine is libghostty.",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    private lazy var settings: NSWindow = {
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView().defaultAppStorage(Prefs.store)))
        window.title = "Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }()
    @objc func showSettings() { present(settings) }

    @objc func toggleAwake() {
        Awake.on.toggle()
        main.showAwake()
    }

    @objc func toggleOrder() { model.toggleOrder() }
    @objc func chooseOrder(_ item: NSMenuItem) { model.arrange(by: item.representedObject as! Order) }
}

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleAwake) { item.state = Awake.on ? .on : .off }
        if item.action == #selector(toggleOrder) { item.state = model.order == .flat ? .off : .on }
        if item.action == #selector(chooseOrder) { item.state = item.representedObject as? Order == model.arranged ? .on : .off }
        return true
    }
}

/// What a second launch asks of the first. With `toggle`, a tmt already in front steps back, as a hotkey wants.
struct Activate: Command {
    static let op = "activate"
    let toggle: Bool?
    func run(on app: AppDelegate) { toggle == true && NSApp.isActive ? app.stepBack() : app.present(app.main.window) }
}
