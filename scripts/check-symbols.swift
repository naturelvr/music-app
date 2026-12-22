// Runs on the Mac runner: every name in the list (one per line) must be an SF Symbol.
// Also draws each one (200 pt, medium, black) into a folder, to compare with the design.
// Usage: swift check-symbols.swift <names.txt> <output folder>
import AppKit

let names = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
    .split(separator: "\n").map(String.init)
let folder = URL(fileURLWithPath: CommandLine.arguments[2])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

var missing: [String] = []
let look = NSImage.SymbolConfiguration(pointSize: 200, weight: .medium)
for name in names {
    guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(look) else {
        missing.append(name)
        continue
    }
    let size = symbol.size
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width.rounded(.up)),
                                        pixelsHigh: Int(size.height.rounded(.up)), bitsPerSample: 8, samplesPerPixel: 4,
                                        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                        bytesPerRow: 0, bitsPerPixel: 0) else { continue }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    symbol.draw(in: NSRect(origin: .zero, size: size))
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
}
print("\(names.count) icon names, \(missing.count) missing")
if names.isEmpty || !missing.isEmpty {
    print("::error::Not SF Symbols: \(missing.joined(separator: ", "))")
    exit(1)
}
