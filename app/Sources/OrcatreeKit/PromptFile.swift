import Foundation

/// A prompt file a run left behind. The library keeps them so that a session can be started again
/// with the same prompt, and the app lists them on its prompts page.
public struct PromptFile: Identifiable, Hashable, Sendable {
    public var session: String
    public var url: URL
    public var modified: Date
    /// The file's text: `/<skill> <prompt>` when the run had a mode, the prompt alone without.
    /// When a Claude run had images, the paths of their copies are listed after it.
    public var text: String
    private var launchCommand: String?
    /// The image copies in the session's folder. Codex runs get their images as attachments, so
    /// their prompt files don't list them, and these are the run's images.
    private var folderImages: [String]

    public var id: URL { url }

    public init(
        session: String, url: URL, modified: Date, text: String, launchCommand: String? = nil,
        folderImages: [String] = []
    ) {
        self.session = session
        self.url = url
        self.modified = modified
        self.text = text
        self.launchCommand = launchCommand
        self.folderImages = folderImages
    }

    /// The line the library's write_prompt_file puts between the prompt and its images.
    static let imagesHeading = "\n\nAttached images:\n"

    /// The text without the list of images after it.
    public var promptText: String {
        splitImages.text
    }

    /// The copies the run made of its images, as absolute paths: the ones listed after the
    /// prompt, or without a list, the ones in the session's folder.
    public var images: [String] {
        splitImages.images
    }

    private var splitImages: (text: String, images: [String]) {
        guard let heading = text.range(of: Self.imagesHeading, options: .backwards) else {
            return (text, folderImages)
        }
        let images = text[heading.upperBound...].split(separator: "\n").map(String.init)
        // A prompt can say "Attached images:" itself. It's only the list when every line after it
        // is a path.
        guard !images.isEmpty, images.allSatisfy({ $0.hasPrefix("/") }) else { return (text, folderImages) }
        return (String(text[..<heading.lowerBound]), images)
    }

    /// The skill the prompt starts with, the prompt after it, and the images listed after that.
    /// This reads back what the library's write_prompt_file wrote.
    public var parts: (skill: String?, prompt: String, images: [String]) {
        let (text, images) = splitImages
        guard let leading = text.leadingSkill else { return (nil, text, images) }
        return (leading.skill, leading.rest, images)
    }

    /// The command that starts the session again, as the library's launch ran it. Prompt files
    /// from before the library saved that command get Claude's launch without its model or effort.
    public var restartCommand: String {
        launchCommand ?? "claude --name \(shellQuote(session)) -- \"$(cat \(shellQuote(url.path)))\""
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
            let folder = url.deletingPathExtension()
            let launchCommand = try? String(
                contentsOf: folder.appendingPathComponent("launch-command"), encoding: .utf8
            ).trimmingCharacters(in: .newlines)
            return PromptFile(
                session: folder.lastPathComponent, url: url,
                modified: values.contentModificationDate ?? .distantPast,
                text: text.trimmingCharacters(in: .whitespacesAndNewlines), launchCommand: launchCommand,
                folderImages: images(in: folder))
        }
        return Array(found.sorted { $0.modified > $1.modified }.prefix(limit))
    }

    /// The image copies in a session's folder, in the order they were given. The library names
    /// them by number: 1.png, 2.jpg and so on.
    static func images(in folder: URL) -> [String] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        let numbered: [(Int, String)] = names.compactMap { name in
            let parts = name.split(separator: ".", maxSplits: 1)
            guard parts.count == 2, let number = Int(parts[0]), number > 0 else { return nil }
            return (number, folder.appendingPathComponent(name).path)
        }
        return numbered.sorted { $0.0 < $1.0 }.map(\.1)
    }
}
