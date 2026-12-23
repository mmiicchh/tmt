import AppKit
import UniformTypeIdentifiers

/// What tmt does with a link from a terminal. A debug copy does none of it: it must not open windows.
enum Opener {
    static func open(_ link: Link) {
        guard !Profile.debug else { return }
        switch link {
        case .url(let url): NSWorkspace.shared.open(url)
        case .file(let path): NSWorkspace.shared.open(URL(fileURLWithPath: path))
        }
    }

    /// A click on a path opens what can only be looked at. Anything else is shown in Finder: a terminal
    /// prints text from anywhere, and opening a program, a script or a profile of Terminal runs it.
    static func follow(_ link: Link) {
        if case .file(let path) = link, !shows(path) { reveal(path) } else { open(link) }
    }

    /// A folder, or text, a picture, sound, film or a PDF that is neither a script nor marked as a program.
    static func shows(_ path: String) -> Bool {
        guard let type = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.contentTypeKey]).contentType else { return false }
        if type.conforms(to: .folder) { return true }
        let looks = [UTType.text, .image, .audiovisualContent, .pdf].contains { type.conforms(to: $0) }
        return looks && !type.conforms(to: .script) && !FileManager.default.isExecutableFile(atPath: path)
    }

    static func reveal(_ path: String) {
        guard !Profile.debug else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static var chrome: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") }

    /// A second launch of Chrome hands the link to the one that runs, which opens it in that profile's window.
    static func open(_ url: URL, inChrome profile: Chrome.Profile) {
        guard !Profile.debug, let chrome else { return }
        let how = NSWorkspace.OpenConfiguration()
        how.arguments = ["--profile-directory=\(profile.directory)", url.absoluteString]
        how.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: chrome, configuration: how)
    }

    /// The items of the menu for a link. A debug copy cannot show the menu, so it reports their titles.
    static func choices(for link: Link) -> [(title: String, run: () -> Void)] {
        switch link {
        case .file(let path):
            return [("Open", { open(link) }), ("Reveal in Finder", { reveal(path) }), ("Copy Path", { copy(path) })]
        case .url(let url):
            // A choice of profile only when there is one to make.
            let profiles = chrome == nil ? [] : Chrome.profiles()
            let inChrome = profiles.count < 2 ? [] : profiles.map { profile in
                (title: "Open in Chrome: \(profile.title)", run: { open(url, inChrome: profile) })
            }
            return [("Open Link", { open(link) })] + inChrome + [("Copy Link", { copy(url.absoluteString) })]
        }
    }

    static func menu(for link: Link) -> NSMenu {
        let menu = NSMenu()
        for choice in choices(for: link) {
            let item = menu.addItem(withTitle: choice.title, action: #selector(Choice.fire), keyEquivalent: "")
            let target = Choice(choice.run)
            item.target = target
            item.representedObject = target     // the item's target is weak
        }
        return menu
    }

    private final class Choice: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
        @objc func fire() { run() }
    }
}
