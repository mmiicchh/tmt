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
        ghostty_config_finalize(config)

        // libghostty calls these from its own threads: no captures, hop to main before AppKit.
        var runtime = ghostty_runtime_config_s(
            userdata: nil,
            supports_selection_clipboard: false,
            wakeup_cb: { _ in DispatchQueue.main.async { ghostty_app_tick(Ghostty.shared.app) } },
            action_cb: { _, _, action in
                guard action.tag == GHOSTTY_ACTION_OPEN_URL, let ptr = action.action.open_url.url else { return false }
                let raw = UnsafeRawBufferPointer(start: ptr, count: Int(action.action.open_url.len))
                guard let url = URL(string: String(decoding: raw, as: UTF8.self)) else { return false }
                DispatchQueue.main.async { NSWorkspace.shared.open(url) }
                return true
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
                    let text = String(decoding: UnsafeRawBufferPointer(start: data, count: item.len), as: UTF8.self)
                    DispatchQueue.main.async {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    }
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

    func color(_ key: String) -> NSColor? {
        var c = ghostty_config_color_s()
        guard ghostty_config_get(config, &c, key, UInt(key.utf8.count)) else { return nil }
        return NSColor(srgbRed: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: 1)
    }
}
