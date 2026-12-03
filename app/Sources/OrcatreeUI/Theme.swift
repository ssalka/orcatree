import AppKit
import SwiftUI

/// The look: a matte grey body with hairline rules, a black screen, and four channel colours.
/// It's meant to read like a small instrument. Each of the four things a run names has a
/// colour, and the control that sets it carries the same colour as its value on the screen.
enum Theme {
    // The body, and what sits on it.
    static let body = dynamic(light: 0xE5E4E0, dark: 0x1E1E1D)
    static let key = dynamic(light: 0xF4F3EF, dark: 0x2C2C2A)
    static let keyHover = dynamic(light: 0xFBFAF7, dark: 0x343432)
    static let keyPressed = dynamic(light: 0xD8D7D2, dark: 0x232322)
    static let well = dynamic(light: 0xFBFAF7, dark: 0x141413)
    /// Hairlines and the edges of keys and fields. With Increase Contrast on, they're drawn as
    /// dark as the soft ink.
    static let line = dynamic(light: 0xC2C1BB, dark: 0x40403D, contrastLight: 0x55544F, contrastDark: 0xA9A8A2)
    static let ink = dynamic(light: 0x161615, dark: 0xEEEDE8)
    static let inkSoft = dynamic(light: 0x55544F, dark: 0xA9A8A2)
    /// Placeholder text. It still has to be readable on a well.
    static let inkFaint = dynamic(light: 0x6B6A64, dark: 0x8F8E88)

    /// The one action colour: the run key, the switch and the caret.
    static let accent = Color(hex: 0xFF4F00)
    /// The run key while it's held down. It gets lighter, so its label stays readable.
    static let accentPressed = Color(hex: 0xFF6A26)
    static let onAccent = Color(hex: 0x161615)

    // The screen is dark in both appearances, like a display set into the body.
    static let screen = dynamic(light: 0x0D0D0C, dark: 0x050505)
    static let screenLine = Color(hex: 0x2B2B29)
    static let screenText = Color(hex: 0xF0EFEA)
    static let screenDim = Color(hex: 0x8D8C86)
    static let screenOff = Color(hex: 0x30302E)
    /// A row of the screen under the pointer.
    static let screenHover = Color(hex: 0x1C1C1A)

    static let red = Color(hex: 0xFF453A)
    static let amber = Color(hex: 0xFFB020)
    /// Red for a mark on the light body, where the screen's red is too bright to read.
    static let redOnBody = dynamic(light: 0xC4261D, dark: 0xFF6259)

    static let radius: CGFloat = 5

    private static func dynamic(
        light: UInt32, dark: UInt32, contrastLight: UInt32? = nil, contrastDark: UInt32? = nil
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [
                .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
            ])
            switch match {
            case .darkAqua?: return NSColor(hex: dark)
            case .accessibilityHighContrastAqua?: return NSColor(hex: contrastLight ?? light)
            case .accessibilityHighContrastDarkAqua?: return NSColor(hex: contrastDark ?? dark)
            default: return NSColor(hex: light)
            }
        })
    }
}

/// One of the four things a run names. The colour ties a control on the body to its value on
/// the screen.
enum Channel: CaseIterable {
    case project, mode, issue, names

    var color: Color {
        switch self {
        case .project: Color(hex: 0x3BA4FF)
        case .mode: Color(hex: 0x35D98A)
        case .issue: Color(hex: 0xF0EFEA)
        case .names: Color(hex: 0xFF5A1F)
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(nsColor: NSColor(hex: hex))
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Font {
    /// Labels and keys: Helvetica Neue, set in lowercase.
    static func label(_ size: CGFloat = 11) -> Font {
        .custom("HelveticaNeue", fixedSize: size)
    }

    static func labelMedium(_ size: CGFloat = 11) -> Font {
        .custom("HelveticaNeue-Medium", fixedSize: size)
    }

    static func light(_ size: CGFloat) -> Font {
        .custom("HelveticaNeue-Light", fixedSize: size)
    }

    /// Names, paths and commands, which are read character by character.
    static func mono(_ size: CGFloat = 12) -> Font {
        .system(size: size, design: .monospaced)
    }
}

public enum Display {
    /// The folder shown as ~. The snapshot tool sets it, so that its pictures don't depend on
    /// who made them.
    public static var home = NSHomeDirectory()
}

extension String {
    /// A path under the home folder, shown with ~.
    var tildified: String {
        hasPrefix(Display.home + "/") ? "~" + dropFirst(Display.home.count) : self
    }
}
