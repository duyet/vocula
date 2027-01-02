import SwiftUI

/// The app's buttons: a capsule, blue for the one thing to do next.
struct Pill: ButtonStyle {
    var prominent = false
    var wide = true
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(prominent ? Theme.onAccent : Theme.ink)
            .padding(.horizontal, wide ? 24 : 16)
            .frame(minHeight: wide ? 52 : 44)
            .background(prominent ? Theme.accent : Theme.surface, in: Capsule())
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
