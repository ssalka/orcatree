import AppKit
import OrcatreeKit
import SwiftUI

/// The settings window: the environment variables the library reads, the tools it needs, and
/// the modes in the selected project with the file each comes from.
public struct SettingsView: View {
    @Bindable var model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                section("environment", note: "An empty field keeps what your shell sets, or the default.") {
                    ForEach(EnvironmentSetting.all) { setting in
                        EnvironmentRow(model: model, setting: setting)
                    }
                }
                Rule()
                section("tools", note: toolsNote) {
                    if let doctor = model.doctor {
                        ForEach(doctor.dependencies) { dependency in
                            ToolRow(dependency: dependency)
                        }
                    }
                }
                Rule()
                section("modes", note: modesNote) {
                    ConfigRow(label: "your config", path: model.modeList?.userConfig ?? model.doctor?.userConfig)
                    if let repoConfig = model.modeList?.repoConfig {
                        ConfigRow(label: "\(model.modeList?.project ?? "repo") config", path: repoConfig)
                    }
                    ForEach(model.notices, id: \.self) { notice in
                        Text(notice)
                            .font(.mono(11))
                            .foregroundStyle(Theme.redOnBody)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !model.modes.isEmpty {
                        ModeTable(modes: model.modes, userConfig: model.modeList?.userConfig)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 620, height: 640)
        .background(Theme.body)
        .tint(Theme.accent)
    }

    /// Only the picked agent's tools count, as for the header's lamp: an agent you don't use can
    /// be missing.
    private var toolsNote: String {
        guard let doctor = model.doctor else { return "Looking for them." }
        let agent = model.request.agentCommand
        return doctor.missingTool(for: agent) == nil
            ? "A run needs Orca, jq, git, yq and the agent you pick. Everything a \(agent) run needs was found with your shell's PATH."
            : "A run needs Orca, jq, git, yq and the agent you pick. After installing a tool, come back to this window to check again."
    }

    private var modesNote: String {
        if model.modes.isEmpty {
            return "No modes yet. A mode starts the prompt with a skill. Define them in your config or in a repo's .orcatree.yaml."
        }
        if let project = model.modeList?.project {
            return "The modes in \(project). When both files define a mode, the repo's wins."
        }
        return "Your modes. A project's .orcatree.yaml can add more."
    }

    private func section(
        _ title: String, note: String, @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.light(17))
                    .foregroundStyle(Theme.ink)
                Text(note)
                    .font(.label(11.5))
                    .foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
    }
}

/// One environment variable: its name, a field for the value, and what it does.
private struct EnvironmentRow: View {
    let model: AppModel
    let setting: EnvironmentSetting

    @State private var text = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(setting.label)
                    .font(.label(11.5))
                    .foregroundStyle(Theme.ink)
                Text(setting.name)
                    .font(.mono(9.5))
                    .foregroundStyle(Theme.inkSoft)
            }
            .frame(width: 176, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                WellTextField(label: setting.label, text: $text, placeholder: placeholder)
                Text(setting.help)
                    .font(.label(10.5))
                    .foregroundStyle(Theme.inkSoft)
            }
        }
        .onAppear { text = model.setting(setting) }
        .onChange(of: text) { _, text in
            if text != model.setting(setting) {
                model.set(setting, to: text)
            }
        }
    }

    private var placeholder: String {
        if let inherited = model.inherited(setting) {
            return "\(inherited.tildified)  (from your shell)"
        }
        return setting.fallback
    }
}

private struct ToolRow: View {
    let dependency: Dependency

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(dependency.problem == nil ? Channel.mode.color : Theme.redOnBody)
                    .overlay(RoundedRectangle(cornerRadius: 1.5).strokeBorder(.black.opacity(0.2), lineWidth: 1))
                    .frame(width: 8, height: 8)
                Text(dependency.name)
                    .font(.mono(12))
                    .foregroundStyle(Theme.ink)
            }
            .frame(width: 176, alignment: .leading)
            Text(dependency.problem ?? dependency.path?.tildified ?? "")
                .font(.mono(11.5))
                .foregroundStyle(dependency.problem == nil ? Theme.inkSoft : Theme.redOnBody)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A config file, with keys to open it and to show it in Finder.
private struct ConfigRow: View {
    let label: String
    let path: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.label(11.5))
                .foregroundStyle(Theme.ink)
                .frame(width: 176, alignment: .leading)
            if let path {
                let exists = FileManager.default.fileExists(atPath: path)
                Text(path.tildified)
                    .font(.mono(11.5))
                    .foregroundStyle(Theme.inkSoft)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Spacer(minLength: 8)
                Button(exists ? "open" : "create") {
                    open(path, exists: exists)
                }
                .buttonStyle(KeyStyle(height: 22))
                .help(exists ? "Open the file in your editor" : "Make the file with an empty list of modes, and open it")
                Button("show") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
                .buttonStyle(KeyStyle(height: 22))
                .disabled(!exists)
                .help("Show the file in Finder")
            }
        }
    }

    private func open(_ path: String, exists: Bool) {
        let url = URL(fileURLWithPath: path)
        if !exists {
            let starter = """
                # orcatree modes. Each one is a flag that starts the prompt with a skill's slash command.
                # https://github.com/ssalka/orcatree#config
                #
                # modes:
                #   grill:
                #     skill: grill-me

                modes: {}

                """
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? starter.write(to: url, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(url)
    }
}

private struct ModeTable: View {
    let modes: [Mode]
    let userConfig: String?

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 18, verticalSpacing: 8) {
            GridRow {
                ForEach(["flag", "starts with", "session prefix", "from"], id: \.self) { title in
                    Text(title)
                        .font(.label(10.5))
                        .foregroundStyle(Theme.inkSoft)
                }
            }
            ForEach(modes) { mode in
                GridRow {
                    Text("--\(mode.name)")
                    Text("/\(mode.skill)")
                    Text(mode.prefix)
                    Text(source(of: mode))
                        .foregroundStyle(Theme.inkSoft)
                }
                .font(.mono(11.5))
                .foregroundStyle(Theme.ink)
            }
        }
        .padding(.top, 4)
        .textSelection(.enabled)
    }

    private func source(of mode: Mode) -> String {
        if mode.file == userConfig { return "your config" }
        return mode.replaces ? ".orcatree.yaml, replacing yours" : ".orcatree.yaml"
    }
}
