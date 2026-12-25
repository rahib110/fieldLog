#!/usr/bin/env swift
// Draws the FieldLog app icon (1024x1024 PNG) with CoreGraphics.
// Usage: swift Scripts/make_icon.swift FieldLog/Assets.xcassets/AppIcon.appiconset/AppIcon.png

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let outputPath = CommandLine.arguments.dropFirst().first ?? "AppIcon.png"
let size = 1024
let side = CGFloat(size)

let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else { fatalError("Could not create bitmap context") }

// Flip to a top-left origin so the coordinates below read like screen coordinates.
ctx.translateBy(x: 0, y: side)
ctx.scaleBy(x: 1, y: -1)

func color(_ hex: UInt32) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: 1
    )
}

// Background gradient
let gradient = CGGradient(
    colorsSpace: colorSpace,
    colors: [color(0x12A594), color(0x0A5B63)] as CFArray,
    locations: [0, 1]
)!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: side, y: side), options: [])

// Soft highlight in the top-left corner
ctx.saveGState()
let glow = CGGradient(
    colorsSpace: colorSpace,
    colors: [CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.16), CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0)] as CFArray,
    locations: [0, 1]
)!
ctx.drawRadialGradient(
    glow,
    startCenter: CGPoint(x: 250, y: 210),
    startRadius: 0,
    endCenter: CGPoint(x: 250, y: 210),
    endRadius: 520,
    options: []
)
ctx.restoreGState()

// White location pin: circle head + tapered tip
let center = CGPoint(x: 512, y: 425)
let radius: CGFloat = 205
let tip = CGPoint(x: 512, y: 880)

func addPinPath() {
    ctx.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    ctx.addLines(between: [
        CGPoint(x: 512 - 152, y: center.y + 136),
        tip,
        CGPoint(x: 512 + 152, y: center.y + 136)
    ])
    ctx.closePath()
}

// Pass 1: shadow only. Pass 2: crisp white pin on top so no shadow seam shows inside it.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 18), blur: 34, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.28))
ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
addPinPath()
ctx.fillPath()
ctx.restoreGState()

ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
addPinPath()
ctx.fillPath()

// Inner cut-out circle
let innerRadius: CGFloat = 100
ctx.setFillColor(color(0x0B6664))
ctx.fillEllipse(in: CGRect(
    x: center.x - innerRadius,
    y: center.y - innerRadius,
    width: innerRadius * 2,
    height: innerRadius * 2
))

// Checkmark inside the pin
ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
ctx.setLineWidth(38)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.move(to: CGPoint(x: 462, y: 426))
ctx.addLine(to: CGPoint(x: 498, y: 464))
ctx.addLine(to: CGPoint(x: 566, y: 388))
ctx.strokePath()

guard let image = ctx.makeImage() else { fatalError("Could not render icon") }
let url = URL(fileURLWithPath: outputPath)
guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fatalError("Could not create PNG destination at \(outputPath)")
}
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("Could not write \(outputPath)") }
print("Wrote \(outputPath)")
