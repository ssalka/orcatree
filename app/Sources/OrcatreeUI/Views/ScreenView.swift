import AppKit
import OrcatreeKit
import SwiftUI

/// The screen. Its plan page shows the names a run will use, each in its channel's colour,
/// and they fill in as the bridge reports each step. The other pages show the same run as JSON
/// and as a command, and the prompts of earlier runs.
struct ScreenView: View {
    @Bindable var model: AppModel

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            Group {
                switch model.page {
                case .plan: PlanPage(model: model)
                case .json: JSONPage(model: model)
                case .cli: CommandPage(model: model)
                case .prompts: PromptsPage(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Rectangle()
                .fill(Theme.screenLine)
                .frame(height: 1)
            StepStrip(model: model)
        }
        .background(shape.fill(Theme.screen))
        .overlay(shape.strokeBorder(Theme.screenLine, lineWidth: 1))
        .clipShape(shape)
        // The screen is dark in both appearances, so its scrollbars and selection are too.
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Plan

private struct PlanPage: View {
    let model: AppModel

    var body: some View {
        let readout = model.readout
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                ReadoutRow(
                    label: "project", channel: .project, value: readout.project,
                    detail: readout.repo?.tildified, working: model.activeStep == .project)
                ReadoutRow(
                    label: "mode", channel: .mode, value: readout.mode ?? readout.skill.map { "/\($0)" },
                    detail: readout.mode != nil ? readout.skill.map { "/\($0)" } : readout.skill != nil ? "--skill" : nil,
                    empty: "none", working: model.activeStep == .mode)
                ReadoutRow(
                    label: "issue", channel: .issue, value: readout.issue ?? (readout.link == nil ? nil : "linked"),
                    detail: linkDetail(readout), empty: "none", working: model.activeStep == .issue)
                // While you type, the branch blinks while the new name is worked out.
                ReadoutRow(
                    label: "branch", channel: .names, value: readout.branch,
                    empty: model.issueNamesBranch ? "the issue names it"
                        : model.request.usesCodex ? "luna names it" : "haiku names it",
                    working: model.activeStep == .names && readout.branch == nil || model.isNaming)
                // Without an issue key, the session is named after the branch slug, so it blinks
                // with the branch.
                ReadoutRow(
                    label: "session", channel: .names, value: readout.session,
                    empty: "follows from the branch",
                    working: model.activeStep == .names && readout.branch != nil
                        || model.isNaming && readout.issue == nil)
                // What exists and what can be done with it come before the explanation, because
                // an error after the worktree was created can run to many lines.
                if let worktree = readout.worktree {
                    ReadoutRow(label: "worktree", value: worktree.tildified)
                }
                if let terminal = readout.terminal {
                    ReadoutRow(label: "terminal", value: terminal)
                }
                worktreeKeys
                problems
                if let file = readout.promptFile, showsPromptFile {
                    ReadoutRow(label: "prompt", value: file.tildified)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func linkDetail(_ readout: Readout) -> String? {
        guard let link = readout.link else { return nil }
        if link.value.contains("://") {
            return link.value.replacingOccurrences(of: "https://", with: "")
        }
        return link.flag == "--linear-issue" ? "linear" : nil
    }

    /// The prompt file is listed once the plan or the run is complete. After a failure the
    /// error says what matters, and it gets the room.
    private var showsPromptFile: Bool {
        switch model.phase {
        case .planned, .done: true
        default: false
        }
    }

    /// The error, or what's wrong with the issue field, and the warnings.
    @ViewBuilder private var problems: some View {
        if case .failed(let failure, _) = model.phase {
            Note(
                color: Theme.red,
                title: "\(failure.code.replacingOccurrences(of: "_", with: " ")) · exit \(failure.exit)",
                text: failure.message)
        } else if let problem = model.issueProblem {
            Note(color: Theme.amber, title: "issue", text: problem)
        }
        ForEach(model.warnings, id: \.self) { warning in
            Note(color: Theme.amber, title: "warning", text: warning)
        }
    }

    /// What can be done with the worktree, once there is one: after a run, and after a failure
    /// that left the worktree behind.
    @ViewBuilder private var worktreeKeys: some View {
        switch model.phase {
        case .done(let result):
            keys(worktree: result.worktree.path, command: nil)
        case .failed(let failure, _):
            if let worktree = failure.worktree {
                keys(worktree: worktree.path, command: failure.command)
            }
        default:
            EmptyView()
        }
    }

    private func keys(worktree: String, command: String?) -> some View {
        FlowLayout(spacing: 6) {
            if let command {
                ScreenKey("copy launch command") {
                    Pasteboard.copy(command)
                }
                .help("Copy the command that starts the agent in this worktree with the same prompt")
            }
            ScreenKey("show in finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: worktree)])
            }
            ScreenKey("copy path") {
                Pasteboard.copy(worktree)
            }
        }
        .padding(.top, 2)
        .padding(.leading, 16)
    }
}

/// One name on the screen. The square is lit once the value is known, and it blinks while the
/// step that works the value out is running. A value is set in the monospaced face. What stands
/// in for a missing one is a description, so it's set in the label face, as on the body.
private struct ReadoutRow: View {
    let label: String
    var channel: Channel?
    var value: String?
    var detail: String?
    /// What to say while there's no value.
    var empty = "none"
    var working = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var blink = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            RoundedRectangle(cornerRadius: 1)
                .fill(lamp)
                .frame(width: 6, height: 6)
                .opacity(working && blink ? 0.25 : 1)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1.5 }
                .frame(width: 16, alignment: .leading)
            Text(label)
                .font(.label(10.5))
                .foregroundStyle(Theme.screenDim)
                .frame(width: 60, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Group {
                    if let value {
                        Text(value)
                            .font(.mono(12.5))
                            .foregroundStyle(channel?.color ?? Theme.screenText)
                            .textSelection(.enabled)
                            // A value lands: it sharpens into place rather than snapping in.
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: -4)))
                    } else {
                        Text(empty)
                            .font(.label(12))
                            .foregroundStyle(Theme.screenDim)
                            .transition(.opacity)
                    }
                }
                .lineLimit(2)
                .truncationMode(.middle)
                if let detail, value != nil {
                    Text(detail)
                        .font(.mono(10.5))
                        .foregroundStyle(Theme.screenDim)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.22), value: value)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue([value ?? empty, detail].compactMap { $0 }.joined(separator: ", "))
        .onChange(of: working, initial: true) { _, working in
            blink = false
            guard working, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) {
                blink = true
            }
        }
    }

    private var lamp: Color {
        guard let channel else { return .clear }
        return value == nil && !working ? Theme.screenOff : channel.color
    }
}

/// A warning or an error under the names.
private struct Note: View {
    let color: Color
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.label(10.5))
                .foregroundStyle(color)
            Text(text)
                .font(.mono(11))
                .foregroundStyle(Theme.screenText)
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, 16)
        .accessibilityElement(children: .combine)
    }
}

/// A small key on the screen.
private struct ScreenKey: View {
    let title: String
    let action: () -> Void

    @State private var hovering = false

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.label(10.5))
                .foregroundStyle(hovering ? Theme.screen : Theme.screenText)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(RoundedRectangle(cornerRadius: 4).fill(hovering ? Theme.screenText : .clear))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.screenDim, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - JSON and command

private struct JSONPage: View {
    let model: AppModel

    var body: some View {
        if let json = model.jsonText {
            ScrollView {
                Text(json)
                    .font(.mono(11.5))
                    .foregroundStyle(Theme.screenText)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            ScreenHint("A dry run or a run prints its result here as JSON, the way --json does on the command line.")
        }
    }
}

private struct CommandPage: View {
    let model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                CommandBlock(title: "the same request on the command line", commands: [model.commandLine])
                if !model.plannedCommands.isEmpty {
                    CommandBlock(title: "a run would call", commands: model.plannedCommands)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Commands, each wrapped at its spaces only. Text on its own also breaks at hyphens, which
/// would split a flag such as --json in two. The copy key takes them whole.
private struct CommandBlock: View {
    let title: String
    let commands: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.label(10.5))
                .foregroundStyle(Theme.screenDim)
            ForEach(commands, id: \.self) { command in
                FlowLayout(spacing: 7, lineSpacing: 5) {
                    ForEach(Array(command.split(separator: " ").enumerated()), id: \.offset) { _, word in
                        Text(word)
                            .font(.mono(11.5))
                            .foregroundStyle(Theme.screenText)
                            // For a word that's longer than the line and wraps inside itself.
                            .lineSpacing(5)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(command)
            }
        }
    }
}

private struct ScreenHint: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.label(12))
            .foregroundStyle(Theme.screenDim)
            .lineSpacing(4)
            .padding(16)
            .frame(maxWidth: 300, alignment: .leading)
    }
}

// MARK: - Prompts

/// The drafts, and under them the prompts of earlier runs.
private struct PromptsPage: View {
    let model: AppModel

    var body: some View {
        if model.promptFiles.isEmpty && model.drafts.isEmpty {
            ScreenHint("Drafts you save, and the prompt of every run, are kept here. Pick one to put it back in the editor and run it.")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !model.drafts.isEmpty {
                        SectionTitle("drafts")
                        ForEach(model.drafts) { draft in
                            DraftRow(
                                draft: draft, project: projectName(of: draft),
                                isOpen: model.openDraft?.id == draft.id,
                                use: { model.use(draft) }, delete: { model.delete(draft) })
                        }
                    }
                    if !model.promptFiles.isEmpty {
                        SectionTitle("earlier runs")
                        ForEach(model.promptFiles) { file in
                            PromptRow(file: file) {
                                model.use(file)
                            }
                        }
                    }
                }
                .padding(.bottom, 6)
            }
        }
    }

    /// The project's name, or its id when Orca no longer has it.
    private func projectName(of draft: Draft) -> String? {
        guard let id = draft.request.project else { return nil }
        return model.projects.first { $0.id == id }?.name ?? id
    }
}

private struct SectionTitle: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.label(10.5))
            .foregroundStyle(Theme.screenDim)
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 3)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A draft: its project and mode, then its prompt. Clicking it puts the prompt and its options
/// back in the editor. Under the pointer, a key deletes it.
private struct DraftRow: View {
    let draft: Draft
    let project: String?
    /// True while the editor holds the draft.
    let isOpen: Bool
    let use: () -> Void
    let delete: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: use) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(project ?? "no project")
                        .font(.mono(12))
                        .foregroundStyle(project == nil ? Theme.screenDim : Channel.project.color)
                    if let mode {
                        Text(mode)
                            .font(.mono(12))
                            .foregroundStyle(Channel.mode.color)
                    }
                    ImageCount(count: draft.request.images.count)
                    Spacer(minLength: 8)
                    Group {
                        if isOpen {
                            Text("in the editor")
                        } else {
                            Text(draft.saved, format: .relative(presentation: .numeric, unitsStyle: .narrow))
                        }
                    }
                    .font(.label(10.5))
                    .foregroundStyle(Theme.screenDim)
                    .opacity(hovering ? 0 : 1)
                }
                .lineLimit(1)
                .truncationMode(.middle)
                Text(summary)
                    .font(.label(11.5))
                    .foregroundStyle(Theme.screenText.opacity(0.86))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hovering ? Theme.screenHover : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Put this draft back in the editor with its options")
        .overlay(alignment: .topTrailing) {
            if hovering {
                ScreenKey("delete", action: delete)
                    .help("Move this draft to the Trash")
                    .padding(.trailing, 12)
                    .padding(.top, 5)
            }
        }
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Use This Draft", action: use)
            Button("Move to Trash", action: delete)
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([draft.url])
            }
        }
    }

    /// The mode as the plan page shows it: its name, or /skill for the other key.
    private var mode: String? {
        draft.request.mode ?? draft.request.skill?.trimmed.droppingSlash.nonEmpty.map { "/\($0)" }
    }

    /// The prompt, or the issue when it stands in for the prompt. The app doesn't save a draft
    /// that has neither, but a file edited by hand can.
    private var summary: String {
        draft.request.prompt.trimmed.nonEmpty
            ?? draft.request.issue.trimmed.nonEmpty.map { "issue \($0)" }
            ?? "no prompt or issue"
    }
}

/// How many images a draft or an earlier run has, beside its names. Nothing shows without any.
private struct ImageCount: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text(count == 1 ? "1 image" : "\(count) images")
                .font(.label(10.5))
                .foregroundStyle(Theme.screenDim)
        }
    }
}

/// An earlier run's prompt. Clicking it puts the prompt back in the editor. Under the pointer, a
/// key offers the command that starts that session again.
private struct PromptRow: View {
    let file: PromptFile
    let use: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: use) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(file.session)
                        .font(.mono(12))
                        .foregroundStyle(Channel.names.color)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    ImageCount(count: file.images.count)
                    Spacer(minLength: 8)
                    Text(file.modified, format: .relative(presentation: .numeric, unitsStyle: .narrow))
                        .font(.label(10.5))
                        .foregroundStyle(Theme.screenDim)
                        .opacity(hovering ? 0 : 1)
                }
                Text(file.promptText)
                    .font(.label(11.5))
                    .foregroundStyle(Theme.screenText.opacity(0.86))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hovering ? Theme.screenHover : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Put this prompt back in the editor")
        .overlay(alignment: .topTrailing) {
            if hovering {
                ScreenKey("copy restart command") {
                    Pasteboard.copy(file.restartCommand)
                }
                .help("Copy the command that starts this session again with the same prompt")
                .padding(.trailing, 12)
                .padding(.top, 5)
            }
        }
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Use This Prompt", action: use)
            Button("Copy the Command That Restarts It") {
                Pasteboard.copy(file.restartCommand)
            }
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
            }
        }
    }
}

// MARK: - Steps

/// The eight steps of a run as lamps with their names under them, and one line that says where
/// things stand.
private struct StepStrip: View {
    let model: AppModel

    var body: some View {
        let status = model.status
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 5) {
                ForEach(Step.allCases, id: \.self) { step in
                    StepLamp(step: step, lamp: model.lamp(for: step))
                }
            }
            Text(status.text)
                .font(.label(11))
                .foregroundStyle(color(for: status.tone))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
                .animation(.easeOut(duration: 0.18), value: status.text)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func color(for tone: AppModel.Tone) -> Color {
        switch tone {
        case .quiet: Theme.screenDim
        case .active: Channel.names.color
        case .good: Channel.mode.color
        case .bad: Theme.red
        }
    }
}

private struct StepLamp: View {
    let step: Step
    let lamp: AppModel.Lamp

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var blink = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(color)
                .frame(maxWidth: .infinity, minHeight: 5, maxHeight: 5)
                .opacity(lamp == .active && blink ? 0.3 : 1)
                .animation(.easeOut(duration: 0.18), value: lamp)
            Text(step.legend)
                .font(.label(8.5))
                .foregroundStyle(lamp == .off ? Theme.screenDim : Theme.screenText)
                .lineLimit(1)
                .fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(step.rawValue): \(description)")
        .onChange(of: lamp, initial: true) { _, lamp in
            blink = false
            guard lamp == .active, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) {
                blink = true
            }
        }
    }

    private var color: Color {
        switch lamp {
        case .off: Theme.screenOff
        case .done: Theme.screenText
        case .active: Channel.names.color
        case .failed: Theme.red
        }
    }

    private var description: String {
        switch lamp {
        case .off: "not started"
        case .done: "done"
        case .active: "running"
        case .failed: "failed"
        }
    }
}

extension Step {
    /// The step's name under its lamp. The first step checks the tools and Orca, which the
    /// header calls by those names too.
    fileprivate var legend: String {
        self == .dependencies ? "tools" : rawValue
    }
}
