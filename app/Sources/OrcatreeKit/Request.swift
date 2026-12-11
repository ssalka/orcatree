import Foundation

/// What the window asks for: the prompt and the options, as the command line has them.
public struct RunRequest: Equatable, Sendable {
    public var prompt = ""
    /// The project's id. The command line also takes a name, but an id can't be ambiguous.
    public var project: String?
    /// What starts the prompt with a skill. Nil sends the prompt as it is.
    public var start: Start?
    public var issue = ""
    public var branch = ""
    public var base = ""
    public var model = ""
    public var effort = ""
    /// --image: the images the agent sees with the prompt, as paths. The app's are copies in its
    /// image folder (see `PromptImages`).
    public var images: [String] = []
    /// --bg: don't switch Orca to the new worktree.
    public var background = false
    /// --child: the worktree to nest the new one under.
    public var parent: Worktree?

    public init() {}

    public var usesCodex: Bool {
        model == "codex" || model.hasPrefix("codex:")
    }

    public var agentCommand: String { usesCodex ? "codex" : "claude" }

    /// What can start the prompt with a skill. The command line takes a mode's flag or --skill,
    /// but not both, because only one slash command can start the prompt.
    public enum Start: Equatable, Sendable {
        /// A mode, by name.
        case mode(String)
        /// --skill: a skill you haven't made a mode for, as it's typed.
        case skill(String)
    }

    /// The mode's name, when a mode starts the prompt.
    public var mode: String? {
        if case .mode(let name) = start { return name }
        return nil
    }

    /// The skill --skill starts the prompt with, as it's typed.
    public var skill: String? {
        if case .skill(let name) = start { return name }
        return nil
    }

    /// The options as command line arguments, without the prompt, which goes on stdin.
    public var arguments: [String] {
        arguments(project: project)
    }

    private func arguments(project: String?) -> [String] {
        var arguments: [String] = []
        if let project {
            arguments += ["--project", project]
        }
        switch start {
        case .mode(let name):
            arguments.append("--\(name)")
        case .skill(let name) where !name.trimmed.isEmpty:
            arguments += ["--skill", name.trimmed]
        default:
            break
        }
        for (flag, value) in [
            ("--issue", issue), ("--branch", branch), ("--base", base), ("--model", model),
            ("--effort", effort),
        ] where !value.trimmed.isEmpty {
            arguments += [flag, value.trimmed]
        }
        for image in images {
            arguments += ["--image", image]
        }
        if background {
            arguments.append("--bg")
        }
        if parent != nil {
            arguments.append("--child")
        }
        return arguments
    }

    /// The folder the bridge has to run in: --child nests the worktree under the worktree of
    /// that folder.
    public var directory: URL? {
        parent.map { URL(fileURLWithPath: $0.path) }
    }

    /// The same request as a command to type. `projectName` stands in for the id when it's
    /// given, because it reads better and the command line matches names.
    public func commandLine(projectName: String? = nil) -> String {
        var words = ["orcatree"] + arguments(project: projectName ?? project)
        if !prompt.trimmed.isEmpty {
            // After `--`, a prompt that starts with a dash isn't taken for an option.
            if prompt.trimmed.hasPrefix("-") { words.append("--") }
            words.append(prompt.trimmed)
        }
        let command = words.enumerated()
            .map { $0.offset == 0 ? $0.element : shellQuote($0.element) }
            .joined(separator: " ")
        guard let parent else { return command }
        return "cd \(shellQuote(parent.path)) && \(command)"
    }
}

/// Quotes a word so that zsh, bash or fish read it back as one argument, the way the library's
/// `shell_quote` does: plain words stay as they are, and the rest go in single quotes.
public func shellQuote(_ word: String) -> String {
    let plain = CharacterSet(charactersIn:
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_@%+=:,./-")
    if !word.isEmpty, word.unicodeScalars.allSatisfy(plain.contains) {
        return word
    }
    return "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

/// Joins arguments into one command line.
public func shellWords(_ words: [String]) -> String {
    words.map(shellQuote).joined(separator: " ")
}

extension String {
    /// The skill the text starts with as a slash command, and the text after it. The library's
    /// write_prompt_file puts a mode's skill in front of the prompt the same way.
    public var leadingSkill: (skill: String, rest: String)? {
        let pattern = #/^/([A-Za-z0-9][A-Za-z0-9._-]*(?::[A-Za-z0-9][A-Za-z0-9._-]*)?)(?:\s(.*))?$/#
            .dotMatchesNewlines()
        guard let match = wholeMatch(of: pattern) else { return nil }
        return (String(match.1), match.2.map(String.init) ?? "")
    }

    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
