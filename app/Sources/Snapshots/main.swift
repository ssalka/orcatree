import AppKit
import OrcatreeKit
import OrcatreeUI
import SwiftUI

// Draws the window in each of its states to a PNG, in both appearances, without showing it and
// without Orca. The states are made up here, so the pictures are the same on every machine.
//
//   swift run --package-path app Snapshots <output folder>

let arguments = CommandLine.arguments.dropFirst()
guard let folder = arguments.first.map({ URL(fileURLWithPath: $0, isDirectory: true) }) else {
    FileHandle.standardError.write(Data("usage: Snapshots <output folder>\n".utf8))
    exit(2)
}
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

_ = NSApplication.shared

// Every path is under a made-up home folder, which the window shows as ~.
let home = "/Users/richard"
Display.home = home
let prompt = "Rework the Weissman score panel on the upload page (ENG-812)"
let userConfig = "\(home)/.config/orcatree/config.yaml"
let repo = "\(home)/Code/pied-piper"
let repoConfig = "\(repo)/.orcatree.yaml"
let worktreePath = "\(home)/orca/workspaces/pied-piper/eng-812-weissman-score-panel"
let promptFile = "\(home)/.local/state/orcatree/prompts/grill-eng-812.md"
let link = IssueLink(flag: "--linear-issue", value: "ENG-812")

func base() -> AppModel.Preview {
    var preview = AppModel.Preview()
    preview.doctor = Doctor(
        version: "0.3.1",
        dependencies: [
            Dependency(name: "orca", path: "/opt/homebrew/bin/orca"),
            Dependency(name: "claude", path: "\(home)/.local/bin/claude"),
            Dependency(name: "jq", path: "/usr/bin/jq"),
            Dependency(name: "git", path: "/usr/bin/git"),
            Dependency(name: "yq", path: "/opt/homebrew/bin/yq"),
        ],
        orca: .running, userConfig: userConfig,
        promptDir: "\(home)/.local/state/orcatree/prompts", draftDir: "\(home)/.local/state/orcatree/drafts")
    preview.projects = [
        Project(id: "github:pied-piper/pied-piper", name: "pied-piper", path: repo),
        Project(id: "repo:r-aviato-ios", name: "aviato-ios-app", path: "\(home)/Code/aviato-ios-app"),
        Project(id: "repo:r-aviato-web", name: "aviato-web", path: "\(home)/Code/aviato-web"),
        Project(id: "github:example/remote-only", name: "remote-only"),
    ]
    preview.modeList = ModeList(
        project: "pied-piper", projectId: "github:pied-piper/pied-piper",
        modes: [
            Mode(name: "grill", skill: "grill-me", prefix: "grill", file: userConfig),
            Mode(name: "proto", skill: "prototype", prefix: "proto", file: userConfig),
            Mode(name: "impeccable", skill: "impeccable", prefix: "impeccable", file: userConfig),
            Mode(name: "dispatch", skill: "dispatch", prefix: "manager", file: repoConfig),
        ],
        userConfig: userConfig, repoConfig: repoConfig)
    preview.worktrees = [
        Worktree(id: "r-pied-piper::\(repo)", path: repo, name: "pied-piper", branch: "main", main: true),
        Worktree(
            id: "r-pied-piper::\(home)/orca/workspaces/pied-piper/middle-out", path: "\(home)/orca/workspaces/pied-piper/middle-out",
            name: "middle-out", branch: "gilfoyle/middle-out"),
    ]
    preview.request.project = "github:pied-piper/pied-piper"
    return preview
}

func typed() -> AppModel.Preview {
    var preview = base()
    preview.request.prompt = prompt
    preview.request.start = .mode("grill")
    preview.detected = IssueReference(issue: "ENG-812", link: link)
    preview.slug = "weissman-score-panel"
    return preview
}

let plan = Plan(
    project: "pied-piper", mode: "grill", skill: "grill-me", issue: "ENG-812",
    branch: "eng-812-weissman-score-panel", session: "grill-eng-812", promptFile: promptFile,
    commands: [
        [
            "orca", "worktree", "create", "--name", "eng-812-weissman-score-panel", "--project",
            "github:pied-piper/pied-piper", "--json", "--no-parent", "--activate", "--linear-issue", "ENG-812",
        ],
        [
            "orca", "terminal", "create", "--worktree", "path:<worktree path>", "--title", "grill-eng-812",
            "--focus", "--command", "claude --name grill-eng-812 -- \"$(cat \(promptFile))\"", "--json",
        ],
    ],
    repo: repo, link: link)

let resultJSON = """
    {"event":"result","project":"pied-piper","mode":"grill","skill":"grill-me","issue":"ENG-812",\
    "branch":"eng-812-weissman-score-panel","session":"grill-eng-812",\
    "worktree":{"id":"r-pied-piper::/Users/richard/orca/workspaces/pied-piper/eng-812-weissman-score-panel",\
    "path":"/Users/richard/orca/workspaces/pied-piper/eng-812-weissman-score-panel"},\
    "terminal":"term_4f1c2a","promptFile":"/Users/richard/.local/state/orcatree/prompts/grill-eng-812.md"}
    """

var states: [(name: String, preview: AppModel.Preview)] = []

states.append(("empty", base()))
states.append(("typed", typed()))

// The other key takes a skill you haven't made a mode for.
var other = typed()
other.request.start = .skill("brainstorming")
states.append(("other", other))

var working = typed()
working.phase = .working(.run)
working.step = .names
working.state = RunState(
    project: "pied-piper", repo: repo, mode: "grill", skill: "grill-me", issue: "ENG-812", link: link)
states.append(("working", working))

var planned = typed()
planned.phase = .planned(plan)
planned.warnings = ["the --grill mode in ~/Code/pied-piper/.orcatree.yaml replaces the one in ~/.config/orcatree/config.yaml"]
states.append(("planned", planned))

var command = typed()
command.phase = .planned(plan)
command.request.model = "opus"
command.request.background = true
command.page = .cli
states.append(("command", command))

// After a run, the controls start over for the next prompt. Only the project stays.
var done = base()
done.phase = .done(
    RunResult(
        project: "pied-piper", mode: "grill", skill: "grill-me", issue: "ENG-812",
        branch: "eng-812-weissman-score-panel", session: "grill-eng-812",
        worktree: WorktreeReference(id: "r-pied-piper::\(worktreePath)", path: worktreePath),
        terminal: "term_4f1c2a", promptFile: promptFile, repo: repo, link: link))
done.finalJSON = resultJSON
states.append(("done", done))

var json = done
json.page = .json
states.append(("json", json))

var failed = typed()
failed.request.base = "release/2.0"
failed.phase = .failed(
    BridgeFailure(
        code: "base_not_found",
        message: "--base \"release/2.0\" isn't a branch, tag or commit in ~/Code/pied-piper",
        step: .mode, exit: 2),
    .run)
failed.step = .mode
failed.state = RunState(project: "pied-piper", repo: repo, mode: "grill", skill: "grill-me")
states.append(("failed", failed))

var stranded = typed()
stranded.phase = .failed(
    BridgeFailure(
        code: "setup_timeout",
        message: "Orca still hadn't copied .mcp.json from .worktreeinclude after 60s. The worktree is at \(worktreePath.replacingOccurrences(of: home, with: "~")). To start Claude there yourself: cd \(worktreePath.replacingOccurrences(of: home, with: "~")) && claude --name grill-eng-812 -- \"$(cat ~/.local/state/orcatree/prompts/grill-eng-812.md)\"",
        worktree: WorktreeReference(id: "r-pied-piper::\(worktreePath)", path: worktreePath),
        step: .setup, exit: 1,
        command: "cd \(worktreePath) && claude --name grill-eng-812 -- \"$(cat \(promptFile))\""),
    .run)
stranded.step = .setup
stranded.state = RunState(
    project: "pied-piper", repo: repo, mode: "grill", skill: "grill-me", issue: "ENG-812", link: link,
    branch: "eng-812-weissman-score-panel", session: "grill-eng-812", promptFile: promptFile,
    worktree: WorktreeReference(id: "r-pied-piper::\(worktreePath)", path: worktreePath))
states.append(("stranded", stranded))

var prompts = base()
prompts.page = .prompts
let now = Date()
prompts.promptFiles = [
    PromptFile(
        session: "grill-eng-812", url: URL(fileURLWithPath: promptFile), modified: now.addingTimeInterval(-240),
        text: "/grill-me \(prompt)"),
    PromptFile(
        session: "proto-drag-to-reorder-nodes", url: URL(fileURLWithPath: "/tmp/a.md"),
        modified: now.addingTimeInterval(-3 * 3600), text: "/prototype Try drag-to-reorder for PiperNet's node list"),
    PromptFile(
        session: "impeccable-eng-901", url: URL(fileURLWithPath: "/tmp/b.md"),
        modified: now.addingTimeInterval(-26 * 3600),
        text: "/impeccable Polish the empty states in the Pied Piper file browser (https://linear.app/pied-piper/issue/ENG-901/file-browser-empty-states)"),
    PromptFile(
        session: "lead-dark-mode-toggle", url: URL(fileURLWithPath: "/tmp/c.md"),
        modified: now.addingTimeInterval(-4 * 86400), text: "Add a dark mode toggle to settings"),
]

// Drafts keep every option, so a draft row shows its project and mode as well as its prompt.
func draft(_ name: String, age: TimeInterval, _ change: (inout RunRequest) -> Void) -> Draft {
    var request = RunRequest()
    change(&request)
    return Draft(
        url: URL(fileURLWithPath: "\(home)/.local/state/orcatree/drafts/\(name).json"), request: request,
        saved: now.addingTimeInterval(-age))
}
let drafts = [
    draft("conjoined-triangles", age: 600) {
        $0.project = "github:pied-piper/pied-piper"
        $0.start = .mode("grill")
        $0.prompt = "Replace the conjoined triangles diagram on the pitch page with the new compression chart (ENG-844)"
    },
    draft("issue-only", age: 2 * 3600) {
        $0.project = "repo:r-aviato-web"
        $0.issue = "AVI-12"
    },
    draft("box", age: 2 * 86400) {
        $0.project = "github:pied-piper/pied-piper"
        $0.start = .skill("brainstorming")
        $0.prompt = "Ways to ship the Box without touching the platform team's code"
    },
]
prompts.drafts = drafts
states.append(("prompts", prompts))

// A draft put back in the editor. Saving updates it.
var drafted = typed()
drafted.request.prompt = drafts[0].request.prompt
drafted.detected = IssueReference(issue: "ENG-844", link: IssueLink(flag: "--linear-issue", value: "ENG-844"))
drafted.slug = "compression-chart-pitch-page"
drafted.drafts = drafts
drafted.openDraft = drafts[0]
drafted.page = .prompts
states.append(("draft-open", drafted))

// Right after a save, the controls have started over and the status line says where it went.
var saved = base()
saved.drafts = drafts
saved.savedDraft = drafts[0]
states.append(("draft-saved", saved))

var stopped = AppModel.Preview()
stopped.doctor = base().doctor
stopped.doctor?.orca = .stopped
stopped.modeList = ModeList(
    project: nil, projectId: nil, modes: Array(base().modeList!.modes.prefix(3)), userConfig: userConfig,
    repoConfig: nil)
stopped.request.prompt = prompt
states.append(("orca-stopped", stopped))

var missing = base()
missing.doctor?.dependencies[4] = Dependency(
    name: "yq", path: nil, problem: "yq isn't on PATH. Install mikefarah's yq v4 with: brew install yq")
states.append(("missing-tool", missing))

@MainActor
func render(_ view: some View, size: CGSize, dark: Bool, to url: URL) throws {
    let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
    hosting.frame = NSRect(origin: .zero, size: size)
    let window = NSWindow(
        contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.contentView = hosting
    hosting.layoutSubtreeIfNeeded()
    // Give SwiftUI a moment to finish what it does after the first layout.
    RunLoop.main.run(until: Date().addingTimeInterval(0.25))
    guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
        throw CocoaError(.fileWriteUnknown)
    }
    hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    try png.write(to: url)
}

@MainActor
func model(showing preview: AppModel.Preview) -> AppModel {
    let suite = "orcatree.snapshots"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    let model = AppModel(defaults: defaults)
    model.show(preview)
    return model
}

let only = arguments.dropFirst().first
try MainActor.assumeIsolated {
    for dark in [false, true] {
        let suffix = dark ? "-dark" : ""
        for state in states where only == nil || only == state.name {
            try render(
                ContentView(model: model(showing: state.preview)), size: CGSize(width: 960, height: 640),
                dark: dark, to: folder.appendingPathComponent("\(state.name)\(suffix).png"))
        }
        if only == nil || only == "settings" {
            try render(
                SettingsView(model: model(showing: base())), size: CGSize(width: 620, height: 640),
                dark: dark, to: folder.appendingPathComponent("settings\(suffix).png"))
        }
    }
}
print("wrote the snapshots to \(folder.path)")
