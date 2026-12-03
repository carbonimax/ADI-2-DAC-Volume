// Dessine l'icône : swiftc -o build/make-icon Icon/make-icon.swift && build/make-icon Icon/icon.png
import AppKit

let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
func gradient(_ first: CGColor, _ last: CGColor) -> CGGradient { CGGradient(colorsSpace: space, colors: [first, last] as CFArray, locations: [0, 1])! }
func radians(_ degrees: CGFloat) -> CGFloat { degrees * .pi / 180 }
let center = CGPoint(x: 512, y: 512)

// Fond : carré arrondi au gabarit macOS (824 pt dans 1024).
let plate = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: color(0, 0, 0, 0.45))
ctx.addPath(plate); ctx.setFillColor(color(0.1, 0.12, 0.15)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(plate); ctx.clip()
ctx.drawLinearGradient(gradient(color(0.22, 0.26, 0.32), color(0.06, 0.07, 0.09)), start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
ctx.drawRadialGradient(gradient(color(0.15, 0.85, 0.65, 0.28), color(0.15, 0.85, 0.65, 0)), startCenter: center, startRadius: 0, endCenter: center, endRadius: 430, options: [])
ctx.restoreGState()

// Arc de niveau : piste sombre, puis portion allumée en dégradé, avec halo.
let start: CGFloat = 225, sweep: CGFloat = 270, level: CGFloat = 0.68, radius: CGFloat = 310
func arc(_ fraction: CGFloat) -> CGPath {
    let path = CGMutablePath()
    path.addArc(center: center, radius: radius, startAngle: radians(start), endAngle: radians(start - sweep * fraction), clockwise: true)
    return path
}
ctx.setLineCap(.round)
ctx.setLineWidth(44)
ctx.addPath(arc(1)); ctx.setStrokeColor(color(0, 0, 0, 0.5)); ctx.strokePath()
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 46, color: color(0.2, 1, 0.7, 0.75))
ctx.addPath(arc(level)); ctx.setStrokeColor(color(0.2, 0.9, 0.65)); ctx.strokePath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(arc(level).copy(strokingWithWidth: 44, lineCap: .round, lineJoin: .round, miterLimit: 1)); ctx.clip()
ctx.drawLinearGradient(gradient(color(0.16, 0.7, 1), color(0.35, 1, 0.55)), start: CGPoint(x: 220, y: 300), end: CGPoint(x: 800, y: 700), options: [])
ctx.restoreGState()

// Bouton rotatif.
let knob = CGRect(x: 512 - 220, y: 512 - 220, width: 440, height: 440)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -22), blur: 44, color: color(0, 0, 0, 0.7))
ctx.setFillColor(color(0.1, 0.11, 0.13)); ctx.fillEllipse(in: knob)
ctx.restoreGState()
ctx.saveGState()
ctx.addEllipse(in: knob); ctx.clip()
ctx.drawLinearGradient(gradient(color(0.44, 0.48, 0.54), color(0.1, 0.11, 0.13)), start: CGPoint(x: 512, y: 732), end: CGPoint(x: 512, y: 292), options: [])
ctx.restoreGState()
ctx.saveGState()
ctx.addEllipse(in: knob.insetBy(dx: 16, dy: 16)); ctx.clip()
ctx.drawLinearGradient(gradient(color(0.24, 0.27, 0.31), color(0.13, 0.15, 0.18)), start: CGPoint(x: 512, y: 716), end: CGPoint(x: 512, y: 308), options: [])
ctx.restoreGState()

// Repère lumineux, aligné sur la fin de l'arc.
let angle = radians(start - sweep * level)
let dot = CGPoint(x: center.x + cos(angle) * 148, y: center.y + sin(angle) * 148)
ctx.setShadow(offset: .zero, blur: 34, color: color(0.3, 1, 0.65, 0.9))
ctx.setFillColor(color(0.55, 1, 0.75))
ctx.fillEllipse(in: CGRect(x: dot.x - 26, y: dot.y - 26, width: 52, height: 52))

let png = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
