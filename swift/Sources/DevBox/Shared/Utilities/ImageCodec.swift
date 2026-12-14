import AppKit
import Foundation
import ImageIO

enum ImageCodec {
    static let rawPrefix = "rawrgba:"

    static func image(from payload: String) -> NSImage? {
        guard !payload.isEmpty else { return nil }
        if payload.hasPrefix(rawPrefix) { return rawRGBAImage(from: payload) }
        guard let data = Data(base64Encoded: payload) else { return nil }
        return NSImage(data: data)
    }

    static func pngData(from image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    /// Downscaled copy that fits `maxSide` points, for card/list thumbnails.
    static func thumbnail(from payload: String, maxSide: CGFloat) -> NSImage? {
        if !payload.hasPrefix(rawPrefix), let data = Data(base64Encoded: payload),
           let source = CGImageSourceCreateWithData(data as CFData, nil) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: Int(maxSide * 2),
                kCGImageSourceShouldCacheImmediately: true
            ]
            if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                let scale = min(1, maxSide / CGFloat(max(thumbnail.width, thumbnail.height)))
                return NSImage(cgImage: thumbnail, size: NSSize(width: CGFloat(thumbnail.width) * scale,
                                                               height: CGFloat(thumbnail.height) * scale))
            }
        }
        guard let source = image(from: payload), source.size.width > 0, source.size.height > 0 else { return nil }
        let scale = min(1, maxSide / max(source.size.width, source.size.height))
        let target = NSSize(width: max(1, source.size.width * scale), height: max(1, source.size.height * scale))
        let result = NSImage(size: target)
        result.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        source.draw(in: NSRect(origin: .zero, size: target), from: .zero, operation: .copy, fraction: 1)
        result.unlockFocus()
        return result
    }

    private static func rawRGBAImage(from payload: String) -> NSImage? {
        let parts = payload.dropFirst(rawPrefix.count).split(separator: ":", maxSplits: 3).map(String.init)
        guard parts.count == 4, let width = Int(parts[0]), let height = Int(parts[1]),
              let bytesPerRow = Int(parts[2]), let raw = Data(base64Encoded: parts[3]),
              width > 0, height > 0, bytesPerRow >= width * 4,
              raw.count == bytesPerRow * height else { return nil }
        guard let provider = CGDataProvider(data: raw as CFData),
              let cgImage = CGImage(width: width, height: height, bitsPerComponent: 8,
                                    bitsPerPixel: 32, bytesPerRow: bytesPerRow,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                    provider: provider, decode: nil, shouldInterpolate: false,
                                    intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: width, height: height))
    }
}
