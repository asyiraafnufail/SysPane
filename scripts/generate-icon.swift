import Foundation
import CoreGraphics
import AppKit

let outputDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.iconset")
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

let specs: [(name: String, pixels: Int)] = [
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

func renderIcon(pixels: Int) -> Data? {
    let size = CGFloat(pixels)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    guard let nsContext = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsContext
    let ctx = nsContext.cgContext

    ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

    // Standard macOS squircle inset and corner radius.
    let margin = round(size * (pixels <= 32 ? 0.0625 : 0.0975))
    let bodyRect = CGRect(x: margin, y: margin, width: size - 2 * margin, height: size - 2 * margin)
    let bodyRadius = bodyRect.width * 0.2237
    let squirclePath = CGPath(roundedRect: bodyRect, cornerWidth: bodyRadius, cornerHeight: bodyRadius, transform: nil)

    // Dark charcoal background (#141416)
    ctx.setFillColor(CGColor(red: 0.078, green: 0.078, blue: 0.086, alpha: 1.0))
    ctx.addPath(squirclePath)
    ctx.fillPath()

    // Subtle hairline border (#34343A)
    let borderWidth = max(1.0, round(size * 0.008))
    let borderRect = bodyRect.insetBy(dx: borderWidth * 0.5, dy: borderWidth * 0.5)
    let borderPath = CGPath(
        roundedRect: borderRect,
        cornerWidth: bodyRadius - borderWidth * 0.5,
        cornerHeight: bodyRadius - borderWidth * 0.5,
        transform: nil
    )
    ctx.setStrokeColor(CGColor(red: 0.204, green: 0.204, blue: 0.227, alpha: 1.0))
    ctx.setLineWidth(borderWidth)
    ctx.addPath(borderPath)
    ctx.strokePath()

    // Centered asymmetric 2-column window schematic (#F5F5F7)
    let glyphWidth = round(bodyRect.width * 0.62)
    let glyphHeight = round(bodyRect.height * 0.48)
    let glyphX = round((size - glyphWidth) * 0.5)
    let glyphY = round((size - glyphHeight) * 0.5)
    let glyphRect = CGRect(x: glyphX, y: glyphY, width: glyphWidth, height: glyphHeight)

    let strokeWidth = max(1.0, round(size * (pixels <= 32 ? 0.0625 : 0.036)))
    let glyphRadius = max(1.5, round(glyphHeight * 0.14))
    let fgColor = CGColor(red: 0.961, green: 0.961, blue: 0.969, alpha: 1.0)
    let mutedFg = CGColor(red: 0.961, green: 0.961, blue: 0.969, alpha: 0.42)

    ctx.setStrokeColor(fgColor)
    ctx.setLineWidth(strokeWidth)

    let frameRect = glyphRect.insetBy(dx: strokeWidth * 0.5, dy: strokeWidth * 0.5)
    let framePath = CGPath(roundedRect: frameRect, cornerWidth: glyphRadius, cornerHeight: glyphRadius, transform: nil)
    ctx.addPath(framePath)
    ctx.strokePath()

    // Vertical split dividing narrow left sidebar (~31%) and right inspection pane.
    let splitX = round(glyphRect.minX + glyphRect.width * 0.31)
    ctx.beginPath()
    ctx.move(to: CGPoint(x: splitX, y: frameRect.minY))
    ctx.addLine(to: CGPoint(x: splitX, y: frameRect.maxY))
    ctx.strokePath()

    // Horizontal divider in right inspection pane.
    let midY = round(glyphRect.minY + glyphRect.height * 0.52)
    ctx.beginPath()
    ctx.move(to: CGPoint(x: splitX, y: midY))
    ctx.addLine(to: CGPoint(x: frameRect.maxX, y: midY))
    ctx.strokePath()

    // Minimalist bar details inside panes only at larger sizes (>= 64 px) so 16/32 stay crisp.
    if pixels >= 64 {
        let barHeight = max(2.0, round(size * 0.022))
        let sidebarPad = round(size * 0.032)
        let sidebarBarW = max(4.0, splitX - frameRect.minX - sidebarPad * 2)
        ctx.setFillColor(mutedFg)

        for i in 0..<3 {
            let y = frameRect.maxY - sidebarPad - barHeight - CGFloat(i) * (barHeight * 2.15)
            if y > frameRect.minY + sidebarPad {
                let r = CGRect(x: frameRect.minX + sidebarPad, y: y, width: sidebarBarW, height: barHeight)
                ctx.addPath(CGPath(roundedRect: r, cornerWidth: barHeight * 0.4, cornerHeight: barHeight * 0.4, transform: nil))
                ctx.fillPath()
            }
        }

        // Right pane flat metric bars
        let rightPad = round(size * 0.038)
        let rightMaxW = frameRect.maxX - splitX - rightPad * 2
        let topBarY = midY + round((frameRect.maxY - midY - barHeight) * 0.5)
        let botBarY = frameRect.minY + round((midY - frameRect.minY - barHeight) * 0.5)

        ctx.setFillColor(fgColor)
        let topBar = CGRect(x: splitX + rightPad, y: topBarY, width: round(rightMaxW * 0.68), height: barHeight)
        ctx.addPath(CGPath(roundedRect: topBar, cornerWidth: barHeight * 0.4, cornerHeight: barHeight * 0.4, transform: nil))
        ctx.fillPath()

        ctx.setFillColor(mutedFg)
        let botBar = CGRect(x: splitX + rightPad, y: botBarY, width: round(rightMaxW * 0.44), height: barHeight)
        ctx.addPath(CGPath(roundedRect: botBar, cornerWidth: barHeight * 0.4, cornerHeight: barHeight * 0.4, transform: nil))
        ctx.fillPath()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for spec in specs {
    guard let data = renderIcon(pixels: spec.pixels) else {
        fputs("Failed to render \(spec.name)\n", stderr)
        exit(1)
    }
    let url = outputDir.appendingPathComponent(spec.name)
    try data.write(to: url, options: .atomic)
    print("Generated \(spec.name) (\(spec.pixels)x\(spec.pixels))")
}
