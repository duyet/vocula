import SwiftUI

/// The Mac has warm neutrals with a clay accent and serif words; the iPhone and iPad have plain
/// neutrals with the system's blue, which leave the colour to the voice itself.
enum Theme {
    #if os(macOS)
    static let background = color(0xFAF9F5, 0x262624)
    static let sidebar = color(0xF0EEE6, 0x1F1E1D)
    static let surface = color(0xFFFFFF, 0x30302E)
    static let bubble = color(0xF0EEE6, 0x1A1918)
    static let line = color(0xE3E0D5, 0x43423E)
    static let ink = color(0x1F1E1D, 0xF5F4EF)
    static let muted = color(0x73726C, 0xA6A49C)
    static let accent = color(0xB4532F, 0xD97757)  // Light: white text on it reads at 4.5:1 or better.
    #else
    static let background = color(0xF6F6F8, 0x111113)
    static let surface = color(0xFFFFFF, 0x1C1C1F)
    static let bubble = color(0xE9E9ED, 0x2C2C30)
    static let line = color(0xE6E6EA, 0x303034)
    static let ink = color(0x0C0C0E, 0xF5F5F7)
    static let muted = color(0x63636A, 0xA3A3AB)
    static let accent = color(0x0064D6, 0x2F8BFF)
    /// Text and symbols on the accent, and the accent as text. Both read at 4.5:1 or better.
    static let onAccent = color(0xFFFFFF, 0x00122B)
    static let accentText = color(0x005BC4, 0x73B2FF)
    static let record = color(0xD1281F, 0xD93A3F)
    /// A voice that has no recordings yet.
    static let orbGrey = color(0xD9D9DF, 0x4A4A52)
    /// The one spring of screens, sheets and pages, and the looser one of the meter.
    static let move = Animation.spring(response: 0.39, dampingFraction: 0.87)
    static let fill = Animation.spring(response: 0.66, dampingFraction: 0.63)
    #endif

    /// The type of titles and of words that will be spoken.
    static func display(_ size: CGFloat) -> Font {
        #if os(iOS)
        // The text style of about this size, so the words grow with the person's text size.
        let style: Font.TextStyle = switch size {
        case ..<17: .callout
        case ..<20: .body
        case ..<22: .title3
        case ..<26: .title2
        case ..<32: .title
        default: .largeTitle
        }
        return .system(style, weight: .semibold)
        #else
        return .system(size: size, design: .serif)
        #endif
    }

    private static func color(_ light: Int, _ dark: Int) -> Color {
        #if os(macOS)
        Color(nsColor: NSColor(name: nil) { appearance in
            let (r, g, b) = channels(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
        })
        #else
        Color(uiColor: UIColor { traits in
            let (r, g, b) = channels(traits.userInterfaceStyle == .dark ? dark : light)
            return UIColor(red: r, green: g, blue: b, alpha: 1)
        })
        #endif
    }

    private static func channels(_ hex: Int) -> (CGFloat, CGFloat, CGFloat) {
        (CGFloat(hex >> 16 & 0xFF) / 255, CGFloat(hex >> 8 & 0xFF) / 255, CGFloat(hex & 0xFF) / 255)
    }
}

extension View {
    /// A text-only button that reads as a link.
    func linkStyle() -> some View {
        #if os(macOS)
        buttonStyle(.link)
        #else
        buttonStyle(TouchLink())
        #endif
    }
}

#if os(iOS)
/// A link tall enough to tap.
private struct TouchLink: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(enabled ? Theme.accentText : Theme.muted)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}
#endif

struct IconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            #if os(macOS)
            Image(systemName: symbol).frame(width: 26, height: 26).contentShape(Rectangle())
            #else
            Image(systemName: symbol).frame(width: 40, height: 44).contentShape(Rectangle())
            #endif
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.muted)
        .help(label)
        .accessibilityLabel(label)
    }
}
