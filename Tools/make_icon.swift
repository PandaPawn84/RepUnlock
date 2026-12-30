// Draws RepUnlock/Assets.xcassets/AppIcon.appiconset/AppIcon.png. Run from the project folder:
//   swift Tools/make_icon.swift RepUnlock/Assets.xcassets/AppIcon.appiconset/AppIcon.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let S = 1024.0
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func rgb(_ r: Double, _ g: Double, _ b: Double) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }

// Background: deep green at the bottom to the app's bright green at the top (CG y is up).
let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                      colors: [rgb(0.04, 0.33, 0.20), rgb(0.18, 0.80, 0.443)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: S * 0.3, y: 0), end: CGPoint(x: S * 0.7, y: S), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

let white = rgb(1, 1, 1)
ctx.setFillColor(white)
ctx.setStrokeColor(white)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)

// A person at the top of a push-up, side view, facing left. (CG y points up.)
let floorY = 270.0
let hand = CGPoint(x: 300, y: floorY + 30)
let shoulder = CGPoint(x: 318, y: floorY + 230)
let toe = CGPoint(x: 800, y: floorY + 30)

// Floor.
ctx.setAlpha(0.55)
ctx.setLineWidth(22)
ctx.move(to: CGPoint(x: 170, y: floorY)); ctx.addLine(to: CGPoint(x: 870, y: floorY))
ctx.strokePath()
ctx.setAlpha(1)

// Body: one straight line from shoulders to toes, tapering smoothly from chest to feet.
let steps = 60
for i in 0..<steps {
    let a = Double(i) / Double(steps), b = Double(i + 1) / Double(steps)
    ctx.setLineWidth(120 - 64 * a)
    ctx.move(to: CGPoint(x: shoulder.x + (toe.x - shoulder.x) * a, y: shoulder.y + (toe.y - shoulder.y) * a))
    ctx.addLine(to: CGPoint(x: shoulder.x + (toe.x - shoulder.x) * b, y: shoulder.y + (toe.y - shoulder.y) * b))
    ctx.strokePath()
}
ctx.setLineWidth(66)
ctx.move(to: shoulder); ctx.addLine(to: hand); ctx.strokePath()

// Head.
ctx.fillEllipse(in: CGRect(x: shoulder.x - 140, y: shoulder.y + 8, width: 132, height: 132))

// Upward arrow above the back: each rep earns time.
ctx.setLineWidth(46)
let ax = 640.0
ctx.move(to: CGPoint(x: ax, y: 560)); ctx.addLine(to: CGPoint(x: ax, y: 760)); ctx.strokePath()
ctx.move(to: CGPoint(x: ax - 80, y: 680)); ctx.addLine(to: CGPoint(x: ax, y: 760)); ctx.addLine(to: CGPoint(x: ax + 80, y: 680))
ctx.strokePath()

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
CGImageDestinationFinalize(dest)
print("wrote", out.path)
