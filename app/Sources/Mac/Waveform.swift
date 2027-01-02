import SwiftUI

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
