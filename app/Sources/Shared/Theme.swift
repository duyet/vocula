import SwiftUI

/// Warm neutrals with one clay accent, serif for the words that will be spoken.
enum Theme {
    static let background = color(0xFAF9F5, 0x262624)
    static let sidebar = color(0xF0EEE6, 0x1F1E1D)
    static let surface = color(0xFFFFFF, 0x30302E)
    static let bubble = color(0xF0EEE6, 0x1A1918)
    static let line = color(0xE3E0D5, 0x43423E)
    static let ink = color(0x1F1E1D, 0xF5F4EF)
    static let muted = color(0x73726C, 0xA6A49C)
    static let accent = color(0xB4532F, 0xD97757)  // Light: white text on it reads at 4.5:1 or better.

    static func serif(_ size: CGFloat) -> Font {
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
        return .system(style, design: .serif)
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

/// Bars for a live input level or a finished clip. Values run from 0 to 1.
struct Waveform: View {
    let levels: [Float]
    var slots = 64
    var color = Theme.accent
    /// Stretch a finished clip across every slot; a live level scrolls in from the right.
    var fill = false

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<slots, id: \.self) { slot in
                Capsule().fill(color).frame(width: 3, height: height(slot))
            }
        }
        .frame(height: 36)
        .animation(.easeOut(duration: 0.12), value: levels)
        .accessibilityHidden(true)
    }

    private func height(_ slot: Int) -> CGFloat {
        let index = fill && !levels.isEmpty ? slot * levels.count / slots : levels.count - slots + slot
        return index >= 0 ? 3 + CGFloat(levels[index]) * 33 : 3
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
            .foregroundStyle(enabled ? Theme.accent : Theme.muted)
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
