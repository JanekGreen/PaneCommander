#!/usr/bin/env swift

import AppKit
import CoreGraphics
import CoreText
import Foundation

// Generates Sources/PaneCommander/Resources/AppIcon.icns:
// Simple dark-green macOS squircle with bold white "PC" letters optically centered.

let arguments = CommandLine.arguments
var previewPath: String?
var outputPath: String?

var idx = 1
while idx < arguments.count {
    let arg = arguments[idx]
    if arg == "--preview", idx + 1 < arguments.count {
        previewPath = arguments[idx + 1]
        idx += 2
    } else if arg == "--output", idx + 1 < arguments.count {
        outputPath = arguments[idx + 1]
        idx += 2
    } else {
        idx += 1
    }
}

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let repoRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let finalICNSURL = outputPath.map { URL(fileURLWithPath: $0).standardizedFileURL }
    ?? repoRoot.appendingPathComponent("Sources/PaneCommander/Resources/AppIcon.icns")

func renderIconImage(pixelSize: Int) -> CGImage {
    let width = pixelSize
    let height = pixelSize
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

    guard let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ) else {
        fatalError("Failed to create CGContext for size \(pixelSize)")
    }

    ctx.interpolationQuality = .high
    let scale = CGFloat(pixelSize) / 1024.0
    ctx.scaleBy(x: scale, y: scale)

    // macOS standard squircle geometry on 1024x1024 canvas
    let inset: CGFloat = 100.0
    let bodyRect = CGRect(x: inset, y: inset, width: 1024.0 - inset * 2.0, height: 1024.0 - inset * 2.0)
    let cornerRadius: CGFloat = 185.0
    let squirclePath = CGPath(roundedRect: bodyRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Subtle drop shadow under the squircle (only noticeably visible at larger sizes)
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -18),
        blur: 32,
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.28)
    )
    ctx.addPath(squirclePath)
    ctx.setFillColor(CGColor(red: 0.04, green: 0.17, blue: 0.11, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Dark-green vertical gradient inside squircle (#144D31 top -> #0A2B1B bottom)
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    let topColor = CGColor(red: 0x14 / 255.0, green: 0x4D / 255.0, blue: 0x31 / 255.0, alpha: 1.0)
    let bottomColor = CGColor(red: 0x0A / 255.0, green: 0x2B / 255.0, blue: 0x1B / 255.0, alpha: 1.0)
    guard let gradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [topColor, bottomColor] as CFArray,
        locations: [0.0, 1.0]
    ) else {
        fatalError("Failed to create CGGradient")
    }
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: 512, y: bodyRect.maxY),
        end: CGPoint(x: 512, y: bodyRect.minY),
        options: []
    )
    ctx.restoreGState()

    // Subtle inner highlight border
    let borderInset: CGFloat = 1.5
    let borderRect = bodyRect.insetBy(dx: borderInset, dy: borderInset)
    let borderPath = CGPath(roundedRect: borderRect, cornerWidth: cornerRadius - borderInset, cornerHeight: cornerRadius - borderInset, transform: nil)
    ctx.saveGState()
    ctx.addPath(borderPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
    ctx.setLineWidth(3.0)
    ctx.strokePath()
    ctx.restoreGState()

    // Bold white "PC" lettering optically centered via CoreText glyph bounds
    let text = "PC" as CFString
    let font = NSFont.systemFont(ofSize: 390, weight: .bold) as CTFont
    let attributes: [CFString: Any] = [
        kCTFontAttributeName: font,
        kCTForegroundColorAttributeName: CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0),
        kCTKernAttributeName: CGFloat(-12.0)
    ]
    let attrString = CFAttributedStringCreate(nil, text, attributes as CFDictionary)!
    let line = CTLineCreateWithAttributedString(attrString)
    let glyphBounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)

    let drawX = bodyRect.midX - glyphBounds.midX
    let drawY = bodyRect.midY - glyphBounds.midY

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -8),
        blur: 14,
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.28)
    )
    ctx.textPosition = CGPoint(x: drawX, y: drawY)
    CTLineDraw(line, ctx)
    ctx.restoreGState()

    guard let image = ctx.makeImage() else {
        fatalError("Failed to create CGImage")
    }
    return image
}

func encodePNG(_ image: CGImage) -> Data {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        fatalError("Failed to encode PNG for size \(image.width)x\(image.height)")
    }
    return data
}

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

func buildICNS(chunks: [(fourCC: String, pixelSize: Int)]) -> Data {
    var body = Data()
    var pngCache: [Int: Data] = [:]

    for (fourCC, px) in chunks {
        let pngData: Data
        if let cached = pngCache[px] {
            pngData = cached
        } else {
            let encoded = encodePNG(renderIconImage(pixelSize: px))
            pngCache[px] = encoded
            pngData = encoded
        }
        let typeBytes = Array(fourCC.utf8)
        precondition(typeBytes.count == 4, "OSType must be 4 ASCII bytes")
        body.append(contentsOf: typeBytes)
        appendUInt32BE(UInt32(8 + pngData.count), to: &body)
        body.append(pngData)
    }

    var icns = Data()
    icns.append(contentsOf: Array("icns".utf8))
    appendUInt32BE(UInt32(8 + body.count), to: &icns)
    icns.append(body)
    return icns
}

let fm = FileManager.default
try fm.createDirectory(at: finalICNSURL.deletingLastPathComponent(), withIntermediateDirectories: true)

if let previewPath {
    let previewData = encodePNG(renderIconImage(pixelSize: 1024))
    let previewURL = URL(fileURLWithPath: previewPath)
    try fm.createDirectory(at: previewURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try previewData.write(to: previewURL)
}

let icnsChunks: [(String, Int)] = [
    ("icp4", 16),   // 16x16
    ("ic11", 32),   // 16x16@2x
    ("icp5", 32),   // 32x32
    ("ic12", 64),   // 32x32@2x
    ("ic07", 128),  // 128x128
    ("ic13", 256),  // 128x128@2x
    ("ic08", 256),  // 256x256
    ("ic14", 512),  // 256x256@2x
    ("ic09", 512),  // 512x512
    ("ic10", 1024)  // 512x512@2x
]

let icnsData = buildICNS(chunks: icnsChunks)
try icnsData.write(to: finalICNSURL)

print("Generated icon: \(finalICNSURL.path) (\(icnsData.count) bytes)")
