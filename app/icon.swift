#!/usr/bin/env swift
// Draws the app icons. iPhone and iPad: a tuning fork on blue, and the prongs of a second one that
// answers it. Mac: white waveform bars on a terracotta square. Run: swift app/icon.swift
import CoreGraphics
import Foundation
import ImageIO

func color(_ hex: Int) -> CGColor {
    CGColor(
        srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255,
        alpha: 1)
}

func write(_ name: String, pixels: Int, mac: Bool, draw: (CGContext) -> Void) {
    // No alpha channel on iOS: the App Store rejects icons that have one, and iOS rounds the corners
    // itself. A Mac icon brings its own rounded square, with a margin on Apple's 1024-point grid.
    let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: (mac ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue)!
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    if mac {
        context.addPath(CGPath(
            roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
            cornerWidth: 185, cornerHeight: 185, transform: nil))
        context.clip()
        context.translateBy(x: 100, y: 100)
        context.scaleBy(x: 824.0 / 1024, y: 824.0 / 1024)
    }
    draw(context)

    let icon = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("Resources/Assets.xcassets/AppIcon.appiconset/\(name).png")
    let output = CGImageDestinationCreateWithURL(icon as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(output, context.makeImage()!, nil)
    guard CGImageDestinationFinalize(output) else { fatalError("Could not write \(icon.path)") }
    print("Wrote \(icon.path)")
}

/// The same fork as Sources/iOS/ForkMark.swift, at rest.
func fork(top: Int, bottom: Int, mark: Int) -> (CGContext) -> Void {
    { context in
        let sky = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [color(top), color(bottom)] as CFArray,
            locations: [0, 1])!
        context.drawLinearGradient(sky, start: CGPoint(x: 0, y: 1024), end: .zero, options: [])
        // The fork is drawn with y running down, in a square of 1024, around its own middle.
        context.translateBy(x: 512, y: 512)
        context.scaleBy(x: 0.94, y: -0.94)
        context.translateBy(x: -512, y: -514)
        context.setStrokeColor(color(mark))
        context.setLineCap(.round)
        context.setLineWidth(88)
        context.move(to: CGPoint(x: 402, y: 232))
        context.addLine(to: CGPoint(x: 402, y: 452))
        context.addArc(tangent1End: CGPoint(x: 402, y: 562), tangent2End: CGPoint(x: 512, y: 562), radius: 110)
        context.addArc(tangent1End: CGPoint(x: 622, y: 562), tangent2End: CGPoint(x: 622, y: 452), radius: 110)
        context.addLine(to: CGPoint(x: 622, y: 232))
        context.strokePath()
        context.move(to: CGPoint(x: 512, y: 562))
        context.addLine(to: CGPoint(x: 512, y: 796))
        context.strokePath()
        context.setLineWidth(60)
        for x in [262, 762] {
            context.move(to: CGPoint(x: x, y: 290))
            context.addLine(to: CGPoint(x: x, y: 400))
            context.strokePath()
        }
    }
}

func bars(_ context: CGContext) {
    let size: CGFloat = 1024
    context.setFillColor(color(0xC15F3C))
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))

    context.setFillColor(color(0xFFFFFF))
    let heights: [CGFloat] = [190, 380, 600, 460, 270]
    let width: CGFloat = 84
    let gap: CGFloat = 60
    var x = (size - CGFloat(heights.count) * width - CGFloat(heights.count - 1) * gap) / 2
    for height in heights {
        let bar = CGRect(x: x, y: (size - height) / 2, width: width, height: height)
        context.addPath(CGPath(roundedRect: bar, cornerWidth: width / 2, cornerHeight: width / 2, transform: nil))
        context.fillPath()
        x += width + gap
    }
}

write("icon-1024", pixels: 1024, mac: false, draw: fork(top: 0x2A8BFF, bottom: 0x0058D0, mark: 0xFFFFFF))
write("icon-dark-1024", pixels: 1024, mac: false, draw: fork(top: 0x34343A, bottom: 0x111114, mark: 0x4B9DFF))
for pixels in [16, 32, 64, 128, 256, 512, 1024] { write("mac-\(pixels)", pixels: pixels, mac: true, draw: bars) }
