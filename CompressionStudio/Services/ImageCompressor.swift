import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum ImageCompressionError: LocalizedError {
    case invalidSource
    case failedToCreateThumbnail
    case failedToCreateDestination
    case failedToFinalize

    var errorDescription: String? {
        switch self {
        case .invalidSource:
            return "无法打开源图片文件"
        case .failedToCreateThumbnail:
            return "图片重采样或解码失败"
        case .failedToCreateDestination:
            return "无法创建输出图片文件"
        case .failedToFinalize:
            return "写入压缩图片失败"
        }
    }
}

enum ImageCompressor {
    static func compress(
        sourceURL: URL,
        outputDirectory: URL,
        settings: ImageCompressionSettings
    ) async throws -> URL {
        try Task.checkCancellation()
        return try await Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            return try compressSynchronously(
                sourceURL: sourceURL,
                outputDirectory: outputDirectory,
                settings: settings
            )
        }.value
    }

    static func compressSynchronously(
        sourceURL: URL,
        outputDirectory: URL,
        settings: ImageCompressionSettings
    ) throws -> URL {
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil) else {
            throw ImageCompressionError.invalidSource
        }

        let sourceProperties = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        var pixelWidth = sourceProperties[kCGImagePropertyPixelWidth] as? Int ?? 0
        var pixelHeight = sourceProperties[kCGImagePropertyPixelHeight] as? Int ?? 0
        let orientation = sourceProperties[kCGImagePropertyOrientation] as? Int ?? 1
        if (5...8).contains(orientation) {
            swap(&pixelWidth, &pixelHeight)
        }
        let maxCurrentEdge = max(1, max(pixelWidth, pixelHeight))

        let outputURL = FileStaging.uniqueOutputURL(
            in: outputDirectory,
            baseName: sourceURL.deletingPathExtension().lastPathComponent,
            fileExtension: settings.format.fileExtension
        )

        guard let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL,
            settings.format.utType.identifier as CFString,
            1,
            nil
        ) else {
            throw ImageCompressionError.failedToCreateDestination
        }

        let qualityValue = min(max(settings.quality, 0.1), 1.0)

        // Determine if resizing or full privacy stripping requires pixel re-rendering
        let targetMaxPixelSize: Int?
        switch settings.resizeMode {
        case .original:
            targetMaxPixelSize = nil
        case .maxEdge:
            let cap = max(64, settings.maxEdgePixels)
            targetMaxPixelSize = maxCurrentEdge > cap ? cap : nil
        case .percentage:
            let scale = min(max(settings.scalePercentage, 0.1), 1.0)
            let scaled = max(64, Int((Double(maxCurrentEdge) * scale).rounded()))
            targetMaxPixelSize = scaled < maxCurrentEdge ? scaled : nil
        }

        if let maxPixel = targetMaxPixelSize {
            // Downscale cleanly with transform baked in
            let thumbOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                kCGImageSourceShouldCacheImmediately: true
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
                throw ImageCompressionError.failedToCreateThumbnail
            }

            var destProperties = filteredMetadata(
                from: sourceProperties,
                policy: settings.metadataPolicy,
                orientationAlreadyBaked: true
            )
            if settings.format.supportsLossyQuality {
                destProperties[kCGImageDestinationLossyCompressionQuality] = qualityValue
            }
            CGImageDestinationAddImage(destination, cgImage, destProperties as CFDictionary)
        } else if settings.metadataPolicy == .stripAll {
            // Render upright full-size CGImage with zero metadata dictionaries
            let renderOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxCurrentEdge,
                kCGImageSourceShouldCacheImmediately: true
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, renderOptions as CFDictionary) else {
                throw ImageCompressionError.failedToCreateThumbnail
            }
            var destProperties: [CFString: Any] = [:]
            if settings.format.supportsLossyQuality {
                destProperties[kCGImageDestinationLossyCompressionQuality] = qualityValue
            }
            CGImageDestinationAddImage(destination, cgImage, destProperties as CFDictionary)
        } else if settings.metadataPolicy == .stripGPS {
            guard let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw ImageCompressionError.failedToCreateThumbnail
            }
            var destProperties = filteredMetadata(
                from: sourceProperties,
                policy: .stripGPS,
                orientationAlreadyBaked: false
            )
            if settings.format.supportsLossyQuality {
                destProperties[kCGImageDestinationLossyCompressionQuality] = qualityValue
            }
            CGImageDestinationAddImage(destination, cgImage, destProperties as CFDictionary)
        } else {
            // Original dimensions with keepAll via direct source transcoding
            var options: [CFString: Any] = [:]
            if settings.format.supportsLossyQuality {
                options[kCGImageDestinationLossyCompressionQuality] = qualityValue
            }
            CGImageDestinationAddImageFromSource(destination, source, 0, options as CFDictionary)
        }

        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: outputURL)
            throw ImageCompressionError.failedToFinalize
        }

        return outputURL
    }

    private static func filteredMetadata(
        from sourceProperties: [CFString: Any],
        policy: MetadataPolicy,
        orientationAlreadyBaked: Bool
    ) -> [CFString: Any] {
        switch policy {
        case .stripAll:
            return [:]
        case .stripGPS, .keepAll:
            var result: [CFString: Any] = [:]
            if let exif = sourceProperties[kCGImagePropertyExifDictionary] {
                result[kCGImagePropertyExifDictionary] = exif
            }
            if var tiff = sourceProperties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                if orientationAlreadyBaked {
                    tiff.removeValue(forKey: kCGImagePropertyOrientation)
                }
                result[kCGImagePropertyTIFFDictionary] = tiff
            }
            if let iptc = sourceProperties[kCGImagePropertyIPTCDictionary] {
                result[kCGImagePropertyIPTCDictionary] = iptc
            }
            if policy == .keepAll, let gps = sourceProperties[kCGImagePropertyGPSDictionary] {
                result[kCGImagePropertyGPSDictionary] = gps
            }
            if !orientationAlreadyBaked, let orientation = sourceProperties[kCGImagePropertyOrientation] {
                result[kCGImagePropertyOrientation] = orientation
            }
            return result
        }
    }
}
