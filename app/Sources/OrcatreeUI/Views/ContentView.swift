import AppKit
import OrcatreeKit
import SwiftUI

/// The window: what you ask for on the left, and what orcatree makes of it on the right.
public struct ContentView: View {
    @Bindable var model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        VStack(spacing: 0) {
            HeaderBar(model: model)
            Rule()
            HStack(spacing: 0) {
                ControlsColumn(model: model)
                    .frame(minWidth: 500, maxWidth: .infinity)
                Rule(vertical: true)
                ScreenColumn(model: model)
                    .frame(width: 392)
            }
        }
        .background(Theme.body)
        .tint(Theme.accent)
    }
}

/// The strip across the top: the name, and whether Orca and the tools are there.
private struct HeaderBar: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("orcatree")
                    .font(.light(17))
                    .foregroundStyle(Theme.ink)
                if let version = model.doctor?.version {
                    Text(version)
                        .font(.mono(10.5))
                        .foregroundStyle(Theme.inkSoft)
                }
            }
            Spacer()
            orca
            tools
            SettingsLink {
                Text("settings")
            }
            .buttonStyle(KeyStyle(kind: .text, height: 22))
        }
        // The window's close, minimise and zoom buttons sit over the leading 80 points, and the
        // header is as tall as the unified title bar they're centred in.
        .padding(.leading, 92)
        .padding(.trailing, 14)
        .frame(height: 52)
    }

    @ViewBuilder private var orca: some View {
        switch model.doctor?.orca {
        case .running?:
            StatusLamp(label: "orca", color: Channel.mode.color, help: "Orca is running")
        case .stopped?:
            HStack(spacing: 8) {
                StatusLamp(label: "orca", color: nil, help: "Orca isn't running. Start it to list its projects")
                Button(model.isStartingOrca ? "starting" : "start") {
                    Task { await model.startOrca() }
                }
                .buttonStyle(KeyStyle(height: 22))
                .disabled(model.isStartingOrca)
            }
        default:
            StatusLamp(label: "orca", color: nil, help: "Orca's state isn't known yet")
        }
    }

    @ViewBuilder private var tools: some View {
        if let doctor = model.doctor {
            // A missing tool is named, and its lamp is hollow, so it isn't told by colour alone.
            if let missing = doctor.missingTool(for: model.request.agentCommand) {
                StatusLamp(
                    label: "\(missing.name) missing", color: nil, edge: Theme.redOnBody,
                    help: missing.problem ?? "")
            } else {
                StatusLamp(
                    label: "tools", color: Channel.mode.color,
                    help: "orca, \(model.request.agentCommand), jq, git and yq are all on PATH")
            }
        }
    }
}

/// A lamp with a label: lit when the thing is there, hollow when it isn't.
private struct StatusLamp: View {
    let label: String
    let color: Color?
    var edge = Theme.inkSoft
    let help: String

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(color ?? .clear)
                .overlay(RoundedRectangle(cornerRadius: 1.5).strokeBorder(edge, lineWidth: 1))
                .frame(width: 8, height: 8)
            Text(label)
                .font(.label(10.5))
                .foregroundStyle(color == nil ? edge : Theme.inkSoft)
        }
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(help)")
    }
}

/// The left side: the prompt, and one control for each option the command line has.
private struct ControlsColumn: View {
    @Bindable var model: AppModel

    var body: some View {
        // Three equal columns. The project and the mode, which most runs set, come before the
        // prompt, with the mode keys across two columns. The rest of the options come after it.
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 16) {
            GridRow {
                project
                modeKeys.gridCellColumns(2)
            }
            GridRow {
                prompt.gridCellColumns(3)
            }
            GridRow {
                sessionModel
                effort
                parent
            }
            GridRow {
                FieldBox(
                    label: "issue", channel: .issue, text: $model.request.issue,
                    placeholder: "from the prompt",
                    problem: model.issueProblem != nil || model.problemField == .issue,
                    help: model.issueProblem
                        ?? "--issue sets the issue key. With an empty prompt, the agent is told it has been assigned the issue.")
                // When the field is empty, it shows the branch name worked out from the prompt.
                FieldBox(
                    label: "branch", channel: .names, text: $model.request.branch,
                    placeholder: model.expectedBranch
                        ?? (model.issueNamesBranch ? "named after the issue"
                            : model.request.usesCodex ? "named by luna" : "named by haiku"),
                    problem: model.problemField == .branch,
                    help: "--branch sets the branch name")
                FieldBox(
                    label: "base", text: $model.request.base, placeholder: "the repo's default",
                    problem: model.problemField == .base,
                    help: "--base: the ref the worktree starts from")
            }
            GridRow {
                background.gridCellColumns(3)
            }
        }
        .padding(20)
        .disabled(model.isWorking)
    }

    /// The label row is as tall as the screen's page keys across the rule, and as far from the
    /// editor as they are from the screen.
    private var prompt: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 2) {
                FieldLabel("prompt")
                if model.openDraft != nil {
                    DraftTag()
                        .padding(.leading, 6)
                }
                Spacer()
                Button("paste") {
                    if let text = Pasteboard.text { model.request.prompt = text }
                }
                .help("Replace the prompt with the clipboard, like pbpaste | orcatree")
                Button("save draft") {
                    model.saveDraft()
                }
                .disabled(!model.canSaveDraft)
                .help(model.openDraft == nil
                    ? "Keep the prompt and its options as a draft on the prompts page, to run later, and start over"
                    : "Save the changes to this draft, and start over")
                Button("clear") {
                    model.newPrompt()
                }
                .disabled(
                    model.request.prompt.isEmpty && model.request.issue.isEmpty && model.request.branch.isEmpty
                        && model.request.images.isEmpty)
            }
            .buttonStyle(KeyStyle(kind: .text, height: 22))
            .frame(height: 24)
            PromptEditor(
                text: $model.request.prompt, images: model.request.images,
                problem: model.problemField == .prompt,
                addImages: { model.addImages($0.sources, failed: $0.failed) },
                removeImage: { model.removeImage($0) })
                .frame(minHeight: 120, maxHeight: .infinity)
                .help("Drop or paste images here to include them with the prompt")
        }
    }

    private var project: some View {
        let selected = model.selectedProject
        return PopupBox(
            label: "project", channel: .project,
            value: selected?.name ?? (model.projects.isEmpty ? "orca isn't running" : "pick a project"),
            isPlaceholder: selected == nil,
            items: model.projects.map {
                PopupItem(
                    id: $0.id, title: $0.path == nil ? "\($0.name)  (no checkout here)" : $0.name,
                    isEnabled: $0.path != nil)
            },
            selection: model.request.project, problem: model.problemField == .project,
            help: selected?.path?.tildified ?? "--project: the Orca project the worktree is made in"
        ) { id in
            model.select(project: id)
        }
        .disabled(model.projects.isEmpty)
    }

    private var parent: some View {
        PopupBox(
            label: "parent", value: model.request.parent?.name ?? "none, top level",
            isPlaceholder: model.request.parent == nil,
            items: [PopupItem(id: "", title: "none, top level")]
                + model.worktrees.enumerated().map { index, worktree in
                    PopupItem(
                        id: worktree.id,
                        title: worktree.main ? "\(worktree.name)  (main checkout)" : worktree.name,
                        separated: index == 0)
                },
            selection: model.request.parent?.id ?? "", problem: model.problemField == .parent,
            help: "--child: nest the new worktree under one of the project's worktrees"
        ) { id in
            model.request.parent = model.worktrees.first { $0.id == id }
        }
        .disabled(model.worktrees.isEmpty)
    }

    private var modeKeys: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                FieldLabel("mode", channel: .mode)
                Spacer()
                if !model.notices.isEmpty {
                    Text("a config has a problem. see settings")
                        .font(.label(10.5))
                        .foregroundStyle(Theme.redOnBody)
                        .help(model.notices.joined(separator: "\n"))
                }
            }
            // Each key turns on and off. With none on, the prompt goes in as it is.
            FlowLayout(spacing: 6) {
                ForEach(model.modes) { mode in
                    modeKey(mode.name, isOn: model.request.mode == mode.name, help: help(for: mode)) {
                        model.toggle(mode: mode.name)
                    }
                }
                modeKey(
                    "other", isOn: model.request.skill != nil,
                    help: "--skill: start the prompt with a skill you haven't made a mode for"
                ) {
                    model.toggleOther()
                }
                if model.request.skill != nil {
                    WellTextField(
                        label: "skill",
                        text: Binding(
                            get: { model.request.skill ?? "" }, set: { model.request.start = .skill($0) }),
                        placeholder: "the skill's name", problem: model.problemField == .mode,
                        focusesOnAppear: true
                    )
                    .frame(width: 180)
                    .help("--skill: the skill to start the prompt with")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func modeKey(_ title: String, isOn: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(KeyStyle(kind: isOn ? .selected : .plain, height: 28))
            .help(help)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func help(for mode: Mode) -> String {
        let source = mode.file == model.modeList?.userConfig
            ? "your config" : mode.replaces ? ".orcatree.yaml, replacing yours" : ".orcatree.yaml"
        return "--\(mode.name) starts the prompt with /\(mode.skill). From \(source)"
    }

    /// The names --model takes. A run without the flag uses opus, so that's what the control shows
    /// until another is picked.
    private var sessionModel: some View {
        let picked = model.request.model.isEmpty ? "opus" : model.request.model
        let items = [
            PopupItem(id: "fable", title: "fable", section: "Anthropic"),
            PopupItem(id: "opus", title: "opus"),
            PopupItem(id: "sonnet", title: "sonnet"),
            PopupItem(id: "codex", title: "Codex default", separated: true, section: "OpenAI"),
            PopupItem(id: "codex:gpt-6.2-sol", title: "GPT-6.2 Sol"),
            PopupItem(id: "codex:gpt-6.2-astra", title: "GPT-6.2 Astra"),
        ]
        return PopupBox(
            label: "model", value: items.first { $0.id == picked }?.title ?? picked,
            items: items, selection: picked, help: "--model sets the agent and model for the session"
        ) { name in
            model.request.model = name
        }
    }

    private var effort: some View {
        let levels = ["low", "medium", "high", "xhigh", "max"]
        let providerDefault = "\(model.request.agentCommand)'s default"
        return PopupBox(
            label: "effort", value: model.request.effort.isEmpty ? providerDefault : model.request.effort,
            isPlaceholder: model.request.effort.isEmpty,
            items: [PopupItem(id: "", title: providerDefault)]
                + levels.enumerated().map { PopupItem(id: $1, title: $1, separated: $0 == 0) },
            selection: model.request.effort, help: "--effort sets the effort for the session"
        ) { level in
            model.request.effort = level
        }
    }

    private var background: some View {
        Toggle(isOn: $model.request.background) {
            Text("run in background")
                .font(.label(11))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
        }
        .toggleStyle(SwitchStyle())
        .accessibilityLabel("run in background")
        .frame(maxWidth: .infinity, alignment: .leading)
        .help("--bg: don't switch Orca to the new worktree")
    }
}

/// Says that the editor holds a draft from the prompts page, which saving updates.
private struct DraftTag: View {
    var body: some View {
        Text("draft")
            .font(.label(10))
            .foregroundStyle(Theme.inkSoft)
            .padding(.horizontal, 5)
            .frame(height: 15)
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.line, lineWidth: 1))
            .help("Saving updates this draft. When a run launches the agent, the draft is deleted.")
    }
}

/// The right side: the screen with its pages, and the two keys that start things.
private struct ScreenColumn: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(AppModel.Page.allCases) { page in
                    Button(page.rawValue) {
                        model.page = page
                    }
                    .buttonStyle(KeyStyle(kind: model.page == page ? .selected : .plain, height: 24, expands: true))
                    .accessibilityAddTraits(model.page == page ? .isSelected : [])
                }
                Button("copy") {
                    if let text = model.pageText { Pasteboard.copy(text) }
                }
                .buttonStyle(KeyStyle(kind: .text, height: 24))
                .disabled(model.pageText == nil)
                .help("Copy what the screen shows")
            }
            ScreenView(model: model)
            HStack(spacing: 8) {
                Button {
                    model.dryRun()
                } label: {
                    KeyLabel(title: "dry run", shortcut: "⌘D")
                }
                .buttonStyle(KeyStyle(height: 40, expands: true))
                .disabled(!model.canStart)
                .help("--dry-run: work out the names and the orca calls, create nothing")

                if model.isWorking {
                    Button {
                        model.stop()
                    } label: {
                        KeyLabel(title: "stop", shortcut: "⌘.")
                    }
                    .buttonStyle(KeyStyle(kind: .selected, height: 40, expands: true))
                    .help("Stop between two steps")
                } else {
                    Button {
                        model.run()
                    } label: {
                        KeyLabel(title: "run", shortcut: "⌘↩")
                    }
                    .buttonStyle(KeyStyle(kind: .accent, height: 40, expands: true))
                    .disabled(!model.canStart)
                    .help("Create the worktree and start \(model.request.agentCommand) in it")
                }
            }
        }
        .padding(20)
    }
}

/// A key's name with its keyboard shortcut at the far edge.
private struct KeyLabel: View {
    let title: String
    let shortcut: String

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(shortcut)
                .font(.label(11))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}
