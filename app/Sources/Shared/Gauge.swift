import SwiftUI

/// The top half of a circle, from the left, as far as `fraction`.
struct Arc: Shape {
    var fraction: Double
    let inset: CGFloat
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addArc(
            center: CGPoint(x: rect.midX, y: rect.maxY - inset), radius: min(rect.width / 2, rect.height) - inset,
            startAngle: .degrees(180), endAngle: .degrees(180 + 180 * fraction), clockwise: false)
        return path
    }
}
