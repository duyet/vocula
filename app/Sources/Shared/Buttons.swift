import SwiftUI

/// The app's buttons: a capsule, blue for the one thing to do next.
struct Pill: ButtonStyle {
    var prominent = false
    var wide = true
    /// Instead of the accent, for what records.
    var color: Color?
    #if os(macOS)
    private let weight = Font.Weight.medium
    private var height: CGFloat { 32 }
    private var side: CGFloat { 14 }
    #else
    private let weight = Font.Weight.semibold
    private var height: CGFloat { wide ? 52 : 44 }
    private var side: CGFloat { wide ? 24 : 16 }
    #endif
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(weight))
            .lineLimit(1)
            .minimumScaleFactor(0.85)  // Two side by side on the smallest iPhone.
            .foregroundStyle(!prominent ? Theme.ink : color == nil ? Theme.onAccent : .white)
            .padding(.horizontal, side)
            .frame(minHeight: height)
            .background(prominent ? color ?? Theme.accent : Theme.surface, in: Capsule())
            .overlay(Capsule().stroke(prominent ? .clear : Theme.line))
            .contentShape(Capsule())
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Gives under the finger, and keeps its own look.
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// One of a row of choices. The dark capsule slides to the one that is chosen.
struct Choice: ButtonStyle {
    let chosen: Bool
    let row: Namespace.ID
    #if os(macOS)
    private let height: CGFloat = 28, side: CGFloat = 11
    #else
    private let height: CGFloat = 36, side: CGFloat = 13
    #endif

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(chosen ? .semibold : .medium))
            .lineLimit(1)
            .foregroundStyle(chosen ? Theme.background : Theme.ink)
            .padding(.horizontal, side)
            .frame(height: height)
            .background {
                if chosen {
                    Capsule().fill(Theme.ink).matchedGeometryEffect(id: "chosen", in: row)
                } else {
                    Capsule().fill(Theme.surface).overlay(Capsule().stroke(Theme.line))
                }
            }
            .frame(minHeight: height + 8)
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// A quiet tool in the box where one types: a symbol, a word, and an arrow if it opens a menu.
struct Tool: View {
    let symbol: String
    var title: String?
    var opens = false
    var color = Theme.ink

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).fontWeight(.medium).contentTransition(.symbolEffect(.replace))
            if let title { Text(title).lineLimit(1) }
            if opens { Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(Theme.muted) }
        }
        .font(.subheadline)
        .foregroundStyle(color)
        #if os(macOS)
        .padding(.horizontal, 8).frame(minWidth: 30, minHeight: 30)
        #else
        .padding(.horizontal, 7).frame(minWidth: 40, minHeight: 44)
        #endif
        .contentShape(Capsule())
    }
}

/// A white symbol on a coloured tile, for the rows of Settings.
struct Tile: View {
    let symbol: String
    let color: Color
    #if os(macOS)
    private let side: CGFloat = 24
    #else
    private let side: CGFloat = 29
    #endif

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: side * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: side * 0.26, style: .continuous))
            .accessibilityHidden(true)
    }
}
