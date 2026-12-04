#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let outDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

func renderIcon(pixelSize: Int) -> Data? {
    let size = CGFloat(pixelSize)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // macOS icon padding (~10% inset for standard macOS grid)
    let inset = size * 0.09
    let bgRect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let bgRadius = bgRect.width * 0.235
    let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: bgRadius, yRadius: bgRadius)

    // Crisp white squircle background
    NSColor.white.setFill()
    bgPath.fill()
    NSColor(calibratedWhite: 0.0, alpha: 0.08).setStroke()
    bgPath.lineWidth = max(1.0, size * 0.008)
    bgPath.stroke()

    // Inner blue gradient Tau mark centered on white background
    let innerSize = bgRect.width * 0.62
    let innerRect = NSRect(
        x: bgRect.midX - innerSize / 2.0,
        y: bgRect.midY - innerSize / 2.0,
        width: innerSize,
        height: innerSize
    )
    let innerRadius = innerSize * 0.25
    let innerPath = NSBezierPath(roundedRect: innerRect, xRadius: innerRadius, yRadius: innerRadius)

    let topColor = NSColor(calibratedRed: 0.35, green: 0.54, blue: 0.98, alpha: 1.0)
    let bottomColor = NSColor(calibratedRed: 0.22, green: 0.42, blue: 0.93, alpha: 1.0)
    let gradient = NSGradient(starting: topColor, ending: bottomColor)
    gradient?.draw(in: innerPath, angle: -90)

    // Crisp white Tau 'τ' glyph centered
    let fontSize = innerRect.width * 0.68
    let font = NSFont(name: "Georgia-Bold", size: fontSize)
        ?? NSFont.systemFont(ofSize: fontSize, weight: .bold)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor.white
    ]
    let str = NSAttributedString(string: "τ", attributes: attrs)
    let textSize = str.size()
    let drawPoint = NSPoint(
        x: innerRect.midX - textSize.width / 2.0,
        y: innerRect.midY - textSize.height / 2.0 + innerRect.height * 0.03
    )
    str.draw(at: drawPoint)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (filename, px) in specs {
    if let data = renderIcon(pixelSize: px) {
        try data.write(to: outDir.appendingPathComponent(filename))
    }
}
