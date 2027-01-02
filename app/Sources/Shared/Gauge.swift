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

/// A short line across the arc.
struct Tick: Shape {
    let fraction: Double
    let inset: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.maxY - inset)
        let radius = min(rect.width / 2, rect.height) - inset
        let angle = Double.pi * (1 + fraction)
        func point(_ distance: CGFloat) -> CGPoint {
            CGPoint(x: center.x + distance * cos(angle), y: center.y + distance * sin(angle))
        }
        var path = Path()
        path.move(to: point(radius - inset * 0.8))
        path.addLine(to: point(radius + inset * 0.8))
        return path
    }
}
