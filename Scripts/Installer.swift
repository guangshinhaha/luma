import AppKit

let lake = NSImage(contentsOfFile: "Assets/Lake.png")!
let ink = NSColor(srgbRed: 0.11, green: 0.16, blue: 0.25, alpha: 1)
let accent = NSColor(srgbRed: 0.25, green: 0.38, blue: 0.88, alpha: 1)
let title = NSFont.systemFont(ofSize: 29, weight: .semibold)
func centered(_ text: String, y: CGFloat, font: NSFont, color: NSColor) {
    let label = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
    label.draw(at: NSPoint(x: (660 - label.size().width) / 2, y: y))
}
for scale in [1, 2] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 660 * scale, pixelsHigh: 440 * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = NSSize(width: 660, height: 440)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)!
    lake.draw(in: NSRect(x: 0, y: 0, width: 660, height: 440))
    centered("Install Luma", y: 365, font: NSFont(descriptor: title.fontDescriptor.withDesign(.serif)!, size: 29)!, color: ink)
    centered("Drag Luma into Applications to get started.", y: 335, font: .systemFont(ofSize: 15), color: ink)
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 288, y: 250))
    arrow.line(to: NSPoint(x: 372, y: 250))
    arrow.move(to: NSPoint(x: 358, y: 264))
    arrow.line(to: NSPoint(x: 372, y: 250))
    arrow.line(to: NSPoint(x: 358, y: 236))
    arrow.lineWidth = 4
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    accent.setStroke()
    arrow.stroke()
    NSGraphicsContext.restoreGraphicsState()
    let suffix = scale == 2 ? "@2x" : ""
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".local/Installer\(suffix).png"))
}
