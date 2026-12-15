import Foundation

// What libexec/orcatree-bridge prints, one JSON object per line. The bridge's header describes
// the commands and events. These types only decode them.

/// The steps of a run, in order. A dry run stops after `names`.
public enum Step: String, CaseIterable, Codable, Sendable {
    case dependencies, project, mode, issue, names, worktree, setup, launch

    /// The steps a dry run goes through.
    public static let planned: [Step] = [.dependencies, .project, .mode, .issue, .names]
}

public struct Dependency: Decodable, Equatable, Identifiable, Sendable {
    public var name: String
    public var path: String?
    public var problem: String?

    public var id: String { name }

    public init(name: String, path: String? = nil, problem: String? = nil) {
        self.name = name
        self.path = path
        self.problem = problem
    }
}

public enum OrcaState: String, Decodable, Sendable {
    case running, stopped, unknown
}

public struct Doctor: Decodable, Equatable, Sendable {
    public var version: String
    public var dependencies: [Dependency]
    public var orca: OrcaState
    public var userConfig: String
    public var promptDir: String
    /// Where the app keeps its drafts, next to the prompt files.
    public var draftDir: String
    /// Where the app keeps the images dropped or pasted on its prompt, until a run copies them.
    public var imageDir: String
    public var defaultProject: String?

    public init(
        version: String, dependencies: [Dependency], orca: OrcaState, userConfig: String,
        promptDir: String, draftDir: String, imageDir: String, defaultProject: String? = nil
    ) {
        self.version = version
        self.dependencies = dependencies
        self.orca = orca
        self.userConfig = userConfig
        self.promptDir = promptDir
        self.draftDir = draftDir
        self.imageDir = imageDir
        self.defaultProject = defaultProject
    }

    public func missingTool(for agent: String) -> Dependency? {
        dependencies.first {
            $0.problem != nil && ($0.name == agent || ($0.name != "claude" && $0.name != "codex"))
        }
    }

    /// The first thing that would stop a run with the default agent.
    public var problem: String? {
        missingTool(for: "claude")?.problem
    }
}

public struct Project: Decodable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    /// The project's checkout on this machine. A project without one can't start a run.
    public var path: String?

    public init(id: String, name: String, path: String? = nil) {
        self.id = id
        self.name = name
        self.path = path
    }
}

public struct ProjectList: Decodable, Equatable, Sendable {
    public var projects: [Project]
    /// The project a run would use without --project.
    public var `default`: String?

    public init(projects: [Project], default: String? = nil) {
        self.projects = projects
        self.default = `default`
    }
}

public struct Mode: Decodable, Identifiable, Hashable, Sendable {
    public var name: String
    public var skill: String
    public var prefix: String
    /// The config file that defines the mode.
    public var file: String
    /// True when the repo's mode replaces one of the same name in your config.
    public var replaces: Bool

    public var id: String { name }

    public init(name: String, skill: String, prefix: String, file: String, replaces: Bool = false) {
        self.name = name
        self.skill = skill
        self.prefix = prefix
        self.file = file
        self.replaces = replaces
    }
}

public struct ModeList: Decodable, Equatable, Sendable {
    public var project: String?
    public var projectId: String?
    public var modes: [Mode]
    public var userConfig: String
    public var repoConfig: String?

    public init(
        project: String? = nil, projectId: String? = nil, modes: [Mode], userConfig: String,
        repoConfig: String? = nil
    ) {
        self.project = project
        self.projectId = projectId
        self.modes = modes
        self.userConfig = userConfig
        self.repoConfig = repoConfig
    }
}

/// A worktree, as the bridge reports it. A draft keeps its parent in the same shape.
public struct Worktree: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var path: String
    public var name: String
    public var branch: String
    public var main: Bool

    public init(id: String, path: String, name: String, branch: String, main: Bool = false) {
        self.id = id
        self.path = path
        self.name = name
        self.branch = branch
        self.main = main
    }
}

/// How the worktree is linked to an issue: `--linear-issue` or `--reference`, and its value.
public struct IssueLink: Decodable, Equatable, Sendable {
    public var flag: String
    public var value: String

    public init(flag: String, value: String) {
        self.flag = flag
        self.value = value
    }
}

public struct IssueReference: Decodable, Equatable, Sendable {
    public var issue: String?
    public var link: IssueLink?

    public init(issue: String? = nil, link: IssueLink? = nil) {
        self.issue = issue
        self.link = link
    }
}

public struct WorktreeReference: Decodable, Equatable, Sendable {
    public var id: String
    public var path: String

    public init(id: String, path: String) {
        self.id = id
        self.path = path
    }
}

/// What a plan or run has worked out by the time a step starts.
public struct RunState: Decodable, Equatable, Sendable {
    public var project: String?
    public var repo: String?
    public var mode: String?
    public var skill: String?
    public var issue: String?
    public var link: IssueLink?
    public var branch: String?
    public var session: String?
    public var promptFile: String?
    public var worktree: WorktreeReference?

    public init(
        project: String? = nil, repo: String? = nil, mode: String? = nil, skill: String? = nil,
        issue: String? = nil, link: IssueLink? = nil, branch: String? = nil, session: String? = nil,
        promptFile: String? = nil, worktree: WorktreeReference? = nil
    ) {
        self.project = project
        self.repo = repo
        self.mode = mode
        self.skill = skill
        self.issue = issue
        self.link = link
        self.branch = branch
        self.session = session
        self.promptFile = promptFile
        self.worktree = worktree
    }
}

/// A dry run's answer: the names a run would use, and the orca calls it would make.
public struct Plan: Decodable, Equatable, Sendable {
    public var project: String
    public var mode: String?
    public var skill: String?
    public var issue: String?
    public var branch: String
    public var session: String
    public var promptFile: String
    public var commands: [[String]]
    public var repo: String?
    public var link: IssueLink?

    public init(
        project: String, mode: String? = nil, skill: String? = nil, issue: String? = nil,
        branch: String, session: String, promptFile: String, commands: [[String]],
        repo: String? = nil, link: IssueLink? = nil
    ) {
        self.project = project
        self.mode = mode
        self.skill = skill
        self.issue = issue
        self.branch = branch
        self.session = session
        self.promptFile = promptFile
        self.commands = commands
        self.repo = repo
        self.link = link
    }
}

public struct RunResult: Decodable, Equatable, Sendable {
    public var project: String
    public var mode: String?
    public var skill: String?
    public var issue: String?
    public var branch: String
    public var session: String
    public var worktree: WorktreeReference
    public var terminal: String?
    public var promptFile: String
    public var repo: String?
    public var link: IssueLink?
    public var model: String?

    public var usesCodex: Bool {
        model == "codex" || model?.hasPrefix("codex:") == true
    }

    public init(
        project: String, mode: String? = nil, skill: String? = nil, issue: String? = nil,
        branch: String, session: String, worktree: WorktreeReference, terminal: String? = nil,
        promptFile: String, repo: String? = nil, link: IssueLink? = nil, model: String? = nil
    ) {
        self.project = project
        self.mode = mode
        self.skill = skill
        self.issue = issue
        self.branch = branch
        self.session = session
        self.worktree = worktree
        self.terminal = terminal
        self.promptFile = promptFile
        self.repo = repo
        self.link = link
        self.model = model
    }
}

/// A failed command. `exit` is 2 when nothing was created, and 1 after Orca was asked to create
/// the worktree.
public struct BridgeFailure: Error, Equatable, Sendable {
    public var code: String
    public var message: String
    public var worktree: WorktreeReference?
    public var step: Step?
    public var exit: Int
    /// The command that starts Claude in the worktree by hand, when the worktree exists but
    /// Claude didn't start in it.
    public var command: String?

    public init(
        code: String, message: String, worktree: WorktreeReference? = nil, step: Step? = nil,
        exit: Int = 2, command: String? = nil
    ) {
        self.code = code
        self.message = message
        self.worktree = worktree
        self.step = step
        self.exit = exit
        self.command = command
    }

    /// True when Orca had been asked to create the worktree, so something may exist.
    public var afterCreate: Bool { exit == 1 }
}

extension BridgeFailure: Decodable {
    private enum CodingKeys: String, CodingKey { case error, worktree, step, exit, command }
    private enum ErrorKeys: String, CodingKey { case code, message }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let error = try container.nestedContainer(keyedBy: ErrorKeys.self, forKey: .error)
        code = try error.decode(String.self, forKey: .code)
        message = try error.decode(String.self, forKey: .message)
        worktree = try container.decodeIfPresent(WorktreeReference.self, forKey: .worktree)
        step = try container.decodeIfPresent(Step.self, forKey: .step)
        exit = try container.decodeIfPresent(Int.self, forKey: .exit) ?? 2
        command = try container.decodeIfPresent(String.self, forKey: .command)
    }
}

extension BridgeFailure: LocalizedError {
    public var errorDescription: String? { message }
}

public enum BridgeEvent: Equatable, Sendable {
    case step(Step, RunState?)
    case warning(String)
    case doctor(Doctor)
    case opened
    case projects(ProjectList)
    case modes(ModeList)
    case worktrees([Worktree])
    case issue(IssueReference)
    /// haiku's or luna's slug for the prompt, without the issue key.
    case name(String)
    case plan(Plan)
    case result(RunResult)
    case failure(BridgeFailure)

    /// True for the event that ends a command.
    public var isFinal: Bool {
        switch self {
        case .step, .warning: false
        default: true
        }
    }
}

/// One line of the bridge's output: the decoded event, and the JSON as it was printed.
public struct BridgeLine: Equatable, Sendable {
    public var event: BridgeEvent
    public var json: String

    public init(event: BridgeEvent, json: String) {
        self.event = event
        self.json = json
    }
}

extension BridgeLine {
    private struct Envelope: Decodable { var event: String }
    private struct StepPayload: Decodable {
        var step: Step
        var state: RunState?
    }
    private struct WarningPayload: Decodable { var message: String }
    private struct WorktreesPayload: Decodable { var worktrees: [Worktree] }
    private struct NamePayload: Decodable { var slug: String }

    /// Decodes a line of the bridge's output.
    public init(json: String) throws {
        let data = Data(json.utf8)
        let decoder = JSONDecoder()
        let event: BridgeEvent
        switch try decoder.decode(Envelope.self, from: data).event {
        case "step":
            let payload = try decoder.decode(StepPayload.self, from: data)
            event = .step(payload.step, payload.state)
        case "warning":
            event = .warning(try decoder.decode(WarningPayload.self, from: data).message)
        case "doctor":
            event = .doctor(try decoder.decode(Doctor.self, from: data))
        case "opened":
            event = .opened
        case "projects":
            event = .projects(try decoder.decode(ProjectList.self, from: data))
        case "modes":
            event = .modes(try decoder.decode(ModeList.self, from: data))
        case "worktrees":
            event = .worktrees(try decoder.decode(WorktreesPayload.self, from: data).worktrees)
        case "issue":
            event = .issue(try decoder.decode(IssueReference.self, from: data))
        case "name":
            event = .name(try decoder.decode(NamePayload.self, from: data).slug)
        case "plan":
            event = .plan(try decoder.decode(Plan.self, from: data))
        case "result":
            event = .result(try decoder.decode(RunResult.self, from: data))
        case "error":
            event = .failure(try decoder.decode(BridgeFailure.self, from: data))
        case let name:
            throw BridgeProtocolError(message: "the bridge sent an event this app doesn't know: \(name)")
        }
        self.init(event: event, json: json)
    }
}

/// The bridge did something other than what its header promises: it exited without a final
/// event, or printed a line that isn't one of its events.
public struct BridgeProtocolError: Error, Equatable, LocalizedError, Sendable {
    public var message: String

    public init(message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}
