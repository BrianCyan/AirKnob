import AppKit

// Rasterize each representation from the original master, never from the next size up.
@main struct Icon {
    static func main() throws {
        let source = URL(fileURLWithPath: CommandLine.arguments[1])
        let folder = URL(fileURLWithPath: CommandLine.arguments[2])
        guard let image = NSBitmapImageRep(data: try Data(contentsOf: source))?.cgImage,
              image.width == 1024, image.height == 1024 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let pixels = points * scale
                let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                let context = NSGraphicsContext(bitmapImageRep: bitmap)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = context
                let cg = context.cgContext
                cg.interpolationQuality = .high
                cg.draw(image, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
                NSGraphicsContext.restoreGraphicsState()
                let suffix = scale == 1 ? "" : "@2x"
                try bitmap.representation(using: .png, properties: [:])!
                    .write(to: folder.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
            }
        }
    }
}
