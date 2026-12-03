import AppKit
import SwiftUI

/// The prompt: a plain multi-line text view. It's an NSTextView, because that's the one way to
/// set the caret and selection colours, and to turn off the substitutions that would rewrite
/// quotes and dashes in a prompt.
struct PromptEditor: View {
    @Binding var text: String
    var problem = false

    @Environment(\.isEnabled) private var isEnabled
    @State private var focused = false

    var body: some View {
        PromptTextView(text: $text, focused: $focused)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text("what should claude do? an issue key or url in here links the worktree to it")
                        .font(.custom("HelveticaNeue", fixedSize: 14))
                        .foregroundStyle(Theme.inkFaint)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            // While a run is going the prompt can't be edited, and it dims like the keys do.
            .opacity(isEnabled ? 1 : 0.45)
            .well(focused: focused && isEnabled, problem: problem)
            .accessibilityLabel("prompt")
    }
}

private struct PromptTextView: NSViewRepresentable {
    @Binding var text: String
    @Binding var focused: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.borderType = .noBorder

        let view = FocusTextView()
        view.delegate = context.coordinator
        view.onFocusChange = { [weak coordinator = context.coordinator] in coordinator?.focusChanged($0) }
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = NSFont(name: "HelveticaNeue", size: 14) ?? .systemFont(ofSize: 14)
        view.textColor = NSColor(Theme.ink)
        view.insertionPointColor = NSColor(Theme.accent)
        view.selectedTextAttributes = [
            .backgroundColor: NSColor(Theme.accent).withAlphaComponent(0.28)
        ]
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        view.defaultParagraphStyle = paragraph
        view.typingAttributes[.paragraphStyle] = paragraph
        view.textContainerInset = NSSize(width: 9, height: 12)
        // A prompt is read by a program, so nothing in it gets "corrected".
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.string = text
        view.isEditable = context.environment.isEnabled
        scroll.documentView = view
        // The window opens ready to type in.
        DispatchQueue.main.async { [weak view] in
            if let view, view.window?.firstResponder === view.window {
                view.window?.makeFirstResponder(view)
            }
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? NSTextView else { return }
        if view.string != text {
            view.string = text
        }
        // An NSTextView isn't a control, so SwiftUI's disabled state has to be passed on by
        // hand. The text stays selectable, so it can still be copied during a run.
        if view.isEditable != context.environment.isEnabled {
            view.isEditable = context.environment.isEnabled
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PromptTextView

        init(_ parent: PromptTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
        }

        func focusChanged(_ focused: Bool) {
            parent.focused = focused
        }
    }
}

/// Reports when it gets and loses the keyboard, so the frame around it can show that.
private final class FocusTextView: NSTextView {
    var onFocusChange: ((Bool) -> Void)?

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onFocusChange?(true) }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { onFocusChange?(false) }
        return resigned
    }
}
