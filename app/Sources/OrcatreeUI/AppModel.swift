import Foundation
import Observation
import OrcatreeKit

/// The window's state. Everything it knows about projects, modes, issues and names comes from
/// the bridge. It only keeps what the bridge said and decides what to show.
@MainActor
@Observable
public final class AppModel {
    public enum Kind: Sendable {
        case plan, run
    }

    public enum Phase: Equatable {
        case idle
        case working(Kind)
        case planned(Plan)
        case done(RunResult)
        case failed(BridgeFailure, Kind)
    }

    /// The pages of the screen.
    public enum Page: String, CaseIterable, Identifiable {
        case plan, json, cli, prompts

        public var id: String { rawValue }
    }

    public enum Lamp: Equatable {
        case off, done, active, failed
    }

    /// The controls a failure can point at.
    public enum Field: String {
        case prompt, project, parent, mode, issue, branch, base
    }

    // MARK: The request

    public var request = RunRequest() {
        didSet { requestChanged(from: oldValue) }
    }

    // MARK: What the bridge has reported

    public internal(set) var doctor: Doctor?
    public internal(set) var projects: [Project] = []
    public internal(set) var modeList: ModeList?
    public internal(set) var worktrees: [Worktree] = []
    /// Problems with a config file, from the last time the modes were listed.
    public internal(set) var notices: [String] = []
    /// The issue reference found in the prompt as it's typed.
    public internal(set) var detected: IssueReference?
    /// Why the issue field's value can't be used.
    public internal(set) var issueProblem: String?
    /// haiku's or luna's slug for the prompt, asked for while it's typed or taken from the last
    /// plan. It can be for an earlier version of the prompt while the model names the current one.
    public internal(set) var namedSlug: NamedSlug?
    /// True while haiku or luna is naming the prompt as it's typed.
    public internal(set) var isNaming = false
    /// Why the app can't reach the library at all.
    public internal(set) var startupProblem: String?
    public internal(set) var isStartingOrca = false
    public internal(set) var isLoading = true

    // MARK: The run

    public internal(set) var phase: Phase = .idle
    public internal(set) var step: Step?
    public internal(set) var state: RunState?
    public internal(set) var warnings: [String] = []
    /// The last line of the plan or run, as the bridge printed it.
    public internal(set) var finalJSON: String?
    /// The request the last plan or run started from.
    var startedRequest: RunRequest?
    public var page: Page = .plan
    /// The prompt files earlier runs left behind, newest first.
    public internal(set) var promptFiles: [PromptFile] = []

    // MARK: Drafts

    /// The drafts saved to run later, newest first.
    public internal(set) var drafts: [Draft] = []
    /// The draft the editor holds, when it was picked on the prompts page. Saving again updates
    /// it instead of adding another, and a run that starts Claude deletes it.
    public internal(set) var openDraft: Draft?
    /// The draft that was saved last. The status line says where it went until the next edit.
    public internal(set) var savedDraft: Draft?
    /// What went wrong when a draft was saved or moved to the Trash, as the status line says it,
    /// until the next edit.
    public internal(set) var draftProblem: String?
    /// The draft the plan or run in flight started from.
    private var runningDraft: Draft?
    /// What deleting a draft does with its file. The tests remove it instead of filling the
    /// Trash.
    var discardDraft: (URL) throws -> Void = {
        try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
    }

    // MARK: Images

    /// What went wrong when images were added to the prompt, as the status line says it, until
    /// the next edit.
    public internal(set) var imageProblem: String?

    // MARK: Settings

    /// The environment variables set in the settings window.
    public internal(set) var settings: [String: String]
    /// The environment the app got from your shell, before the settings.
    public internal(set) var shellEnvironment: [String: String] = [:]

    private var bridge: Bridge?
    private let preferences: Preferences
    private var process: BridgeProcess?
    private var runTask: Task<Void, Never>?
    private var issueTask: Task<Void, Never>?
    private var namingTask: Task<Void, Never>?
    private var settingsTask: Task<Void, Never>?
    private var projectTask: Task<Void, Never>?
    private var refreshGeneration = 0
    private var projectGeneration = 0
    /// The project the worktrees were listed for. It's nil until they have been, and when they
    /// couldn't be listed.
    private var worktreesProject: String?

    /// - Parameter bridge: a bridge to use as it is. The app passes nil, and the model then finds
    ///   the script and asks the shell for its environment in `start()`.
    public init(bridge: Bridge? = nil, defaults: UserDefaults = .standard) {
        self.bridge = bridge
        preferences = Preferences(defaults: defaults)
        settings = preferences.environment
        shellEnvironment = bridge?.environment ?? [:]
    }

    // MARK: Derived state

    public var modes: [Mode] { modeList?.modes ?? [] }

    public var isWorking: Bool {
        if case .working = phase { return true }
        return false
    }

    public var selectedProject: Project? {
        projects.first { $0.id == request.project }
    }

    public var selectedMode: Mode? {
        modes.first { $0.name == request.mode }
    }

    /// Why a run can't start yet, in the order the problems have to be fixed.
    public var blocker: String? {
        if let startupProblem { return startupProblem }
        if isLoading && doctor == nil { return "looking for orca" }
        if let problem = doctor?.missingTool(for: request.agentCommand)?.problem { return problem }
        if projects.isEmpty {
            return doctor?.orca == .running ? "orca has no projects yet" : "orca isn't running"
        }
        guard let project = selectedProject else { return "pick a project" }
        if project.path == nil { return "\(project.name) has no checkout on this machine" }
        // When there's no prompt, an issue is enough, because the run tells Claude it has been
        // assigned the issue.
        if request.prompt.trimmed.isEmpty && request.issue.trimmed.isEmpty {
            return "write a prompt or name an issue"
        }
        if let skill = request.skill, skill.trimmed.droppingSlash.isEmpty { return "type a skill for other" }
        // Claude only runs the slash command the prompt starts with. A mode's skill would go in
        // front, and the prompt's own command would never run.
        if request.start != nil, let leading = request.prompt.trimmed.leadingSkill {
            return "the prompt already starts with /\(leading.skill). turn the mode off"
        }
        return nil
    }

    /// The branch a run would make, as far as the window knows before one: the branch field,
    /// then the issue alone when it stands in for the prompt, then the model's slug with the issue key
    /// in front, as the library's `name_branch` makes it.
    public var expectedBranch: String? {
        if let branch = request.branch.trimmed.nonEmpty { return branch }
        let issue = detected?.issue?.lowercased()
        if issueNamesBranch { return issue }
        guard !request.prompt.trimmed.isEmpty, let slug = namedSlug?.slug else { return nil }
        return [issue, slug].compactMap { $0 }.joined(separator: "-")
    }

    /// The session a run would start, as the library's `name_session` names it: the session
    /// prefix, then the issue key, or the branch's last part when there's no key. It's known once
    /// the branch is. When a live session already has the name, the run adds -2, which the window
    /// can't know before.
    public var expectedSession: String? {
        guard let branch = expectedBranch, let prefix = sessionPrefix else { return nil }
        let name = detected?.issue?.lowercased()
            ?? branch.components(separatedBy: "/").last?.slugified.nonEmpty
            ?? branch.slugified.nonEmpty ?? "worktree"
        return "\(prefix)-\(name)".fitted(to: 40)
    }

    /// The mode's prefix, or for the other key the skill's name without its plugin, or else lead.
    /// It's nil while the project's modes are loading.
    private var sessionPrefix: String? {
        switch request.start {
        case .mode:
            return selectedMode?.prefix
        case .skill(let skill):
            let name = skill.trimmed.droppingSlash
            let bare = name.firstIndex(of: ":").map { name[name.index(after: $0)...] } ?? name[...]
            return String(bare).slugified.nonEmpty ?? "lead"
        case nil:
            return "lead"
        }
    }

    /// True when the issue stands in for the prompt. The run then names the branch after the
    /// issue, and no model is asked.
    public var issueNamesBranch: Bool {
        request.prompt.trimmed.isEmpty && !request.issue.trimmed.isEmpty
    }

    public var canStart: Bool {
        blocker == nil && !isWorking
    }

    /// True when there's a prompt or an issue to save, since a run needs one of the two as well.
    public var canSaveDraft: Bool {
        !isWorking && doctor != nil
            && !(request.prompt.trimmed.isEmpty && request.issue.trimmed.isEmpty)
    }

    /// What the screen shows for each name: the bridge's answer once there is one, and before
    /// that what the controls say.
    public var readout: Readout {
        var readout = Readout(
            project: selectedProject?.name, repo: selectedProject?.path, mode: request.mode,
            skill: selectedMode?.skill ?? request.skill?.trimmed.droppingSlash.nonEmpty,
            issue: detected?.issue, link: detected?.link, branch: expectedBranch,
            session: expectedSession)
        switch phase {
        case .idle:
            break
        case .working, .failed:
            if let state { readout.merge(state) }
            if case .failed(let failure, _) = phase, let worktree = failure.worktree {
                readout.worktree = worktree.path
            }
        case .planned(let plan):
            readout = Readout(
                project: plan.project, repo: plan.repo, mode: plan.mode, skill: plan.skill,
                issue: plan.issue, link: plan.link, branch: plan.branch, session: plan.session,
                promptFile: plan.promptFile)
        case .done(let result):
            readout = Readout(
                project: result.project, repo: result.repo, mode: result.mode, skill: result.skill,
                issue: result.issue, link: result.link, branch: result.branch,
                session: result.session, promptFile: result.promptFile,
                worktree: result.worktree.path, terminal: result.terminal ?? "unknown")
        }
        return readout
    }

    /// The step being worked out, which the screen marks on the rows it will fill in.
    public var activeStep: Step? {
        isWorking ? step : nil
    }

    public func lamp(for target: Step) -> Lamp {
        let order = Step.allCases
        let index = order.firstIndex(of: target) ?? 0
        switch phase {
        case .idle:
            return .off
        case .working:
            guard let step, let current = order.firstIndex(of: step) else { return .off }
            return index < current ? .done : index == current ? .active : .off
        case .planned:
            return Step.planned.contains(target) ? .done : .off
        case .done:
            return .done
        case .failed(let failure, _):
            guard let step = failure.step, let failed = order.firstIndex(of: step) else { return .off }
            return index < failed ? .done : index == failed ? .failed : .off
        }
    }

    public enum Tone {
        case quiet, active, good, bad
    }

    /// One line that says where things stand.
    public var status: (text: String, tone: Tone) {
        // When a draft can't be saved or moved to the Trash, or an image can't be added, the plan
        // or result stays on the screen, so the problem is said before them.
        if let problem = draftProblem ?? imageProblem, !isWorking {
            return (problem, .bad)
        }
        switch phase {
        case .idle:
            if savedDraft != nil { return ("saved as a draft. it's on the prompts page", .good) }
            if let blocker { return (blocker, .quiet) }
            return ("ready", .quiet)
        case .working(let kind):
            guard let step else { return (kind == .plan ? "starting a dry run" : "starting", .active) }
            if startedRequest?.usesCodex == true {
                if step == .names { return ("luna is naming the branch", .active) }
                if step == .launch { return ("starting codex", .active) }
            }
            return (step.activity, .active)
        case .planned:
            return ("dry run. nothing was created", .good)
        case .done(let result):
            return ("\(result.usesCodex ? "codex" : "claude") is working in \(result.session)", .good)
        case .failed(let failure, _):
            let outcome = failure.worktree != nil
                ? "the worktree exists" : failure.afterCreate ? "the worktree may exist" : "nothing was created"
            if failure.code == "stopped" {
                return ("stopped. \(outcome)", .bad)
            }
            // The control an error is about says more than the step it turned up in. A bad
            // base, for one, is found during the mode step.
            let place = (problemField?.rawValue ?? failure.step?.rawValue).map { " at \($0)" } ?? ""
            return ((failure.afterCreate ? "failed" : "stopped") + "\(place). \(outcome)", .bad)
        }
    }

    /// The control a failure is about, so that it can be marked.
    public var problemField: Field? {
        guard case .failed(let failure, _) = phase else { return nil }
        switch failure.code {
        case "project_not_found", "project_ambiguous", "project_unavailable", "no_project":
            return .project
        case "skill_not_found", "multiple_modes", "config_invalid":
            return .mode
        case "base_not_found":
            return .base
        case "naming_failed":
            return .branch
        // The images sit in the prompt's frame.
        case "image_not_found":
            return .prompt
        case "usage":
            // "no prompt" comes first, because its message suggests --issue.
            for (flag, field) in [
                ("no prompt", Field.prompt), ("--image", .prompt), ("--branch", .branch),
                ("--issue", .issue), ("--child", .parent), ("--skill", .mode),
            ] where failure.message.contains(flag) {
                return field
            }
            return nil
        default:
            return nil
        }
    }

    /// The request as an `orcatree` command. While a run's result is on the screen, that's the
    /// request the run started from, because the controls have already started over.
    public var commandLine: String {
        var request = request
        if case .done = phase, let startedRequest { request = startedRequest }
        var name: String?
        if let project = projects.first(where: { $0.id == request.project }),
            projects.filter({ $0.name == project.name }).count == 1
        {
            name = project.name
        }
        return request.commandLine(projectName: name)
    }

    /// The orca calls a dry run said it would make.
    public var plannedCommands: [String] {
        guard case .planned(let plan) = phase else { return [] }
        return plan.commands.map(shellWords)
    }

    /// The plan, result or error as `orcatree --json` prints it: the bridge's line without the
    /// members the bridge adds.
    public var jsonText: String? {
        guard let finalJSON, let data = finalJSON.data(using: .utf8),
            var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        for key in ["event", "repo", "link", "step", "exit"] {
            object.removeValue(forKey: key)
        }
        guard let pretty = try? JSONSerialization.data(
            withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return nil }
        // Foundation writes `"key" : value`. jq, and so the command line, writes `"key": value`.
        return String(decoding: pretty, as: UTF8.self)
            .replacing(#/(?m)^(\s*"(?:[^"\\]|\\.)*") : /#) { "\($0.1): " }
    }

    /// The readout as the command line prints it, for the clipboard.
    public var readoutText: String {
        let readout = readout
        var rows: [(String, String)] = []
        if let project = readout.project {
            rows.append(("project", project + (readout.repo.map { " (\($0.tildified))" } ?? "")))
        }
        if let mode = readout.mode {
            rows.append(("mode", "--\(mode)" + (readout.skill.map { " (/\($0))" } ?? "")))
        } else if let skill = readout.skill {
            rows.append(("mode", "--skill /\(skill)"))
        } else {
            rows.append(("mode", "none"))
        }
        rows.append(("issue", readout.issue ?? "none"))
        if let link = readout.link { rows.append(("link", "\(link.flag) \(link.value)")) }
        if let worktree = readout.worktree { rows.append(("worktree", worktree)) }
        if let branch = readout.branch { rows.append(("branch", branch)) }
        if let session = readout.session { rows.append(("session", session)) }
        if let terminal = readout.terminal { rows.append(("terminal", terminal)) }
        if let file = readout.promptFile { rows.append(("prompt", file.tildified)) }
        return rows.map { $0.0.padding(toLength: 9, withPad: " ", startingAt: 0) + " " + $0.1 }
            .joined(separator: "\n")
    }

    /// What the copy key puts on the clipboard for the page that's showing.
    public var pageText: String? {
        switch page {
        case .plan:
            return readoutText
        case .json:
            return jsonText
        case .cli:
            return ([commandLine] + plannedCommands).joined(separator: "\n")
        case .prompts:
            return nil
        }
    }

    // MARK: Starting up and refreshing

    /// Finds the bridge, asks the shell for its environment, and loads what the window shows.
    public func start() async {
        if bridge == nil {
            guard let script = Bridge.locateScript() else {
                startupProblem = "this copy of the app has no orcatree library in it"
                isLoading = false
                return
            }
            shellEnvironment = await ShellEnvironment.load()
            bridge = Bridge(script: script, environment: environment)
        }
        await refresh()
    }

    /// Asks the bridge again for the dependencies, the projects and the modes.
    public func refresh() async {
        guard let bridge else { return }
        refreshGeneration += 1
        let generation = refreshGeneration
        isLoading = true
        defer { if generation == refreshGeneration { isLoading = false } }

        do {
            guard case .doctor(let doctor) = try await bridge.query("doctor", directory: neutralFolder).event,
                generation == refreshGeneration
            else { return }
            self.doctor = doctor
            startupProblem = nil
        } catch {
            guard generation == refreshGeneration else { return }
            startupProblem = "the orcatree library didn't answer: \(error.localizedDescription)"
            return
        }

        if doctor?.orca == .running {
            if case .projects(let list)? = try? await bridge.query("projects", directory: neutralFolder).event,
                generation == refreshGeneration
            {
                projects = list.projects
                chooseProject(default: list.default)
            }
        }
        await loadProjectData()
        loadPromptFiles()
        loadDrafts()
        // Images the app copied before it quit, which neither a draft nor the prompt has.
        sweepImages()
    }

    /// Starts Orca, which a run would also do, and then loads its projects.
    public func startOrca() async {
        guard let bridge, !isStartingOrca else { return }
        isStartingOrca = true
        _ = try? await bridge.query("open", directory: neutralFolder)
        isStartingOrca = false
        await refresh()
    }

    private func chooseProject(default defaultProject: String?) {
        let known = Set(projects.map(\.id))
        if let current = request.project, known.contains(current) { return }
        let candidates = [preferences.lastProject, defaultProject]
        select(project: candidates.compactMap { $0 }.first(where: known.contains))
    }

    /// Picks another project. The parent is one of the old project's worktrees, so it goes in
    /// the same edit.
    public func select(project id: String?) {
        guard id != request.project else { return }
        var request = self.request
        request.project = id
        request.parent = nil
        self.request = request
    }

    /// Loads the modes and worktrees of the selected project. Without a project, only your own
    /// modes are listed.
    private func loadProjectData() async {
        guard let bridge else { return }
        projectGeneration += 1
        let generation = projectGeneration
        let project = request.project
        let arguments = project.map { ["--project", $0] } ?? []

        var list: ModeList?
        var notices: [String] = []
        do {
            let reply = try await bridge.query("modes", arguments: arguments, directory: neutralFolder)
            if case .modes(let modes) = reply.event { list = modes }
            notices = reply.warnings
        } catch let failure as BridgeFailure {
            notices = [failure.message]
        } catch {
            notices = [error.localizedDescription]
        }

        var worktrees: [Worktree] = []
        var listed: String?
        if let project, doctor?.orca == .running,
            case .worktrees(let found)? = try? await bridge.query(
                "worktrees", arguments: arguments, directory: neutralFolder).event
        {
            worktrees = found
            listed = project
        }

        guard generation == projectGeneration else { return }
        modeList = list
        self.notices = notices
        self.worktrees = worktrees
        worktreesProject = listed
        request = keepingWhatTheProjectHas(request)
    }

    /// The request without a mode or parent that the selected project doesn't have, because
    /// those can't stay selected. The parent is matched by its id, and taken as Orca lists it
    /// now. Only a list that has loaded for the request's project can say that one is gone.
    /// While Orca is stopped, or a list couldn't load, the choice stays, and a run checks it.
    private func keepingWhatTheProjectHas(_ request: RunRequest) -> RunRequest {
        var request = request
        if let mode = request.mode, let modeList, modeList.projectId == request.project,
            !modeList.modes.contains(where: { $0.name == mode })
        {
            request.start = nil
        }
        if let parent = request.parent, let project = request.project, worktreesProject == project {
            request.parent = worktrees.first { $0.id == parent.id }
        }
        return request
    }

    // MARK: Editing the request

    private func requestChanged(from old: RunRequest) {
        guard request != old else { return }
        savedDraft = nil
        draftProblem = nil
        imageProblem = nil
        // A plan or result describes the request it was made from, so an edit clears it.
        if !isWorking, phase != .idle {
            phase = .idle
            step = nil
            state = nil
            warnings = []
            finalJSON = nil
        }
        if request.project != old.project {
            preferences.lastProject = request.project
            projectTask = Task { await loadProjectData() }
        }
        if request.prompt != old.prompt || request.issue != old.issue {
            detectIssue()
        }
        // An image that's no longer on the prompt may be on no draft either.
        if !Set(old.images).isSubset(of: request.images) {
            sweepImages()
        }
        // The issue affects the slug, and each agent's own model names its branches.
        if request.usesCodex != old.usesCodex { namedSlug = nil }
        if request.prompt != old.prompt || request.project != old.project
            || request.issue.trimmed != old.issue.trimmed
            || request.branch.trimmed.isEmpty != old.branch.trimmed.isEmpty
            || request.usesCodex != old.usesCodex
        {
            nameBranch()
        }
    }

    /// Turns a mode's key on, or off when it's on already. Turning one on turns the others off,
    /// because only one skill can start a run.
    public func toggle(mode name: String) {
        request.start = request.mode == name ? nil : .mode(name)
    }

    /// Turns on the other key, which takes a skill you haven't made a mode for, or turns it off.
    public func toggleOther() {
        request.start = request.skill != nil ? nil : .skill("")
    }

    /// Clears the prompt and the options that belong to one piece of work. The project, the mode
    /// and the model stay, because the next prompt usually wants them too. When the editor held a
    /// draft, the draft stays as it was last saved.
    public func newPrompt() {
        guard !isWorking else { return }
        request.prompt = ""
        request.issue = ""
        request.branch = ""
        request.images = []
        openDraft = nil
    }

    /// Adds images dropped or pasted on the prompt, after the ones it has. Each is copied into
    /// the image folder first (see `PromptImages`). One that can't be copied is left out, and
    /// the status line says so. It counts the `failed` ones too, which the drop offered but
    /// couldn't hand over.
    public func addImages(_ sources: [ImageSource], failed: Int = 0) {
        guard !isWorking, !sources.isEmpty || failed > 0, let folder = imageFolder else { return }
        var added: [String] = []
        for source in sources {
            if let copy = try? PromptImages.take(source, into: folder) { added.append(copy.path) }
        }
        request.images += added
        // This comes after the edit, which would clear it.
        let offered = sources.count + failed
        imageProblem = Self.imageProblem(failed: offered - added.count, of: offered)
    }

    /// Takes an image off the prompt. Its copy is deleted, unless a draft still has it.
    public func removeImage(_ path: String) {
        guard !isWorking else { return }
        request.images.removeAll { $0 == path }
    }

    private static func imageProblem(failed: Int, of count: Int) -> String? {
        if failed == 0 { return nil }
        if failed < count {
            return "\(failed) of the \(count) images couldn't be read, so "
                + (failed == 1 ? "it wasn't added" : "they weren't added")
        }
        return count == 1
            ? "that image couldn't be read, so it wasn't added"
            : "those images couldn't be read, so they weren't added"
    }

    /// The folder images are copied to as they're added.
    private var imageFolder: URL? {
        doctor.map { URL(fileURLWithPath: $0.imageDir) }
    }

    /// Deletes the copies in the image folder that neither the prompt nor a draft has, unless
    /// they're held for a draft in the Trash. The drafts are read from their folder, so a draft
    /// that was saved a moment ago counts. When one of them can't be read, nothing is deleted,
    /// since the images only it has would look unused. While a plan or run is going it may still
    /// need its images, so nothing is deleted then either.
    private func sweepImages() {
        guard !isWorking, let doctor,
            let drafts = Draft.images(in: URL(fileURLWithPath: doctor.draftDir))
        else { return }
        PromptImages.sweep(URL(fileURLWithPath: doctor.imageDir), keeping: drafts.union(request.images))
    }

    /// Asks the bridge for the issue reference in the prompt, shortly after typing stops.
    private func detectIssue() {
        issueTask?.cancel()
        guard let bridge else { return }
        let prompt = request.prompt
        let issue = request.issue.trimmed
        if prompt.trimmed.isEmpty && issue.isEmpty {
            detected = nil
            issueProblem = nil
            return
        }
        let folder = neutralFolder
        issueTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            do {
                let arguments = issue.isEmpty ? [] : ["--issue", issue]
                let reply = try await bridge.query("issue", arguments: arguments, input: prompt, directory: folder)
                guard !Task.isCancelled, case .issue(let reference) = reply.event else { return }
                self?.detected = reference
                self?.issueProblem = nil
            } catch let failure as BridgeFailure {
                guard !Task.isCancelled else { return }
                self?.detected = nil
                self?.issueProblem = failure.message
            } catch {}
        }
    }

    /// How many words the prompt needs before haiku or luna is asked to name it. With fewer,
    /// there's too little to name.
    static let namingWords = 3

    /// How long typing has to pause before the model is asked, so it isn't asked on every key.
    var namingDelay = Duration.seconds(1)

    /// Gets the prompt's branch slug once typing pauses, cancelling any earlier request.
    private func nameBranch() {
        stopNaming()
        let prompt = request.prompt.trimmed
        guard let project = request.project,
            prompt.split(whereSeparator: \.isWhitespace).count >= Self.namingWords
        else {
            namedSlug = nil
            return
        }
        // Keep the slug when a branch is typed manually, in case the field is cleared again.
        guard request.branch.trimmed.isEmpty, currentSlug == nil, let bridge else { return }
        let issue = request.issue.trimmed
        let usesCodex = request.usesCodex
        let folder = neutralFolder
        let delay = namingDelay
        namingTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.isNaming = true
            let slug = await Self.fetchBranchSlug(
                bridge, prompt: prompt, project: project, issue: issue, usesCodex: usesCodex, directory: folder)
            guard !Task.isCancelled, let self else { return }
            isNaming = false
            // If naming fails here, the run names the branch and reports what went wrong.
            namedSlug = slug.map {
                NamedSlug(prompt: prompt, project: project, issue: issue, slug: $0)
            }
        }
    }

    private func stopNaming() {
        namingTask?.cancel()
        namingTask = nil
        isNaming = false
    }

    /// The bridge's `name` command uses the same agent and issue key the run will use.
    private static func fetchBranchSlug(
        _ bridge: Bridge, prompt: String, project: String, issue: String, usesCodex: Bool, directory: URL
    ) async -> String? {
        var arguments = ["--project", project] + (issue.isEmpty ? [] : ["--issue", issue])
        if usesCodex { arguments += ["--model", "codex"] }
        guard let process = try? bridge.start(
            "name", arguments: arguments, input: prompt, directory: directory)
        else { return nil }
        return await withTaskCancellationHandler {
            do {
                for try await line in process.lines where line.event.isFinal {
                    if case .name(let slug) = line.event { return slug }
                    return nil
                }
            } catch {}
            return nil
        } onCancel: {
            process.stop()
        }
    }

    /// The slug haiku or luna gave for the prompt, project and issue as they are now, which a run
    /// can use instead of asking again.
    var currentSlug: String? {
        guard let namedSlug, namedSlug.names(request) else { return nil }
        return namedSlug.slug
    }

    // MARK: Runs

    public func dryRun() {
        begin(.plan)
    }

    public func run() {
        begin(.run)
    }

    private func begin(_ kind: Kind) {
        guard canStart, let bridge else { return }
        phase = .working(kind)
        step = nil
        state = nil
        warnings = []
        finalJSON = nil
        startedRequest = request
        runningDraft = openDraft
        savedDraft = nil
        draftProblem = nil
        if page == .prompts { page = .plan }
        let command = kind == .plan ? "plan" : "run"
        var arguments = request.arguments
        if request.branch.trimmed.isEmpty {
            if let slug = currentSlug {
                arguments = ["--slug", slug] + arguments
            } else {
                // The model hasn't named this prompt yet, so the run asks it, and the screen
                // shouldn't show the name of an earlier prompt in the meantime.
                stopNaming()
                namedSlug = nil
            }
        }
        do {
            let process = try bridge.start(
                command, arguments: arguments, input: request.prompt,
                directory: request.directory ?? neutralFolder)
            self.process = process
            runTask = Task { [weak self] in
                do {
                    for try await line in process.lines {
                        self?.handle(line, kind: kind)
                    }
                } catch {
                    self?.fail(with: error, kind: kind)
                }
                self?.process = nil
            }
        } catch {
            fail(with: error, kind: kind)
        }
    }

    private func handle(_ line: BridgeLine, kind: Kind) {
        switch line.event {
        case .step(let step, let state):
            self.step = step
            if let state { self.state = state }
        case .warning(let message):
            warnings.append(message)
        case .plan(let plan):
            finalJSON = line.json
            phase = .planned(plan)
            keepSlug(branch: plan.branch, issue: plan.issue)
        case .result(let result):
            finalJSON = line.json
            // Claude is at work in the new worktree, so the controls start over for the next
            // prompt, in the same project. This comes before the phase changes, because an edit
            // after a run would otherwise clear the result off the screen.
            var next = RunRequest()
            next.project = request.project
            request = next
            phase = .done(result)
            loadPromptFiles()
            // A draft that has been run is done with. Its prompt is in the run's prompt file.
            if let runningDraft {
                try? FileManager.default.removeItem(at: runningDraft.url)
                openDraft = nil
                loadDrafts()
            }
            // The run copied its images next to its prompt file, so the app's copies can go.
            sweepImages()
        case .failure(let failure):
            finalJSON = line.json
            phase = .failed(failure, kind)
            keepSlug(branch: namedBranch, issue: state?.issue)
        default:
            break
        }
    }

    private func fail(with error: Error, kind: Kind) {
        // After the worktree step started, the bridge may already have asked Orca to create it.
        let afterCreate = step.map { [.worktree, .setup, .launch].contains($0) } ?? false
        phase = .failed(
            BridgeFailure(
                code: "bridge_failed", message: error.localizedDescription, worktree: state?.worktree,
                step: step, exit: afterCreate ? 1 : 2),
            kind)
        keepSlug(branch: namedBranch, issue: state?.issue)
    }

    /// The branch the run named, until Orca created the worktree. After that, the state has the
    /// branch from Orca's reply, which can have your branch prefix or a number added.
    private var namedBranch: String? {
        state?.worktree == nil ? state?.branch : nil
    }

    /// After a plan, or a run that failed, the next run should make the branch this one showed.
    /// So when haiku or luna named the branch, its slug is kept for the prompt, and the next run
    /// passes it as --slug. When the model didn't get that far, it's asked again, as it would be
    /// after an edit, so that the empty branch field shows a name again.
    private func keepSlug(branch: String?, issue: String?) {
        if let started = startedRequest, started.usesCodex == request.usesCodex,
            let named = Self.namedSlug(branch: branch, issue: issue, for: started),
            named.names(request)
        {
            namedSlug = named
        } else if currentSlug == nil {
            nameBranch()
        }
    }

    /// The model's part of a branch the bridge reported for a request, which is the branch without
    /// the issue key in front. It's nil when the model didn't name the branch, because the branch
    /// field named it or the issue stood in for the prompt.
    private static func namedSlug(
        branch: String?, issue: String?, for request: RunRequest
    ) -> NamedSlug? {
        let prompt = request.prompt.trimmed
        guard var slug = branch, let project = request.project, request.branch.trimmed.isEmpty,
            !prompt.isEmpty
        else { return nil }
        if let key = issue?.lowercased() {
            guard slug.hasPrefix(key + "-") else { return nil }
            slug.removeFirst(key.count + 1)
        }
        return NamedSlug(prompt: prompt, project: project, issue: request.issue.trimmed, slug: slug)
    }

    /// Stops the plan or run between two steps. The error that follows says what exists.
    public func stop() {
        process?.stop()
    }

    /// Waits for the plan or run that's in flight. The tests use it.
    /// Waits for the modes and worktrees of a newly picked project. The tests use it.
    public func waitForProjectData() async {
        await projectTask?.value
    }

    public func waitForRun() async {
        await runTask?.value
    }

    // MARK: Earlier prompts

    public func loadPromptFiles() {
        guard let folder = doctor?.promptDir else { return }
        promptFiles = PromptFile.load(from: URL(fileURLWithPath: folder))
    }

    /// Puts an earlier prompt back in the editor, with the mode it started with. When no mode
    /// starts its skill, the other key takes the skill. Its images are copied into the image
    /// folder again, like images that are dropped, because a later session with the same name
    /// replaces the folder the run kept them in.
    public func use(_ file: PromptFile) {
        guard !isWorking else { return }
        let parts = file.parts
        var request = self.request
        request.prompt = parts.prompt
        request.issue = ""
        request.branch = ""
        request.start = parts.skill.map { skill in
            modes.first { $0.skill == skill }.map { .mode($0.name) } ?? .skill(skill)
        }
        request.images = imageFolder.map { folder in
            parts.images.compactMap { try? PromptImages.take(.file(URL(fileURLWithPath: $0)), into: folder).path }
        } ?? []
        self.request = request
        openDraft = nil
        page = .plan
        imageProblem = Self.imageProblem(failed: parts.images.count - request.images.count, of: parts.images.count)
    }

    // MARK: Drafts

    public func loadDrafts() {
        guard let folder = doctor?.draftDir else { return }
        drafts = Draft.load(from: URL(fileURLWithPath: folder))
    }

    /// Saves the request as a draft, or over the draft the editor holds. Then the controls start
    /// over for the next prompt, as they do after a run, and only the project stays.
    public func saveDraft() {
        guard canSaveDraft, let folder = doctor?.draftDir else { return }
        do {
            let saved = try Draft.save(request, replacing: openDraft, in: URL(fileURLWithPath: folder))
            var next = RunRequest()
            next.project = request.project
            request = next
            openDraft = nil
            // This comes after the edit, which would clear it.
            savedDraft = saved
        } catch {
            draftProblem = "the draft wasn't saved. \(error.localizedDescription)"
        }
        loadDrafts()
    }

    /// Puts a draft back in the editor with every option it was saved with. When Orca's
    /// projects have loaded and the draft's project isn't one of them, the project control
    /// stays as it is, and the draft's parent, which was in the other project, is dropped.
    /// Until they've loaded, nothing says the project is gone, so the draft keeps it.
    public func use(_ draft: Draft) {
        guard !isWorking else { return }
        var request = draft.request
        let gone = !projects.isEmpty && !projects.contains { $0.id == request.project }
        if request.project == nil || gone {
            request.project = self.request.project
            request.parent = nil
        }
        // A change of project loads the new project's modes and worktrees, and checks the mode
        // and the parent against them. In the same project, they're checked here.
        if request.project == self.request.project {
            request = keepingWhatTheProjectHas(request)
        }
        self.request = request
        openDraft = draft
        page = .plan
    }

    /// Moves a draft to the Trash. When the editor holds the draft, the editor keeps what's in
    /// it, and saving that makes a new draft. When the draft can't be moved to the Trash, it
    /// stays where it is and the status line says why, since deleting it for good would lose a
    /// prompt you expected to get back from the Trash.
    ///
    /// The draft's images aren't in its file, so they don't go to the Trash with it. They're held
    /// in the image folder for as long as the Trash usually keeps a file, so that a draft you put
    /// back still has them. They're held before the draft is moved, so that no sweep can come
    /// in between and delete them.
    public func delete(_ draft: Draft) {
        if let folder = imageFolder {
            try? PromptImages.hold(
                draft.request.images, in: folder, until: .now + PromptImages.trashedDraftLife)
        }
        do {
            try discardDraft(draft.url)
            draftProblem = nil
            if openDraft?.id == draft.id { openDraft = nil }
        } catch {
            draftProblem = "the draft wasn't moved to the Trash. \(error.localizedDescription)"
        }
        loadDrafts()
        sweepImages()
    }

    // MARK: Settings

    /// The environment the bridge runs in: your shell's, with the settings on top.
    private var environment: [String: String] {
        var environment = shellEnvironment
        for (name, value) in settings where !value.trimmed.isEmpty {
            environment[name] = value.trimmed
        }
        return environment
    }

    public func setting(_ setting: EnvironmentSetting) -> String {
        settings[setting.name] ?? ""
    }

    /// The value your shell gives a variable, which applies when the setting is empty.
    public func inherited(_ setting: EnvironmentSetting) -> String? {
        shellEnvironment[setting.name]?.nonEmpty
    }

    /// Changes a setting. The lists are loaded again shortly after the last change, because a
    /// different config home or default project changes what they hold.
    public func set(_ setting: EnvironmentSetting, to value: String) {
        if value.isEmpty {
            settings.removeValue(forKey: setting.name)
        } else {
            settings[setting.name] = value
        }
        preferences.environment = settings
        bridge?.environment = environment
        settingsTask?.cancel()
        settingsTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await self?.refresh()
        }
    }

    /// A folder that's in no project, for commands whose answer shouldn't depend on where the
    /// app happens to run. A run that nests under a parent runs in the parent instead.
    private var neutralFolder: URL {
        URL(fileURLWithPath: "/")
    }
}

/// haiku's or luna's slug for a prompt, and the prompt, project and issue field it named.
public struct NamedSlug: Equatable, Sendable {
    public var prompt: String
    public var project: String
    /// The issue field, trimmed. Its key is the one `name` took out of the model's reply.
    public var issue: String
    public var slug: String

    public init(prompt: String, project: String, issue: String, slug: String) {
        self.prompt = prompt
        self.project = project
        self.issue = issue
        self.slug = slug
    }

    /// True when the model named the request's prompt, project and issue as they are.
    func names(_ request: RunRequest) -> Bool {
        prompt == request.prompt.trimmed && project == request.project
            && issue == request.issue.trimmed
    }
}

/// What the screen's rows show.
public struct Readout: Equatable {
    public var project: String?
    public var repo: String?
    public var mode: String?
    public var skill: String?
    public var issue: String?
    public var link: IssueLink?
    public var branch: String?
    public var session: String?
    public var promptFile: String?
    public var worktree: String?
    public var terminal: String?

    /// Takes what a running plan has worked out so far. A value it hasn't reached yet keeps what
    /// the controls say.
    mutating func merge(_ state: RunState) {
        project = state.project ?? project
        repo = state.repo ?? repo
        mode = state.mode ?? mode
        skill = state.skill ?? skill
        issue = state.issue ?? issue
        link = state.link ?? link
        branch = state.branch ?? branch
        session = state.session ?? session
        promptFile = state.promptFile ?? promptFile
        worktree = state.worktree?.path ?? worktree
    }
}

extension Step {
    /// What's happening during the step, for the status line.
    var activity: String {
        switch self {
        case .dependencies: "checking the tools and orca"
        case .project: "finding the project"
        case .mode: "loading the modes"
        case .issue: "looking for an issue"
        case .names: "haiku is naming the branch"
        case .worktree: "orca is creating the worktree"
        case .setup: "waiting for orca to set it up"
        case .launch: "starting claude"
        }
    }
}

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var nonEmpty: String? {
        isEmpty ? nil : self
    }

    var droppingSlash: String {
        hasPrefix("/") ? String(dropFirst()) : self
    }

    /// Lowercase letters and digits, with one hyphen for each run of anything else, as the
    /// library's `slugify` makes it.
    var slugified: String {
        var slug = ""
        for scalar in lowercased().unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
                slug.unicodeScalars.append(scalar)
            } else if !slug.isEmpty, !slug.hasSuffix("-") {
                slug.append("-")
            }
        }
        return slug.hasSuffix("-") ? String(slug.dropLast()) : slug
    }

    /// The name cut to at most `max` characters, as the library's `fit_name` cuts it. When the
    /// cut falls inside a word, that word goes too.
    func fitted(to max: Int) -> String {
        guard count > max else { return self }
        var cut = String(prefix(max))
        if self[index(startIndex, offsetBy: max)] != "-", let hyphen = cut.lastIndex(of: "-") {
            cut = String(cut[..<hyphen])
        }
        return cut.hasSuffix("-") ? String(cut.dropLast()) : cut
    }
}
