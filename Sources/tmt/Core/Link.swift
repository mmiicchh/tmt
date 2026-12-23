import Foundation

/// Something a session printed that can be opened: a web address, or a file or folder that exists.
enum Link: Equatable {
    case url(URL)
    case file(String)       // the whole path of a file or folder that is there

    /// Finds the link in a piece of text. A relative path starts at `folder`, which is asked for only then.
    /// Text counts as a path only when a file is there, so that ordinary words are not taken for files.
    static func find(_ text: String, in folder: @autoclosure () -> String?, exists: (String) -> Bool = FileManager.default.fileExists) -> Link? {
        lazy var start = folder()
        func path(_ text: String) -> String? {
            // A path has a folder or an extension. A bare word is not one, even when a file has its name: "tests", "~".
            guard text.firstMatch(of: #/\w\/|\/\w|\w\.\w/#) != nil else { return nil }
            if text.hasPrefix("/") { return (text as NSString).standardizingPath }
            if text == "~" || text.hasPrefix("~/") { return (text as NSString).expandingTildeInPath }
            return start.map { (($0 as NSString).appendingPathComponent(text) as NSString).standardizingPath }
        }
        let text = text.trimmingCharacters(in: .whitespaces)
        if text.firstMatch(of: #/^([A-Za-z][A-Za-z0-9+.\-]*:\/\/|(mailto|tel|sms|magnet|news|file):)\S+$/#) != nil {
            // A file: link is the file it names, so that it is treated as any other path.
            guard let url = URL(string: text), url.isFileURL else { return URL(string: text).map(Link.url) }
            return exists(url.path) ? .file(url.path) : nil
        }
        // The terminal may hand over more than the path: the words after it, a quote or bracket around
        // it, the line number a compiler adds. Try the longest reading first.
        let words = text.split(separator: " ", omittingEmptySubsequences: false)
        for count in (1...words.count).reversed() {
            let whole = words.prefix(count).joined(separator: " ")
            let bare = String(whole.replacing(#/^["'`(\[{<]+/#, with: "").replacing(#/["'`)\]}>,;.:]+$/#, with: ""))
            for candidate in [whole, bare, bare.replacing(#/(:\d+)+$/#, with: "")] {
                if let path = path(candidate), exists(path) { return .file(path) }
            }
        }
        return nil
    }

}
