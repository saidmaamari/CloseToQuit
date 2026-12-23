import AppKit
let S: CGFloat = 1024
let img = NSImage(size: NSSize(width: S, height: S))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext
// macOS-style rounded square with margin (Apple grid: 824 body in 1024 canvas)
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let squircle = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: NSColor.black.withAlphaComponent(0.35).cgColor)
ctx.addPath(squircle); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState(); ctx.addPath(squircle); ctx.clip()
let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
  colors: [NSColor(srgbRed: 0.16, green: 0.18, blue: 0.26, alpha: 1).cgColor,
           NSColor(srgbRed: 0.06, green: 0.07, blue: 0.11, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])
ctx.restoreGState()
// The "gone" window: dashed outline
let win = CGRect(x: 230, y: 250, width: 564, height: 470)
let winPath = CGPath(roundedRect: win, cornerWidth: 44, cornerHeight: 44, transform: nil)
ctx.addPath(winPath)
ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.38).cgColor)
ctx.setLineWidth(18); ctx.setLineDash(phase: 0, lengths: [38, 28]); ctx.setLineCap(.round)
ctx.strokePath(); ctx.setLineDash(phase: 0, lengths: [])
// title bar divider (faint)
ctx.move(to: CGPoint(x: win.minX + 30, y: win.maxY - 120)); ctx.addLine(to: CGPoint(x: win.maxX - 30, y: win.maxY - 120))
ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.16).cgColor); ctx.setLineWidth(10); ctx.strokePath()
// faint yellow and green lights
let cy = win.maxY - 62
for (i, c) in [(1, NSColor(srgbRed: 1, green: 0.74, blue: 0.18, alpha: 0.30)), (2, NSColor(srgbRed: 0.16, green: 0.79, blue: 0.25, alpha: 0.30))] {
  let x = win.minX + 74 + CGFloat(i) * 70
  ctx.setFillColor(c.cgColor); ctx.fillEllipse(in: CGRect(x: x - 22, y: cy - 22, width: 44, height: 44))
}
// big solid red close button, centered on the window, with glow
let r: CGFloat = 150, center = CGPoint(x: win.midX, y: win.midY - 40)
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 70, color: NSColor(srgbRed: 1, green: 0.3, blue: 0.27, alpha: 0.7).cgColor)
let red = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
  colors: [NSColor(srgbRed: 1.0, green: 0.42, blue: 0.38, alpha: 1).cgColor,
           NSColor(srgbRed: 0.90, green: 0.22, blue: 0.20, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
ctx.addEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: 2*r, height: 2*r)); ctx.clip()
ctx.drawLinearGradient(red, start: CGPoint(x: 0, y: center.y + r), end: CGPoint(x: 0, y: center.y - r), options: [])
ctx.restoreGState()
// the × on it
let k: CGFloat = 58
ctx.setStrokeColor(NSColor(srgbRed: 0.42, green: 0.04, blue: 0.04, alpha: 0.85).cgColor)
ctx.setLineWidth(30); ctx.setLineCap(.round)
ctx.move(to: CGPoint(x: center.x - k, y: center.y - k)); ctx.addLine(to: CGPoint(x: center.x + k, y: center.y + k))
ctx.move(to: CGPoint(x: center.x - k, y: center.y + k)); ctx.addLine(to: CGPoint(x: center.x + k, y: center.y - k))
ctx.strokePath()
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
