import AppKit
import OrcatreeKit
import SwiftUI

/// The prompt: a plain multi-line text view, with the prompt's images in a row along the bottom.
/// It's an NSTextView, because that's the one way to set the caret and selection colours, and to
/// turn off the substitutions that would rewrite quotes and dashes in a prompt.
///
/// Images dropped anywhere on it, or pasted into the text, go in the row. A drag or paste of
/// anything else does what it always does in a text view.
struct PromptEditor: View {
    @Binding var text: String
    var images: [String] = []
    var problem = false
    var addImages: ([ImageSource]) -> Void = { _ in }
    var removeImage: (String) -> Void = { _ in }

    @Environment(\.isEnabled) private var isEnabled
    @State private var focused = false
    /// True while images are dragged over the prompt.
    @State private var dropping = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        PromptBoxView(
            text: $text, images: images, isEnabled: isEnabled, focused: $focused,
            dropping: $dropping, addImages: addImages, removeImage: removeImage
        )
        .well(focused: focused && isEnabled, problem: problem)
        // A drop is an action, so the frame takes the action colour while it's on offer.
        .overlay(shape.strokeBorder(Theme.accent, lineWidth: 1.5).opacity(dropping ? 1 : 0))
        .animation(.easeOut(duration: 0.12), value: dropping)
    }
}

private struct PromptBoxView: NSViewRepresentable {
    @Binding var text: String
    let images: [String]
    let isEnabled: Bool
    @Binding var focused: Bool
    @Binding var dropping: Bool
    let addImages: ([ImageSource]) -> Void
    let removeImage: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> PromptBox {
        let box = PromptBox()
        let view = box.textView
        view.delegate = context.coordinator
        view.onFocusChange = { [weak coordinator = context.coordinator] in coordinator?.parent.focused = $0 }
        box.drop.onImages = { [weak coordinator = context.coordinator] in coordinator?.parent.addImages($0) }
        box.drop.onOffer = { [weak coordinator = context.coordinator] offered in
            guard let coordinator, coordinator.parent.dropping != offered else { return }
            coordinator.parent.dropping = offered
        }
        view.string = text
        view.isEditable = isEnabled
        // The window opens ready to type in.
        DispatchQueue.main.async { [weak view] in
            if let view, view.window?.firstResponder === view.window {
                view.window?.makeFirstResponder(view)
            }
        }
        return box
    }

    func updateNSView(_ box: PromptBox, context: Context) {
        context.coordinator.parent = self
        let view = box.textView
        if view.string != text {
            view.string = text
        }
        // An NSTextView isn't a control, so SwiftUI's disabled state has to be passed on by
        // hand. The text stays selectable, so it can still be copied during a run.
        if view.isEditable != isEnabled {
            view.isEditable = isEnabled
        }
        // While a run is going the prompt can't be edited, and it dims like the keys do. The
        // fade stays as it is, so it still hides what it covers, and the images dim themselves.
        box.scroll.alphaValue = isEnabled ? 1 : 0.45
        box.drop.isEnabled = isEnabled
        box.show(images: images, isEnabled: isEnabled) { [weak coordinator = context.coordinator] in
            coordinator?.parent.removeImage($0)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PromptBoxView

        init(_ parent: PromptBoxView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
        }
    }
}

/// The text, and under it the row of images when there are any. When the text runs on past
/// what's showing, its bottom edge fades into the well, so it doesn't look cut off by the row.
final class PromptBox: NSView {
    let scroll = NSScrollView()
    let textView = PromptTextView()
    let drop = ImageDrop()
    private let fade = FadeView()
    private let row = NSHostingView(rootView: ImageRow(images: [], remove: { _ in }, focusText: {}))
    private var images: [String] = []
    /// True while the text fades out above the row.
    private(set) var isFading = false

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.borderType = .noBorder
        scroll.documentView = textView
        textView.drop = drop
        addSubview(scroll)

        fade.alphaValue = 0
        addSubview(fade)

        // The row sizes to the frame it's given, not the other way round.
        row.sizingOptions = []
        row.isHidden = true
        addSubview(row)

        registerForDraggedTypes(ImagePasteboard.dragTypes)

        // The fade shows while there's text below what's showing, which changes as it scrolls and
        // as the text grows or shrinks.
        scroll.contentView.postsBoundsChangedNotifications = true
        textView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(updateFade), name: NSView.boundsDidChangeNotification,
            object: scroll.contentView)
        NotificationCenter.default.addObserver(
            self, selector: #selector(updateFade), name: NSView.frameDidChangeNotification, object: textView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) isn't used")
    }

    /// Puts the images in the row. When the row comes or goes, the text makes room for it, or
    /// takes the room back, with a short animation.
    func show(images: [String], isEnabled: Bool, remove: @escaping (String) -> Void) {
        row.rootView = ImageRow(
            images: images, isEnabled: isEnabled, remove: remove,
            focusText: { [weak self] in
                guard let self, textView.isEditable else { return }
                window?.makeFirstResponder(textView)
            })
        let rowChanged = images.isEmpty != self.images.isEmpty
        self.images = images
        guard rowChanged else { return }
        needsLayout = true
        guard window != nil else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            context.allowsImplicitAnimation = true
            layoutSubtreeIfNeeded()
        }
    }

    override func layout() {
        super.layout()
        let rowHeight = images.isEmpty ? 0 : ImageRow.height
        scroll.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(bounds.height - rowHeight, 0))
        row.frame = NSRect(x: 0, y: scroll.frame.maxY, width: bounds.width, height: rowHeight)
        row.isHidden = images.isEmpty
        // When the window is short, the fade takes no more than half of the text.
        let fadeHeight = min(FadeView.height, scroll.frame.height / 2)
        fade.frame = NSRect(x: 0, y: scroll.frame.maxY - fadeHeight, width: bounds.width, height: fadeHeight)
        updateFade()
    }

    /// Shows the fade when the row is there and text goes on below what's showing. Scrolled to
    /// the end, the last line sits above the row and nothing fades.
    @objc private func updateFade() {
        let clip = scroll.contentView
        let below = textView.frame.maxY - clip.bounds.maxY
        let fading = !images.isEmpty && below > 1
        guard fading != isFading else { return }
        isFading = fading
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            fade.animator().alphaValue = fading ? 1 : 0
        }
    }

    // MARK: Dropping images

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        drop.offer(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        drop.offer(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        drop.withdraw()
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        drop.withdraw()
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        drop.accepts(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        drop.take(sender)
    }
}

/// Takes the images in a drag. The text and the row under it both hand their drags here, so a
/// drop works the same anywhere on the prompt.
@MainActor
final class ImageDrop {
    var isEnabled = true
    var onImages: ([ImageSource]) -> Void = { _ in }
    /// Called with true while a drag of images is over the prompt, and with false once it isn't.
    var onOffer: (Bool) -> Void = { _ in }

    func accepts(_ sender: NSDraggingInfo) -> Bool {
        isEnabled && ImagePasteboard.hasImages(sender.draggingPasteboard)
    }

    func offer(_ sender: NSDraggingInfo) -> NSDragOperation {
        let accepted = accepts(sender)
        onOffer(accepted)
        return accepted ? .copy : []
    }

    func withdraw() {
        onOffer(false)
    }

    func take(_ sender: NSDraggingInfo) -> Bool {
        withdraw()
        guard accepts(sender) else { return false }
        ImagePasteboard.read(sender.draggingPasteboard) { [weak self] in self?.onImages($0) }
        return true
    }

    /// Pastes the images on the clipboard. It returns false when the clipboard has none, and the
    /// text view pastes as usual.
    func paste(from clipboard: NSPasteboard) -> Bool {
        guard isEnabled, ImagePasteboard.hasImages(clipboard) else { return false }
        ImagePasteboard.read(clipboard) { [weak self] in self?.onImages($0) }
        return true
    }
}

/// The text view. It reports when it gets and loses the keyboard, so the frame around it can
/// show that, and it hands drags and pastes of images to the prompt.
final class PromptTextView: NSTextView {
    var onFocusChange: ((Bool) -> Void)?
    weak var drop: ImageDrop?
    /// Where a paste of images comes from. The tests use a pasteboard of their own.
    var clipboard = NSPasteboard.general

    convenience init() {
        self.init(frame: .zero)
        isRichText = false
        allowsUndo = true
        drawsBackground = false
        font = NSFont(name: "HelveticaNeue", size: 14) ?? .systemFont(ofSize: 14)
        textColor = NSColor(Theme.ink)
        insertionPointColor = NSColor(Theme.accent)
        selectedTextAttributes = [.backgroundColor: NSColor(Theme.accent).withAlphaComponent(0.28)]
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        defaultParagraphStyle = paragraph
        typingAttributes[.paragraphStyle] = paragraph
        textContainerInset = NSSize(width: 9, height: 12)
        // A prompt is read by a program, so nothing in it gets "corrected".
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        textContainer?.widthTracksTextView = true
        setAccessibilityLabel("prompt")
    }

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

    // MARK: Images

    override var acceptableDragTypes: [NSPasteboard.PasteboardType] {
        super.acceptableDragTypes + ImagePasteboard.dragTypes
    }

    /// A drag of images goes to the prompt, and any other drag to the text, as it always has.
    private func isImageDrag(_ sender: NSDraggingInfo?) -> Bool {
        guard let sender, let drop else { return false }
        return drop.accepts(sender)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        isImageDrag(sender) ? drop!.offer(sender) : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        isImageDrag(sender) ? drop!.offer(sender) : super.draggingUpdated(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        drop?.withdraw()
        super.draggingExited(sender)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        drop?.withdraw()
        super.draggingEnded(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isImageDrag(sender) || super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isImageDrag(sender) ? drop!.take(sender) : super.performDragOperation(sender)
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        guard !isImageDrag(sender) else { return }
        super.concludeDragOperation(sender)
    }

    override func paste(_ sender: Any?) {
        guard isEditable, drop?.paste(from: clipboard) == true else {
            super.paste(sender)
            return
        }
    }

    /// Paste is on when the clipboard has an image and no text, which a plain text view would
    /// otherwise turn down.
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)), isEditable, drop?.isEnabled == true,
            ImagePasteboard.hasImages(clipboard)
        {
            return true
        }
        return super.validateUserInterfaceItem(item)
    }
}

/// The band at the bottom of the text that fades it into the well. It's drawn rather than a
/// gradient layer, so that the snapshot tool, which draws views without their layers, shows it.
private final class FadeView: NSView {
    /// About two lines of the prompt, so it reads as text going on rather than one faint line.
    static let height: CGFloat = 40

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        // Eased, so the band has no visible top edge: smoothstep at five points.
        let well = NSColor(Theme.well)
        let stops: [(alpha: CGFloat, at: CGFloat)] = [(0, 0), (0.156, 0.25), (0.5, 0.5), (0.844, 0.75), (1, 1)]
        guard let gradient = NSGradient(
            colors: stops.map { well.withAlphaComponent($0.alpha) },
            atLocations: stops.map(\.at), colorSpace: .sRGB)
        else { return }
        // In flipped coordinates, 90° runs from the top down.
        gradient.draw(in: bounds, angle: 90)
    }
}
