import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct PreparedImage: Sendable, Equatable {
    var data: Data
    var mimeType: String
    var width, height: Int
}

/// Draws a picture anew in a size the service accepts. That also drops everything hidden in the file, such as the place it was taken.
enum ImagePreparation {
    /// More detail is not visible in any of the services.
    static let longestEdge = 2560

    /// Width divided by height when upright; nil if this is not a readable picture.
    static func aspectRatio(_ data: Data) -> Double? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Double, let height = properties[kCGImagePropertyPixelHeight] as? Double, width > 0, height > 0
        else { return nil }
        // From 5 on the picture is stored lying on its side.
        return (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5 ? height / width : width / height
    }

    static func thumbnail(_ data: Data, longestEdge: Int) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { upright($0, longestEdge) }
    }

    private static func upright(_ source: CGImageSource, _ edge: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: edge,
        ] as CFDictionary)
    }

    static func prepare(_ data: Data, maxBytes: Int, maxPixels: Int) -> PreparedImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { return nil }
        let isPNG = CGImageSourceGetType(source) as String? == UTType.png.identifier
        let scale = min(1, (Double(maxPixels) / (Double(width) * Double(height))).squareRoot())
        var edge = min(longestEdge, Int(Double(max(width, height)) * scale))

        // Shrinking ends at 64 pixels; a picture that is smaller from the start is tried as it is.
        let smallest = max(1, min(64, edge))
        while edge >= smallest {
            guard let image = upright(source, edge) else { return nil }
            // Drawings and screenshots stay sharp as PNG if they fit.
            if isPNG, let png = encode(image, .png, 1), png.count <= maxBytes {
                return PreparedImage(data: png, mimeType: "image/png", width: image.width, height: image.height)
            }
            for quality in [0.9, 0.8, 0.65] {
                if let jpeg = encode(image, .jpeg, quality), jpeg.count <= maxBytes {
                    return PreparedImage(data: jpeg, mimeType: "image/jpeg", width: image.width, height: image.height)
                }
            }
            edge = edge * 3 / 4
        }
        return nil
    }

    private static func encode(_ image: CGImage, _ type: UTType, _ quality: Double) -> Data? {
        let alpha: CGImageAlphaInfo = type == .png ? .premultipliedLast : .noneSkipLast
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: alpha.rawValue)
        else { return nil }
        let area = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        if type != .png {
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(area)
        }
        context.draw(image, in: area)
        let result = NSMutableData()
        guard let drawn = context.makeImage(), let target = CGImageDestinationCreateWithData(result, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, drawn, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(target) ? result as Data : nil
    }
}
