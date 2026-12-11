import Foundation

/// An environment variable the library reads, which the settings window can set. The README's
/// Environment table lists the same ones.
public struct EnvironmentSetting: Identifiable, Hashable, Sendable {
    public var name: String
    public var label: String
    /// What the library does when the variable isn't set.
    public var fallback: String
    public var help: String

    public var id: String { name }

    public static let defaultProject = EnvironmentSetting(
        name: "ORCATREE_DEFAULT_PROJECT", label: "default project", fallback: "none",
        help: "The project the window opens on.")

    public static let all: [EnvironmentSetting] = [
        defaultProject,
        EnvironmentSetting(
            name: "ORCATREE_NAMING_MODEL", label: "naming model", fallback: "haiku",
            help: "The model that names branches for Claude runs."),
        EnvironmentSetting(
            name: "ORCATREE_CODEX_NAMING_MODEL", label: "codex naming model", fallback: "gpt-6-luna",
            help: "The model that names branches for Codex runs."),
        EnvironmentSetting(
            name: "ORCATREE_NAMING_TIMEOUT", label: "naming timeout", fallback: "30",
            help: "Seconds to wait for the branch name."),
        EnvironmentSetting(
            name: "ORCATREE_SETUP_TIMEOUT", label: "setup timeout", fallback: "60",
            help: "Seconds to wait for Orca to copy the .worktreeinclude files."),
        EnvironmentSetting(
            name: "XDG_CONFIG_HOME", label: "config home", fallback: "~/.config",
            help: "Your modes are in orcatree/config.yaml under this folder."),
        EnvironmentSetting(
            name: "XDG_STATE_HOME", label: "state home", fallback: "~/.local/state",
            help: "Prompt files and drafts are kept in orcatree under this folder."),
        EnvironmentSetting(
            name: "CLAUDE_CONFIG_DIR", label: "claude config", fallback: "~/.claude",
            help: "Where your skills, commands, plugins and sessions are."),
    ]
}

/// What the app remembers between launches: the settings, and the project you last used.
struct Preferences {
    let defaults: UserDefaults

    private static let environmentKey = "environment"
    private static let projectKey = "lastProject"

    /// The variables set in the settings window. A variable that isn't here keeps the value your
    /// shell gives it.
    var environment: [String: String] {
        get { (defaults.dictionary(forKey: Self.environmentKey) as? [String: String]) ?? [:] }
        nonmutating set { defaults.set(newValue, forKey: Self.environmentKey) }
    }

    var lastProject: String? {
        get { defaults.string(forKey: Self.projectKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.projectKey) }
    }
}
