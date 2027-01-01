#!/usr/bin/env swift
// Draws the app icon: white waveform bars on a terracotta square. Run: swift app/icon.swift
import CoreGraphics
import Foundation
import ImageIO

func write(_ name: String, pixels: Int, mac: Bool) {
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
    let size: CGFloat = 1024
    context.setFillColor(CGColor(srgbRed: 0xC1 / 255.0, green: 0x5F / 255.0, blue: 0x3C / 255.0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))

    context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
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

    let icon = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("Resources/Assets.xcassets/AppIcon.appiconset/\(name).png")
    let output = CGImageDestinationCreateWithURL(icon as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(output, context.makeImage()!, nil)
    guard CGImageDestinationFinalize(output) else { fatalError("Could not write \(icon.path)") }
    print("Wrote \(icon.path)")
}

write("icon-1024", pixels: 1024, mac: false)
for pixels in [16, 32, 64, 128, 256, 512, 1024] { write("mac-\(pixels)", pixels: pixels, mac: true) }
