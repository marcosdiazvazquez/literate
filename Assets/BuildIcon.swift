import AppKit

// Each modern ICNS entry is a four-byte type, a big-endian length (including
// the header), and a PNG. Draw the vector at each size to keep the edges sharp.
func entry(_ type: String, _ content: Data) -> Data {
    let length = withUnsafeBytes(of: UInt32(content.count + 8).bigEndian) { Data($0) }
    return Data(type.utf8) + length + content
}

let book = NSImage(contentsOfFile: "Assets/Book.svg")!
let types = ["icp4", "icp5", "icp6", "ic07", "ic08", "ic09", "ic10"]
var images = Data()
for (index, type) in types.enumerated() {
    let size = 16 << index
    let canvas = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: canvas)
    book.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
    NSGraphicsContext.restoreGraphicsState()
    images.append(entry(type, canvas.representation(using: .png, properties: [:])!))
}
try entry("icns", images).write(to: URL(filePath: ".build/Book.icns"))
