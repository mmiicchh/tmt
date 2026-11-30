import AppKit

enum Dialogs {
    static func newSession(in model: Model) {
        let offered = (Prefs.offeredDir as NSString).abbreviatingWithTildeInPath
        ask("New tmux session", button: "Create", folder: offered) { name, folder throws(Refusal) in try model.new(name, in: folder) }
    }

    static func rename(_ name: String, in model: Model) {
        ask("Rename “\(name)”", button: "Rename", initial: name) { new, _ throws(Refusal) in try model.rename(name, to: new) }
    }

    static func kill(_ name: String, in model: Model) throws(Refusal) {
        let alert = alert("Kill session “\(name)”?", "tmux stops every program running in it.", buttons: "Kill", "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { try model.kill(name) }
    }

    /// Asks again, showing why the last answer was refused, until one is accepted or the user cancels.
    private static func ask(_ title: String, button: String, initial: String = "", folder: String? = nil,
                            use: (String, String?) throws(Refusal) -> Void) {
        var problem = "", name = initial, folder = folder
        while true {
            let alert = alert(title, problem, buttons: button, "Cancel")
            let field = NSTextField(frame: NSRect(x: 0, y: folder == nil ? 0 : 34, width: 300, height: 24))
            field.placeholderString = "session name"
            field.stringValue = name
            let place = NSTextField(frame: NSRect(x: 0, y: 0, width: 208, height: 24)), chooser = Chooser(place)
            let form = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: folder == nil ? 24 : 58))
            form.addSubview(field)
            if let folder {
                place.placeholderString = "starts in"
                place.stringValue = folder
                let choose = NSButton(title: "Choose…", target: chooser, action: #selector(Chooser.choose))
                choose.frame = NSRect(x: 210, y: -4, width: 94, height: 32)
                form.addSubview(place)
                form.addSubview(choose)
                field.nextKeyView = place
            }
            alert.accessoryView = form
            alert.window.initialFirstResponder = field
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            name = field.stringValue
            if folder != nil { folder = place.stringValue }
            do { return try use(name, folder) } catch { problem = error.message }
        }
    }

    private final class Chooser: NSObject {
        private let field: NSTextField
        init(_ field: NSTextField) { self.field = field }

        @objc func choose() {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.directoryURL = URL(fileURLWithPath: (field.stringValue as NSString).expandingTildeInPath)
            if panel.runModal() == .OK, let url = panel.url { field.stringValue = (url.path as NSString).abbreviatingWithTildeInPath }
        }
    }

    private static func alert(_ title: String, _ text: String, buttons: String...) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        buttons.forEach { alert.addButton(withTitle: $0) }
        return alert
    }
}
