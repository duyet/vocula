#!/usr/bin/env swift
// Draws the app icon: white waveform bars on a terracotta square. Run: swift app/icon.swift
import CoreGraphics
import Foundation
import ImageIO

let size = 1024
// No alpha channel: the App Store rejects icons that have one, and iOS rounds the corners itself.
let context = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.setFillColor(CGColor(srgbRed: 0xC1 / 255.0, green: 0x5F / 255.0, blue: 0x3C / 255.0, alpha: 1))
context.fill(CGRect(x: 0, y: 0, width: size, height: size))

context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
let heights: [CGFloat] = [190, 380, 600, 460, 270]
let width: CGFloat = 84
let gap: CGFloat = 60
var x = (CGFloat(size) - CGFloat(heights.count) * width - CGFloat(heights.count - 1) * gap) / 2
for height in heights {
    let bar = CGRect(x: x, y: (CGFloat(size) - height) / 2, width: width, height: height)
    context.addPath(CGPath(roundedRect: bar, cornerWidth: width / 2, cornerHeight: width / 2, transform: nil))
    context.fillPath()
    x += width + gap
}

let icon = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png")
let output = CGImageDestinationCreateWithURL(icon as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(output, context.makeImage()!, nil)
guard CGImageDestinationFinalize(output) else { fatalError("Could not write \(icon.path)") }
print("Wrote \(icon.path)")
