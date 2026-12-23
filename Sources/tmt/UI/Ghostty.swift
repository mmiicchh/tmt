import AppKit
import GhosttyKit

/// The one libghostty app for the process. Fonts and colors come from the user's Ghostty config, then
/// from tmt's own config file on top.
final class Ghostty {
    static let shared = Ghostty()
    let app: ghostty_app_t
    private let config: ghostty_config_t

    private init() {
        // libghostty finds the xterm-ghostty terminfo (which tmux needs) and named themes next to
        // its resources dir: inside tmt.app, or in the repo when started with `swift run`.
        let resources = [Bundle.main.resourcePath, FileManager.default.currentDirectoryPath + "/Resources"]
            .compactMap { $0.map { $0 + "/ghostty" } }.first { FileManager.default.fileExists(atPath: $0) }
        if let resources { setenv("GHOSTTY_RESOURCES_DIR", resources, 1) }
        ghostty_init(UInt(CommandLine.argc), CommandLine.unsafeArgv)
        config = ghostty_config_new()
        ghostty_config_load_default_files(config)
        if FileManager.default.fileExists(atPath: Prefs.configPath) { ghostty_config_load_file(config, Prefs.configPath) }
        ghostty_config_load_recursive_files(config)     // files named by `config-file` lines
        // The engine says what link is under the pointer only with previews on, and a right click asks it.
        let own = NSTemporaryDirectory() + "tmt-own-config"
        if (try? "link-previews = true\n".write(toFile: own, atomically: true, encoding: .utf8)) != nil { ghostty_config_load_file(config, own) }
        ghostty_config_finalize(config)

        // libghostty calls these from its own threads: no captures, hop to main before AppKit.
        var runtime = ghostty_runtime_config_s(
            userdata: nil,
            supports_selection_clipboard: false,
            wakeup_cb: { _ in DispatchQueue.main.async { ghostty_app_tick(Ghostty.shared.app) } },
            action_cb: { _, target, action in
                guard target.tag == GHOSTTY_TARGET_SURFACE, let view = ghostty_surface_userdata(target.target.surface) else { return false }
                switch action.tag {
                case GHOSTTY_ACTION_MOUSE_OVER_LINK:
                    // Told while the view moves the pointer, which it does on the main thread. No link is an empty text.
                    guard Thread.isMainThread else { return false }
                    let link = Ghostty.text(action.action.mouse_over_link.url, action.action.mouse_over_link.len)
                    TerminalView.live(view)?.hovered = link.isEmpty ? nil : link
                    return true
                case GHOSTTY_ACTION_OPEN_URL:
                    let link = Ghostty.text(action.action.open_url.url, action.action.open_url.len)
                    DispatchQueue.main.async { TerminalView.live(view)?.open(link) }
                    return true
                default:
                    return false
                }
            },
            // Paste goes through TerminalView.paste, so a program asking to read the clipboard gets no.
            read_clipboard_cb: { _, _, _, _, _, _ in GHOSTTY_CLIPBOARD_READ_UNAVAILABLE },
            confirm_read_clipboard_cb: { view, _, state, _ in
                guard let view else { return }
                DispatchQueue.main.async { TerminalView.live(view)?.denyClipboard(state) }
            },
            write_clipboard_cb: { _, location, content, count, _ in
                guard location == GHOSTTY_CLIPBOARD_STANDARD, let content else { return }
                for item in UnsafeBufferPointer(start: content, count: count) {
                    guard let mime = item.mime, String(cString: mime) == "text/plain", let data = item.data else { continue }
                    let text = Ghostty.text(data, item.len)
                    DispatchQueue.main.async { Opener.copy(text) }
                    return
                }
            },
            // The terminal's command ended.
            close_surface_cb: { view, _ in
                guard let view else { return }
                DispatchQueue.main.async { TerminalView.live(view)?.onExit?() }
            }
        )
        app = ghostty_app_new(&runtime, config)
    }

    /// The engine's text is bytes and their count, and is the engine's to free: copied here.
    static func text(_ start: UnsafePointer<CChar>?, _ count: some BinaryInteger) -> String {
        String(decoding: UnsafeRawBufferPointer(start: start, count: Int(count)), as: UTF8.self)
    }

    func color(_ key: String) -> NSColor? {
        var c = ghostty_config_color_s()
        guard ghostty_config_get(config, &c, key, UInt(key.utf8.count)) else { return nil }
        return NSColor(srgbRed: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: 1)
    }
}
