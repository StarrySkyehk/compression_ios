import Foundation
import CoreGraphics

struct VideoMetadata: Sendable, Equatable {
    let url: URL
    let fileName: String
    let fileSize: Int64
    let duration: Double
    let naturalWidth: Int
    let naturalHeight: Int
    let displayWidth: Int
    let displayHeight: Int
    let frameRate: Double
    let videoBitrate: Int
    let codecName: String
    let hasAudio: Bool
    let audioChannels: Int
    let audioSampleRate: Int
    let isHDR: Bool

    var displaySize: CGSize {
        CGSize(width: max(2, displayWidth), height: max(2, displayHeight))
    }

    var resolutionLabel: String {
        "\(displayWidth)×\(displayHeight)"
    }

    var shortQualityTag: String {
        let longEdge = max(displayWidth, displayHeight)
        if longEdge >= 3840 { return "4K" }
        if longEdge >= 1920 { return "1080p" }
        if longEdge >= 1280 { return "720p" }
        return "\(min(displayWidth, displayHeight))p"
    }
}

struct ImageMetadata: Sendable, Equatable {
    let url: URL
    let fileName: String
    let fileSize: Int64
    let width: Int
    let height: Int
    let formatName: String
    let hasEXIF: Bool
    let hasGPS: Bool
    let colorSpaceName: String

    var resolutionLabel: String {
        "\(width)×\(height)"
    }

    var megapixelsLabel: String {
        let mp = Double(width * height) / 1_000_000.0
        return String(format: "%.1f MP", mp)
    }
}
