// Draws AppIcon.icns: a switch on a football pitch. Only needed to change the icon:  swift src/app/icon.swift src/app/AppIcon.icns
import AppKit

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext; c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
    func gradient(_ a: CGColor, _ b: CGColor, from: CGFloat, to: CGFloat) { c.drawLinearGradient(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [a, b] as CFArray, locations: [0, 1])!, start: CGPoint(x: 0, y: from), end: CGPoint(x: 0, y: to), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]) }
    // Apple's icon grid: an 824 pt tile on a 1024 pt canvas
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824), shape = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0, 0, 0, 0.3)); c.addPath(shape); c.setFillColor(rgb(0.2, 0.6, 0.25)); c.fillPath(); c.restoreGState()
    c.saveGState(); c.addPath(shape); c.clip()
    gradient(rgb(0.36, 0.78, 0.39), rgb(0.13, 0.54, 0.24), from: 924, to: 100)
    c.setFillColor(rgb(1, 1, 1, 0.075)); for i in stride(from: 0, to: 8, by: 2) { c.fill(CGRect(x: 100 + CGFloat(i) * 103, y: 100, width: 103, height: 824)) } // mowing stripes
    c.setStrokeColor(rgb(1, 1, 1, 0.55)); c.setLineWidth(14)
    c.move(to: CGPoint(x: 512, y: 100)); c.addLine(to: CGPoint(x: 512, y: 924)); c.strokePath()
    c.strokeEllipse(in: CGRect(x: 512 - 285, y: 512 - 285, width: 570, height: 570))
    for x in [CGFloat(100), 924] { c.stroke(CGRect(x: x - 105, y: 512 - 190, width: 210, height: 380)) }
    c.restoreGState()
    // the switch
    let track = CGRect(x: 512 - 225, y: 512 - 135, width: 450, height: 270), pill = CGPath(roundedRect: track, cornerWidth: 135, cornerHeight: 135, transform: nil)
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -12), blur: 40, color: rgb(0, 0.2, 0.05, 0.45)); c.addPath(pill); c.setFillColor(rgb(0.1, 0.45, 0.95)); c.fillPath(); c.restoreGState()
    c.saveGState(); c.addPath(pill); c.clip(); gradient(rgb(0.25, 0.6, 1), rgb(0.08, 0.42, 0.95), from: track.maxY, to: track.minY); c.restoreGState()
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: rgb(0, 0, 0, 0.3)); c.setFillColor(rgb(1, 1, 1)); c.fillEllipse(in: CGRect(x: track.maxX - 270 + 22, y: track.minY + 22, width: 226, height: 226)); c.restoreGState()
    NSGraphicsContext.restoreGraphicsState(); return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments[1]), set = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(getpid()).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] { try draw(s).write(to: set.appendingPathComponent("icon_\(s)x\(s).png")); try draw(s * 2).write(to: set.appendingPathComponent("icon_\(s)x\(s)@2x.png")) }
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil"); p.arguments = ["-c", "icns", set.path, "-o", out.path]; try p.run(); p.waitUntilExit()
try FileManager.default.removeItem(at: set); exit(p.terminationStatus)
