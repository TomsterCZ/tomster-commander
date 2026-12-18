// Turns Icon/icon_source.png into Icon/icon_1024.png: scaled to the standard Mac icon proportions, transparent margin.
// Run: swift Icon/prepare_icon.swift Icon/icon_source.png Icon/icon_1024.png
import AppKit
let src = NSImage(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))!
let out = CommandLine.arguments[2]
let S = 1024, side = 914.0
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: S, pixelsHigh: S, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current?.imageInterpolation = .high
let o = (Double(S) - side) / 2
src.draw(in: NSRect(x: o, y: o, width: side, height: side), from: .zero, operation: .sourceOver, fraction: 1)
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote", out)
