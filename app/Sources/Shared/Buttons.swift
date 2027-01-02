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
