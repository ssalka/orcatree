import Foundation

/// A request saved to run later: the prompt, and every option the window had set for it. The app
/// keeps each draft as a JSON file in the drafts folder, which the bridge's doctor reports, and
/// lists them on its prompts page.
public struct Draft: Identifiable, Equatable, Sendable {
    public var url: URL
    public var request: RunRequest
    /// When the draft was last saved.
    public var saved: Date

    public var id: URL { url }

    public init(url: URL, request: RunRequest, saved: Date) {
        self.url = url
        self.request = request
        self.saved = saved
    }

    /// The drafts in `directory`, newest first. A file that doesn't read as a draft is skipped.
    public static func load(from directory: URL) -> [Draft] {
        scan(directory).drafts
    }

    /// Every image the drafts in `directory` have. When a draft's file can't be read, or the
    /// folder can't be listed, this is nil: the images only that draft has would look unused.
    /// There are no drafts until the first is saved, so a folder that isn't there has none.
    public static func images(in directory: URL) -> Set<String>? {
        let scan = scan(directory)
        guard scan.complete else { return nil }
        return Set(scan.drafts.flatMap(\.request.images))
    }

    /// The drafts that could be read, and whether that was all of them.
    private static func scan(_ directory: URL) -> (drafts: [Draft], complete: Bool) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        } catch CocoaError.fileReadNoSuchFile {
            return ([], true)
        } catch {
            return ([], false)
        }
        var complete = true
        let found: [Draft] = urls.compactMap { url in
            guard url.pathExtension == "json",
                let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true
            else { return nil }
            guard let data = try? Data(contentsOf: url),
                let contents = try? JSONDecoder().decode(Contents.self, from: data)
            else {
                complete = false
                return nil
            }
            return Draft(
                url: url, request: contents.request, saved: values.contentModificationDate ?? .distantPast)
        }
        return (found.sorted { $0.saved > $1.saved }, complete)
    }

    /// Writes the request to the file of the draft it replaces, or to a new file in `directory`
    /// when it replaces none.
    public static func save(_ request: RunRequest, replacing draft: Draft? = nil, in directory: URL) throws -> Draft {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = draft?.url ?? directory.appendingPathComponent("\(UUID().uuidString.lowercased()).json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(Contents(request)).write(to: url, options: .atomic)
        return Draft(url: url, request: request, saved: .now)
    }

    /// The file's members. An option that isn't set is left out, and a missing member reads as
    /// an option that isn't set.
    private struct Contents: Codable {
        var prompt: String?
        var project: String?
        var mode: String?
        var skill: String?
        var issue: String?
        var branch: String?
        var base: String?
        var model: String?
        var effort: String?
        var images: [String]?
        var background: Bool?
        var parent: Worktree?

        init(_ request: RunRequest) {
            prompt = request.prompt.nonEmpty
            project = request.project
            mode = request.mode
            // The other key can be on with no skill typed yet, so an empty skill is kept.
            skill = request.skill
            issue = request.issue.nonEmpty
            branch = request.branch.nonEmpty
            base = request.base.nonEmpty
            model = request.model.nonEmpty
            effort = request.effort.nonEmpty
            images = request.images.isEmpty ? nil : request.images
            background = request.background ? true : nil
            parent = request.parent
        }

        var request: RunRequest {
            var request = RunRequest()
            request.prompt = prompt ?? ""
            request.project = project
            request.start = mode.map(RunRequest.Start.mode) ?? skill.map(RunRequest.Start.skill)
            request.issue = issue ?? ""
            request.branch = branch ?? ""
            request.base = base ?? ""
            request.model = model ?? ""
            request.effort = effort ?? ""
            request.images = images ?? []
            request.background = background ?? false
            request.parent = parent
            return request
        }
    }
}

extension String {
    fileprivate var nonEmpty: String? {
        isEmpty ? nil : self
    }
}
