import Foundation

/// What the window asks for: the prompt and the options, as the command line has them.
public struct RunRequest: Equatable, Sendable {
    public var prompt = ""
    /// The project's id. The command line also takes a name, but an id can't be ambiguous.
    public var project: String?
    /// A mode's name. Only one of a mode and a skill can start a run.
    public var mode: String?
    public var skill = ""
    public var issue = ""
    public var branch = ""
    public var base = ""
    public var model = ""
    public var effort = ""
    /// --bg: don't switch Orca to the new worktree.
    public var background = false
    /// --child: the worktree to nest the new one under.
    public var parent: Worktree?

    public init() {}

    /// The options as command line arguments, without the prompt, which goes on stdin.
    public var arguments: [String] {
        arguments(project: project)
    }

    private func arguments(project: String?) -> [String] {
        var arguments: [String] = []
        if let project {
            arguments += ["--project", project]
        }
        if let mode {
            arguments.append("--\(mode)")
        } else if !skill.trimmed.isEmpty {
            arguments += ["--skill", skill.trimmed]
        }
        for (flag, value) in [
            ("--issue", issue), ("--branch", branch), ("--base", base), ("--model", model),
            ("--effort", effort),
        ] where !value.trimmed.isEmpty {
            arguments += [flag, value.trimmed]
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
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
