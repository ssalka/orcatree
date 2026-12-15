import AppKit
import SwiftUI

// The parts the window is built from: keys, fields, pop-ups, a switch and lamps. They behave
// like the standard macOS controls. Only the surface is drawn here.

/// A key: a flat button with a hairline edge that sinks a little when it's pressed.
struct KeyStyle: ButtonStyle {
    enum Kind {
        /// An ordinary key on the body.
        case plain
        /// The key that's on, in a row where one key is.
        case selected
        /// The run key.
        case accent
        /// A quiet key with no edge, for small actions beside a label.
        case text
    }

    var kind: Kind = .plain
    var height: CGFloat = 26
    var expands = false

    func makeBody(configuration: Configuration) -> some View {
        KeyBody(configuration: configuration, style: kind, height: height, expands: expands)
    }
}

private struct KeyBody: View {
    let configuration: ButtonStyle.Configuration
    let style: KeyStyle.Kind
    let height: CGFloat
    let expands: Bool

    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        configuration.label
            .font(kind == .accent ? .labelMedium(12) : .label(11))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, kind == .text ? 6 : 11)
            .frame(maxWidth: expands ? .infinity : nil, minHeight: height, maxHeight: height)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(edge, lineWidth: 1))
            // A key sits a hair above the body, and loses that when it's down.
            .shadow(
                color: .black.opacity(raised ? 0.10 : 0), radius: raised ? 0.75 : 0, y: raised ? 1 : 0)
            .offset(y: configuration.isPressed && kind != .text ? 0.5 : 0)
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(shape)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }

    private var raised: Bool {
        kind != .text && !configuration.isPressed && isEnabled
    }

    /// The run key is only orange while it can run. Until then it's an ordinary key.
    private var kind: KeyStyle.Kind {
        style == .accent && !isEnabled ? .plain : style
    }

    private var fill: Color {
        switch kind {
        case .plain:
            configuration.isPressed ? Theme.keyPressed : hovering && isEnabled ? Theme.keyHover : Theme.key
        case .selected:
            Theme.ink
        case .accent:
            configuration.isPressed ? Theme.accentPressed : Theme.accent
        case .text:
            configuration.isPressed ? Theme.keyPressed : hovering && isEnabled ? Theme.key : .clear
        }
    }

    private var edge: Color {
        switch kind {
        case .plain: Theme.line
        case .selected: Theme.ink
        case .accent: Theme.accent
        case .text: .clear
        }
    }

    private var foreground: Color {
        switch kind {
        case .plain: Theme.ink
        case .selected: Theme.body
        case .accent: Theme.onAccent
        case .text: Theme.inkSoft
        }
    }
}

/// The small cap that marks a control with its channel's colour, like the top of an encoder.
struct ChannelCap: View {
    let channel: Channel

    var body: some View {
        // The rim is what sets the cap off from the body. Without it the white one reads as a
        // hole, and the green one sinks into the light grey.
        Circle()
            .fill(channel.color)
            .overlay(Circle().strokeBorder(Theme.inkSoft, lineWidth: 1))
            .frame(width: 8, height: 8)
            .accessibilityHidden(true)
    }
}

/// The label above a control.
struct FieldLabel: View {
    let text: String
    var channel: Channel?

    init(_ text: String, channel: Channel? = nil) {
        self.text = text
        self.channel = channel
    }

    var body: some View {
        HStack(spacing: 5) {
            if let channel { ChannelCap(channel: channel) }
            Text(text)
                .font(.label(10.5))
                .foregroundStyle(Theme.inkSoft)
        }
        .frame(height: 12)
    }
}

/// The frame a text field, a pop-up and the prompt share: a pale well with a hairline edge. The
/// edge turns to ink when the control has the keyboard, and to red when a run failed on it.
struct WellFrame: ViewModifier {
    var focused = false
    var problem = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        content
            .background(shape.fill(Theme.well))
            .overlay(
                shape.strokeBorder(
                    problem ? Theme.redOnBody : focused ? Theme.ink : Theme.line, lineWidth: 1))
    }
}

extension View {
    func well(focused: Bool = false, problem: Bool = false) -> some View {
        modifier(WellFrame(focused: focused, problem: problem))
    }
}

/// A labelled one-line text field.
struct FieldBox: View {
    let label: String
    var channel: Channel?
    @Binding var text: String
    /// What happens when the field is left empty.
    let placeholder: String
    var problem = false
    var help: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            FieldLabel(label, channel: channel)
            WellTextField(label: label, text: $text, placeholder: placeholder, problem: problem)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(help ?? "")
    }
}

/// A one-line text field in a well. A value is set in the monospaced face. The placeholder,
/// which says what an empty field means, is set in the label face, so the two can't be confused.
struct WellTextField: View {
    let label: String
    @Binding var text: String
    let placeholder: String
    var problem = false
    /// Puts the cursor in the field when it appears, for a field that a key brings up.
    var focusesOnAppear = false

    @Environment(\.isEnabled) private var isEnabled
    @FocusState private var focused: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.label(11.5))
                    .foregroundStyle(Theme.inkFaint)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(.mono(12))
                .foregroundStyle(Theme.ink)
                .autocorrectionDisabled()
                .focused($focused)
                .accessibilityLabel(label)
                .accessibilityHint(placeholder)
                .onAppear { if focusesOnAppear { focused = true } }
        }
        .padding(.horizontal, 9)
        .frame(height: 28)
        // A field that can't be edited dims the way a key does.
        .opacity(isEnabled ? 1 : 0.45)
        .well(focused: focused && isEnabled, problem: problem)
    }
}

/// A row of a pop-up's menu.
struct PopupItem: Identifiable {
    var id: String
    var title: String
    var isEnabled = true
    /// Draws a rule above the row.
    var separated = false
    /// Shows a section heading above the row.
    var section: String?
}

/// A labelled pop-up. It looks like a field, and it opens a standard menu under itself, with a
/// tick on the current row.
struct PopupBox: View {
    let label: String
    var channel: Channel?
    /// What the closed control shows.
    let value: String
    /// True when `value` describes what happens with nothing picked.
    var isPlaceholder = false
    let items: [PopupItem]
    let selection: String?
    var problem = false
    var help: String?
    let onSelect: (String) -> Void

    @State private var anchor = PopupAnchor()
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            FieldLabel(label, channel: channel)
            Button {
                anchor.open(items: items, selection: selection, onSelect: onSelect)
            } label: {
                HStack(spacing: 6) {
                    Text(value)
                        .font(isPlaceholder ? .label(11.5) : .mono(12))
                        .foregroundStyle(isPlaceholder ? Theme.inkFaint : Theme.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Theme.inkSoft)
                }
                .padding(.horizontal, 9)
                .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28)
                .well(focused: focused, problem: problem)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focused($focused)
            .background(PopupAnchorView(anchor: anchor))
            .accessibilityLabel(label)
            .accessibilityValue(value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(help ?? "")
    }
}

/// Holds the AppKit view a pop-up's menu opens from, and is the target of the menu's rows.
final class PopupAnchor: NSObject {
    weak var view: NSView?
    private var onSelect: ((String) -> Void)?

    /// Opens the menu under the control, as wide as the control.
    func open(items: [PopupItem], selection: String?, onSelect: @escaping (String) -> Void) {
        guard let view else { return }
        let menu = menu(items: items, selection: selection, onSelect: onSelect)
        menu.minimumWidth = view.bounds.width
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.height + 3), in: view)
    }

    /// Builds the menu: a row for each item, with a tick on the one that's selected. Picking a
    /// row calls `onSelect` with its id.
    func menu(items: [PopupItem], selection: String?, onSelect: @escaping (String) -> Void) -> NSMenu {
        self.onSelect = onSelect
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        for item in items {
            if item.separated { menu.addItem(.separator()) }
            if let section = item.section { menu.addItem(.sectionHeader(title: section)) }
            let row = NSMenuItem(title: item.title, action: #selector(pick(_:)), keyEquivalent: "")
            row.target = self
            row.representedObject = item.id
            row.isEnabled = item.isEnabled
            row.state = item.id == selection ? .on : .off
            menu.addItem(row)
        }
        return menu
    }

    @objc private func pick(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String {
            onSelect?(id)
        }
    }
}

private struct PopupAnchorView: NSViewRepresentable {
    let anchor: PopupAnchor

    func makeNSView(context: Context) -> NSView {
        let view = FlippedView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        anchor.view = view
    }

    private final class FlippedView: NSView {
        override var isFlipped: Bool { true }
    }
}

/// A slide switch with its label beside it.
struct SwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 9) {
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(configuration.isOn ? Theme.accent : Theme.well)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(configuration.isOn ? Theme.accent : Theme.line, lineWidth: 1))
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(configuration.isOn ? Theme.onAccent : Theme.inkSoft)
                        .frame(width: 12, height: 12)
                        .padding(3)
                }
                .frame(width: 32, height: 18)
                .animation(.easeOut(duration: 0.15), value: configuration.isOn)
                configuration.label
            }
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? "on" : "off")
    }
}

/// A hairline between two parts of the body.
struct Rule: View {
    var vertical = false

    var body: some View {
        Rectangle()
            .fill(Theme.line)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

/// Lays keys or words out in rows, starting a new row when the next one doesn't fit. One that's
/// wider than a whole row gets the row's width, and wraps inside it.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(subviews, width: bounds.width)
        for (subview, origin) in zip(subviews, rows.origins) {
            subview.place(
                at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (origins: [CGPoint], width: CGFloat, height: CGFloat) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width {
                size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            }
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + (lineSpacing ?? spacing)
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (origins, widest, y + rowHeight)
    }
}

enum Pasteboard {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static var text: String? {
        NSPasteboard.general.string(forType: .string)
    }
}
