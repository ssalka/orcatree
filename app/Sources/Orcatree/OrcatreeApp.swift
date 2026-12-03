import AppKit
import OrcatreeUI
import SwiftUI

@main
struct OrcatreeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Orcatree", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 900, minHeight: 600)
                // The header takes the place of the title bar, beside the window's buttons.
                .ignoresSafeArea(.container, edges: .top)
                .background(WindowChrome())
                .task { await model.start() }
                // Coming back to the app is when a project, a mode or a tool may have changed.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    guard !model.isWorking, model.doctor != nil else { return }
                    Task { await model.refresh() }
                }
                // A run takes a while, and the usual thing is to go back to Orca meanwhile. So
                // when it ends with the app in the background, the Dock icon says so.
                .onChange(of: model.isWorking) { _, working in
                    if !working, !NSApp.isActive {
                        NSApp.requestUserAttention(.informationalRequest)
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 960, height: 640)
        .commands { OrcatreeCommands(model: model) }

        Settings {
            SettingsView(model: model)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

/// Sets the window up for a header in place of a title bar. An empty unified toolbar makes the
/// title bar as tall as the header, which centres the close, minimise and zoom buttons on it. The
/// window can be dragged by any part of the body, since there's no title bar to hold.
private struct WindowChrome: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { [weak view] in
            guard let window = view?.window else { return }
            window.isMovableByWindowBackground = true
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            window.titleVisibility = .hidden
            window.toolbar = NSToolbar(identifier: "orcatree.header")
            window.toolbarStyle = .unified
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
