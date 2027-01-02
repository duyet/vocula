import SwiftUI

/// Plain neutrals with the system's blue, which leave the colour to the voice itself.
enum Theme {
    #if os(macOS)
    static let background = color(0xFFFFFF, 0x1C1C1F)
    static let sidebar = color(0xF4F4F6, 0x28282C)
    /// The page that is open, in the sidebar.
    static let selected = color(0xDEDEE0, 0x48484B)
    static let surface = color(0xFFFFFF, 0x2C2C30)
    static let bubble = color(0xE9E9ED, 0x3A3A3F)
    static let line = color(0xE3E3E7, 0x3A3A3F)
    static let small = Font.callout
    static let note = Font.body
    #else
    static let background = color(0xF6F6F8, 0x111113)
    static let surface = color(0xFFFFFF, 0x1C1C1F)
    static let bubble = color(0xE9E9ED, 0x2C2C30)
    static let line = color(0xE6E6EA, 0x303034)
    /// The type of marks on the meter, and of what stands beside a number.
    static let small = Font.caption
    static let note = Font.subheadline
    #endif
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
        return .system(size: size, weight: .semibold)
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
        buttonStyle(TextLink())
    }
}

/// On a touch screen it is tall enough to tap.
private struct TextLink: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(enabled ? Theme.accentText : Theme.muted)
            #if os(iOS)
            .frame(minHeight: 44)
            #endif
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}

/// Whether anyone is looking: what only moves for show stops in an app that is behind others.
@propertyWrapper
struct Watched: DynamicProperty {
    #if os(macOS)
    @Environment(\.controlActiveState) private var window
    var wrappedValue: Bool { window != .inactive }
    #else
    @Environment(\.scenePhase) private var phase
    var wrappedValue: Bool { phase == .active }
    #endif
}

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
