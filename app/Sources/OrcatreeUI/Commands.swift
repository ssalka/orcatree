import OrcatreeKit
import SwiftUI

/// The menu bar. Everything a key in the window does is here too, with its shortcut.
public struct OrcatreeCommands: Commands {
    @Bindable var model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Prompt") {
                model.newPrompt()
            }
            .keyboardShortcut("n")
            .disabled(model.isWorking)
            Button("Save as Draft") {
                model.saveDraft()
            }
            .keyboardShortcut("s")
            .disabled(!model.canSaveDraft)
        }
        CommandMenu("Run") {
            Button("Dry Run") {
                model.dryRun()
            }
            .keyboardShortcut("d")
            .disabled(!model.canStart)
            Button("Run") {
                model.run()
            }
            .keyboardShortcut(.return)
            .disabled(!model.canStart)
            Button("Stop") {
                model.stop()
            }
            .keyboardShortcut(".")
            .disabled(!model.isWorking)
            Divider()
            Button("Paste as Prompt") {
                if let text = Pasteboard.text { model.request.prompt = text }
            }
            .keyboardShortcut("v", modifiers: [.command, .shift])
            .disabled(model.isWorking)
            Button("Copy as Command") {
                Pasteboard.copy(model.commandLine)
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            Divider()
            Button("Reload Projects and Modes") {
                Task { await model.refresh() }
            }
            .keyboardShortcut("r")
            if model.doctor?.orca == .stopped {
                Button("Start Orca") {
                    Task { await model.startOrca() }
                }
            }
        }
        CommandMenu("Screen") {
            ForEach(Array(AppModel.Page.allCases.enumerated()), id: \.element) { index, page in
                Button(title(of: page)) {
                    model.page = page
                }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
        }
    }

    private func title(of page: AppModel.Page) -> String {
        switch page {
        case .plan: "Plan"
        case .json: "JSON"
        case .cli: "Command"
        case .prompts: "Prompts"
        }
    }
}
