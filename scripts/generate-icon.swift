#!/usr/bin/env swift
import AppKit
import CoreText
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
    guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = nsCtx
    let cgCtx = nsCtx.cgContext

    // Pure white macOS squircle background
    let inset = size * 0.09
    let bgRect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let bgRadius = bgRect.width * 0.235
    let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: bgRadius, yRadius: bgRadius)

    NSColor.white.setFill()
    bgPath.fill()
    NSColor(calibratedWhite: 0.0, alpha: 0.07).setStroke()
    bgPath.lineWidth = max(1.0, size * 0.006)
    bgPath.stroke()

    // Large, crisp colorful 'π' symbol matching Image-2's vibrant palette
    let fontSize = bgRect.width * 0.80
    let nsFont = NSFont(name: "Georgia-Bold", size: fontSize)
        ?? NSFont.systemFont(ofSize: fontSize, weight: .bold)
    let ctFont = nsFont as CTFont

    var unichar = ("π" as NSString).character(at: 0)
    var glyph = CGGlyph()
    CTFontGetGlyphsForCharacters(ctFont, &unichar, &glyph, 1)

    if let glyphPath = CTFontCreatePathForGlyph(ctFont, glyph, nil) {
        let bbox = glyphPath.boundingBox
        let tx = bgRect.midX - bbox.midX
        let ty = bgRect.midY - bbox.midY
        var transform = CGAffineTransform(translationX: tx, y: ty)
        if let centeredPath = glyphPath.copy(using: &transform) {
            let cBounds = centeredPath.boundingBox

            // Subtle soft drop shadow beneath the 'π' glyph
            cgCtx.saveGState()
            cgCtx.setShadow(
                offset: CGSize(width: 0, height: -size * 0.014),
                blur: size * 0.032,
                color: NSColor(calibratedWhite: 0.0, alpha: 0.14).cgColor
            )
            cgCtx.addPath(centeredPath)
            cgCtx.setFillColor(NSColor.white.cgColor)
            cgCtx.fillPath()
            cgCtx.restoreGState()

            // Clip to glyph and paint multi-layered Image-2 gradient (amber-coral top, emerald-teal left, sky-royal blue bottom)
            cgCtx.saveGState()
            cgCtx.addPath(centeredPath)
            cgCtx.clip()

            let colorSpace = CGColorSpaceCreateDeviceRGB()

            // Base vertical-diagonal gradient: warm orange-red top -> sky/royal blue bottom
            let baseColors = [
                NSColor(calibratedRed: 0.99, green: 0.56, blue: 0.18, alpha: 1.0).cgColor, // Amber-Orange
                NSColor(calibratedRed: 0.94, green: 0.34, blue: 0.28, alpha: 1.0).cgColor, // Coral-Red
                NSColor(calibratedRed: 0.24, green: 0.53, blue: 0.98, alpha: 1.0).cgColor  // Vivid Blue
            ] as CFArray
            if let baseGrad = CGGradient(colorsSpace: colorSpace, colors: baseColors, locations: [0.0, 0.36, 1.0]) {
                cgCtx.drawLinearGradient(
                    baseGrad,
                    start: CGPoint(x: cBounds.midX + cBounds.width * 0.15, y: cBounds.maxY),
                    end: CGPoint(x: cBounds.midX, y: cBounds.minY),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }

            // Left-side emerald/green-teal glow (matching Image-2 left leg)
            let greenColors = [
                NSColor(calibratedRed: 0.30, green: 0.78, blue: 0.45, alpha: 0.90).cgColor,
                NSColor(calibratedRed: 0.20, green: 0.65, blue: 0.95, alpha: 0.0).cgColor
            ] as CFArray
            if let greenGrad = CGGradient(colorsSpace: colorSpace, colors: greenColors, locations: [0.0, 1.0]) {
                cgCtx.drawRadialGradient(
                    greenGrad,
                    startCenter: CGPoint(x: cBounds.minX + cBounds.width * 0.22, y: cBounds.midY + cBounds.height * 0.10),
                    startRadius: 0,
                    endCenter: CGPoint(x: cBounds.minX + cBounds.width * 0.22, y: cBounds.midY + cBounds.height * 0.10),
                    endRadius: cBounds.width * 0.52,
                    options: []
                )
            }

            cgCtx.restoreGState()
        }
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (filename, px) in specs {
    if let data = renderIcon(pixelSize: px) {
        try data.write(to: outDir.appendingPathComponent(filename))
    }
}
