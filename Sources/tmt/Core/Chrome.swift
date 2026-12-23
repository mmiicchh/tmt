import Foundation

/// Chrome's profiles, as its own file lists them. A link can be opened in one of them.
enum Chrome {
    struct Profile: Equatable {
        let directory: String       // what Chrome's --profile-directory takes
        let title: String
    }

    static let stateFile = NSHomeDirectory() + "/Library/Application Support/Google/Chrome/Local State"

    /// Reads the profiles from Chrome's own file, and finds none when the file is missing or unreadable.
    /// A profile's title is its account's name, with the organization's domain when it has one: "Ada Lovelace (example.com)".
    static func profiles(in state: Data? = FileManager.default.contents(atPath: stateFile)) -> [Profile] {
        guard let state, let all = try? JSONSerialization.jsonObject(with: state) as? [String: Any],
              let cache = (all["profile"] as? [String: Any])?["info_cache"] as? [String: [String: Any]] else { return [] }
        let first = { (directory: String) in directory == "Default" ? "" : directory }
        return cache.keys.sorted { first($0) < first($1) }.map { directory in
            let info = cache[directory]!
            func text(_ key: String) -> String? { (info[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
            let name = text("gaia_name") ?? text("name") ?? directory
            let domain = text("hosted_domain").flatMap { $0 == "NO_HOSTED_DOMAIN" ? nil : $0 }
            return Profile(directory: directory, title: domain.map { "\(name) (\($0))" } ?? name)
        }
    }
}
