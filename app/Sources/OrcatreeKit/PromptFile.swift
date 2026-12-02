import Foundation

/// A prompt file a run left behind. The library keeps them so that a session can be started again
/// with the same prompt, and the app lists them on its prompts page.
public struct PromptFile: Identifiable, Hashable, Sendable {
    public var session: String
    public var url: URL
    public var modified: Date
    /// The file's text: `/<skill> <prompt>` when the run had a mode, the prompt alone without.
    public var text: String

    public var id: URL { url }

    public init(session: String, url: URL, modified: Date, text: String) {
        self.session = session
        self.url = url
        self.modified = modified
        self.text = text
    }

    /// The skill the prompt starts with, and the prompt after it. This reads back what the
    /// library's write_prompt_file wrote.
    public var parts: (skill: String?, prompt: String) {
        let pattern = #/^/([A-Za-z0-9][A-Za-z0-9._-]*(?::[A-Za-z0-9][A-Za-z0-9._-]*)?) (.*)$/#
            .dotMatchesNewlines()
        if let match = text.wholeMatch(of: pattern) {
            return (String(match.1), String(match.2))
        }
        return (nil, text)
    }

    /// The command that starts the session again, as the library's launch runs it.
    public var restartCommand: String {
        "claude --name \(shellQuote(session)) -- \"$(cat \(shellQuote(url.path)))\""
    }

    /// The prompt files in `directory`, newest first.
    public static func load(from directory: URL, limit: Int = 200) -> [PromptFile] {
        let files = FileManager.default
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
        guard let urls = try? files.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        else { return [] }
        let found: [PromptFile] = urls.compactMap { url in
            guard url.pathExtension == "md",
                let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true,
                let text = try? String(contentsOf: url, encoding: .utf8)
            else { return nil }
            return PromptFile(
                session: url.deletingPathExtension().lastPathComponent, url: url,
                modified: values.contentModificationDate ?? .distantPast,
                text: text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return Array(found.sorted { $0.modified > $1.modified }.prefix(limit))
    }
}
