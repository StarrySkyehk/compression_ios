import Foundation
import UniformTypeIdentifiers

enum ImageOutputFormat: String, CaseIterable, Codable, Identifiable, Sendable {
    case heic
    case jpeg
    case png

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .heic: return "HEIC (高效)"
        case .jpeg: return "JPEG (通用)"
        case .png: return "PNG (无损)"
        }
    }

    var shortName: String {
        rawValue.uppercased()
    }

    var fileExtension: String {
        switch self {
        case .heic: return "heic"
        case .jpeg: return "jpg"
        case .png: return "png"
        }
    }

    var utType: UTType {
        switch self {
        case .heic: return .heic
        case .jpeg: return .jpeg
        case .png: return .png
        }
    }

    var supportsLossyQuality: Bool {
        self != .png
    }
}

enum ImageResizeMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case original
    case maxEdge
    case percentage

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .original: return "原始尺寸"
        case .maxEdge: return "限制长边"
        case .percentage: return "按比例缩放"
        }
    }
}

enum MetadataPolicy: String, CaseIterable, Codable, Identifiable, Sendable {
    case keepAll
    case stripGPS
    case stripAll

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .keepAll: return "保留全部"
        case .stripGPS: return "仅移除位置"
        case .stripAll: return "彻底清除隐私"
        }
    }
}

enum ImagePreset: String, CaseIterable, Identifiable, Sendable {
    case heicBalanced
    case universalJPEG
    case webLight
    case losslessPNG
    case extremeCompact
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .heicBalanced: return "HEIC 均衡"
        case .universalJPEG: return "通用 JPEG"
        case .webLight: return "网页轻量"
        case .losslessPNG: return "无损 PNG"
        case .extremeCompact: return "极致瘦身"
        case .custom: return "自定义"
        }
    }

    var subtitle: String {
        switch self {
        case .heicBalanced: return "HEIC 75% · 原尺寸"
        case .universalJPEG: return "JPEG 80% · 高兼容"
        case .webLight: return "JPEG 72% · 1920px"
        case .losslessPNG: return "PNG 无损 · 保留EXIF"
        case .extremeCompact: return "HEIC 50% · 1280px"
        case .custom: return "自定义格式与尺寸"
        }
    }

    var systemImage: String {
        switch self {
        case .heicBalanced: return "photo.circle.fill"
        case .universalJPEG: return "square.and.arrow.up.circle.fill"
        case .webLight: return "globe.americas.fill"
        case .losslessPNG: return "diamond.circle.fill"
        case .extremeCompact: return "arrow.down.right.and.arrow.up.left.circle.fill"
        case .custom: return "slider.horizontal.3"
        }
    }

    func makeSettings() -> ImageCompressionSettings {
        switch self {
        case .heicBalanced:
            return ImageCompressionSettings(
                preset: .heicBalanced,
                format: .heic,
                quality: 0.75,
                resizeMode: .original,
                maxEdgePixels: 2048,
                scalePercentage: 1.0,
                metadataPolicy: .stripGPS
            )
        case .universalJPEG:
            return ImageCompressionSettings(
                preset: .universalJPEG,
                format: .jpeg,
                quality: 0.80,
                resizeMode: .original,
                maxEdgePixels: 2048,
                scalePercentage: 1.0,
                metadataPolicy: .stripGPS
            )
        case .webLight:
            return ImageCompressionSettings(
                preset: .webLight,
                format: .jpeg,
                quality: 0.72,
                resizeMode: .maxEdge,
                maxEdgePixels: 1920,
                scalePercentage: 0.75,
                metadataPolicy: .stripAll
            )
        case .losslessPNG:
            return ImageCompressionSettings(
                preset: .losslessPNG,
                format: .png,
                quality: 1.0,
                resizeMode: .original,
                maxEdgePixels: 4096,
                scalePercentage: 1.0,
                metadataPolicy: .keepAll
            )
        case .extremeCompact:
            return ImageCompressionSettings(
                preset: .extremeCompact,
                format: .heic,
                quality: 0.50,
                resizeMode: .maxEdge,
                maxEdgePixels: 1280,
                scalePercentage: 0.5,
                metadataPolicy: .stripAll
            )
        case .custom:
            var s = ImagePreset.heicBalanced.makeSettings()
            s.presetName = ImagePreset.custom.rawValue
            return s
        }
    }
}

struct ImageCompressionSettings: Codable, Equatable, Sendable {
    var presetName: String
    var format: ImageOutputFormat
    var quality: Double
    var resizeMode: ImageResizeMode
    var maxEdgePixels: Int
    var scalePercentage: Double
    var metadataPolicy: MetadataPolicy

    init(
        preset: ImagePreset = .heicBalanced,
        format: ImageOutputFormat = .heic,
        quality: Double = 0.75,
        resizeMode: ImageResizeMode = .original,
        maxEdgePixels: Int = 2048,
        scalePercentage: Double = 1.0,
        metadataPolicy: MetadataPolicy = .stripGPS
    ) {
        self.presetName = preset.rawValue
        self.format = format
        self.quality = quality
        self.resizeMode = resizeMode
        self.maxEdgePixels = maxEdgePixels
        self.scalePercentage = scalePercentage
        self.metadataPolicy = metadataPolicy
    }

    var preset: ImagePreset {
        get { ImagePreset(rawValue: presetName) ?? .custom }
        set { presetName = newValue.rawValue }
    }

    var shortSummary: String {
        let qText = format.supportsLossyQuality ? " \(Int((quality * 100).rounded()))%" : " 无损"
        let sizeText: String
        switch resizeMode {
        case .original: sizeText = "原尺寸"
        case .maxEdge: sizeText = "≤\(maxEdgePixels)px"
        case .percentage: sizeText = "\(Int((scalePercentage * 100).rounded()))%"
        }
        return "\(format.shortName)\(qText) · \(sizeText) · \(metadataPolicy.displayName)"
    }
}
