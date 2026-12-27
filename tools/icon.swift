// Draws the app icon: three card pockets fanned on a dark binder page. Usage: swift icon.swift out.png
import AppKit
let size = 1024.0
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let c = NSGraphicsContext.current!.cgContext
func color(_ r: Double, _ g: Double, _ b: Double) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: 1) }
c.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil))
c.setFillColor(color(0.13, 0.145, 0.16)); c.fillPath()
let w = 176.0, h = w * 88 / 63, gap = 26.0
let x0 = (size - 3 * w - 2 * gap) / 2, y0 = (size - 2 * h - gap) / 2
let gold = color(0.96, 0.76, 0.27), pocket = color(0.25, 0.27, 0.295)
let fills = [pocket, gold, pocket, color(0.90, 0.36, 0.30), pocket, color(0.36, 0.62, 0.82)]
for i in 0..<6 {
    let r = CGRect(x: x0 + Double(i % 3) * (w + gap), y: y0 + Double(i / 3) * (h + gap), width: w, height: h)
    c.addPath(CGPath(roundedRect: r, cornerWidth: 18, cornerHeight: 18, transform: nil)); c.setFillColor(fills[i]); c.fillPath()
    if fills[i] != pocket {
        c.addPath(CGPath(roundedRect: CGRect(x: r.minX + 20, y: r.midY - 2, width: w - 40, height: h / 2 - 34), cornerWidth: 8, cornerHeight: 8, transform: nil))
        c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.38)); c.fillPath()
    }
}
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
