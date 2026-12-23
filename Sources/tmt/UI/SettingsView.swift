import AppKit
import SwiftUI

struct SettingsView: View {
    @AppStorage(Prefs.Key.tmuxPath) private var tmuxPath = ""
    @AppStorage(Prefs.Key.sessionDir) private var sessionDir = ""
    @AppStorage(Prefs.Key.previewRows) private var previewRows = Prefs.defaultRows
    @AppStorage(Prefs.Key.hideLines) private var hideLines = ""
    @AppStorage(Prefs.Key.pinLine) private var pinLine = ""
    @AppStorage(Prefs.Key.groupBy) private var groupBy = ""
    @AppStorage(Prefs.Key.groupsFirst) private var groupsFirst = ""

    private var notRegex: some View { Text("This is not a regular expression.").font(.caption).foregroundStyle(.red) }
    private func footnote(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        Form {
            Section {
                TextField("tmux", text: $tmuxPath, prompt: Text(Tmux.detected ?? "not found, enter its path"))
                if let path = Prefs.tmuxPath, !isProgram(path) {
                    Text("There is no program at \(path).").font(.caption).foregroundStyle(.red)
                }
                TextField("New sessions start in", text: $sessionDir, prompt: Text("~"))
                Stepper("Preview rows: \(previewRows)", value: $previewRows, in: Prefs.rowRange)
                TextField("Hide preview lines", text: $hideLines, prompt: Text(Prefs.defaultHidden))
                if (try? Regex(Prefs.hiddenLines)) == nil { notRegex }
                TextField("Pin line", text: $pinLine, prompt: Text(#"^(#\d+ "[^"]*")"#))
                if (try? Regex(Prefs.pinnedLine)) == nil { notRegex }
            } footer: {
                footnote("A screen line that matches “Pin line” is shown under the tab's name, in the accent color. With parentheses, only what the first pair finds is shown.")
            }
            Section {
                TextField("Auto group", text: $groupBy, prompt: Text(Groups.defaultPattern))
                if Groups.compile(groupBy) == nil { notRegex }
                TextField("Groups first", text: $groupsFirst, prompt: Text("GROUP1; GROUP2"))
            } footer: {
                footnote("While tabs are grouped, a session's group is what the first pair of parentheses finds in its name. The groups listed under “Groups first” go to the top, in that order.")
            }
            Section {
                LabeledContent("Font and colors") { Button("Open config file", action: openConfig) }
            } footer: {
                footnote("tmt reads your Ghostty config, then ~/.config/tmt/config on top of it. Both use Ghostty's syntax. Changes apply the next time tmt starts.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize()
    }

    private func isProgram(_ path: String) -> Bool {
        var folder: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &folder) && !folder.boolValue
            && FileManager.default.isExecutableFile(atPath: path)
    }

    private func openConfig() {
        let url = URL(fileURLWithPath: Prefs.configPath)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? "# tmt reads this after your Ghostty config. Same syntax, for example:\n# font-size = 14\n# theme = nord\n"
                .write(to: url, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open([url], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"),
                                configuration: NSWorkspace.OpenConfiguration())
    }
}
