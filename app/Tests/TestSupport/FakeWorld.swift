import Foundation
import OrcatreeKit

/// A temp folder set up like the bats tests' (see test/helpers.bash): the fake orca and claude
/// from test/fakes come first on PATH, and HOME, XDG_* and CLAUDE_CONFIG_DIR point inside it. So
/// a bridge made here never touches the real Orca or Claude.
public final class FakeWorld {
    public let root: URL
    public let repository: URL
    public var environment: [String: String]

    public init(sourceFile: String = #filePath) throws {
        // app/Tests/TestSupport/FakeWorld.swift is four levels below the repo's root.
        var repository = URL(fileURLWithPath: sourceFile)
        for _ in 0..<4 { repository.deleteLastPathComponent() }
        self.repository = repository

        let files = FileManager.default
        let made = files.temporaryDirectory.appendingPathComponent("orcatree-tests-\(UUID().uuidString)")
        try files.createDirectory(at: made, withIntermediateDirectories: true)
        // The fake orca compares paths with `pwd -P`, so the root has to be the physical path.
        // URL's own symlink resolving drops the /private that macOS temp folders start with.
        guard let physical = realpath(made.path, nil) else { throw CocoaError(.fileNoSuchFile) }
        root = URL(fileURLWithPath: String(cString: physical))
        free(physical)

        for folder in [
            "log", "state", "home", "tmp", "elsewhere", "workspaces/feature-x", "repos/pied-piper",
            "repos/aviato-ios-app", "repos/aviato-web",
        ] {
            try files.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        for log in ["orca.log", "claude.log", "codex.log"] {
            files.createFile(atPath: root.appendingPathComponent("log/\(log)").path, contents: nil)
        }

        let home = root.appendingPathComponent("home").path
        let inherited = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
        environment = [
            "PATH": "\(repository.path)/test/fakes:\(inherited):/opt/homebrew/bin:/usr/local/bin",
            "FAKE_ROOT": root.path,
            "FAKE_FIXTURES": repository.appendingPathComponent("test/fixtures").path,
            "FAKE_LOG_DIR": root.appendingPathComponent("log").path,
            "FAKE_STATE": root.appendingPathComponent("state").path,
            "HOME": home,
            "XDG_CONFIG_HOME": "\(home)/.config",
            "XDG_STATE_HOME": "\(home)/.local/state",
            "CLAUDE_CONFIG_DIR": "\(home)/.claude",
            "TMPDIR": root.appendingPathComponent("tmp").path,
        ]
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    public var bridge: Bridge {
        Bridge(script: repository.appendingPathComponent("libexec/orcatree-bridge"), environment: environment)
    }

    /// Installs the fixture config, whose modes are --grill and --proto, and their skills.
    public func installModes() throws {
        let files = FileManager.default
        let config = URL(fileURLWithPath: environment["XDG_CONFIG_HOME"]!).appendingPathComponent("orcatree")
        try files.createDirectory(at: config, withIntermediateDirectories: true)
        try files.copyItem(
            at: repository.appendingPathComponent("test/fixtures/config/user.yaml"),
            to: config.appendingPathComponent("config.yaml"))
        for skill in ["grill-me", "prototype"] {
            let folder = URL(fileURLWithPath: environment["CLAUDE_CONFIG_DIR"]!)
                .appendingPathComponent("skills/\(skill)")
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            files.createFile(atPath: folder.appendingPathComponent("SKILL.md").path, contents: nil)
        }
    }

    /// The orca calls the fake logged for a subcommand such as "worktree create", each as its
    /// arguments.
    public func orcaCalls(_ subcommand: String) throws -> [[String]] {
        let log = try String(contentsOf: root.appendingPathComponent("log/orca.log"), encoding: .utf8)
        let words = subcommand.split(separator: " ").map(String.init)
        return try log.split(separator: "\n").compactMap { line in
            let call = try JSONDecoder().decode([String].self, from: Data(line.utf8))
            return Array(call.prefix(words.count)) == words ? call : nil
        }
    }

    public var promptFolder: URL {
        URL(fileURLWithPath: environment["XDG_STATE_HOME"]!).appendingPathComponent("orcatree/prompts")
    }
}
