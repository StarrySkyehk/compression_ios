import Foundation
import AVFoundation
import CoreMedia
import ImageIO
import UIKit
import UniformTypeIdentifiers

enum FileStaging {
    static var stagingDirectory: URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CompressionStudioStaging", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var outputDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = docs.appendingPathComponent("CompressedOutputs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func copyToStaging(from sourceURL: URL, preferredExtension: String? = nil) throws -> URL {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let ext = preferredExtension ?? (sourceURL.pathExtension.isEmpty ? "dat" : sourceURL.pathExtension)
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let sanitizedBase = baseName.isEmpty ? "media" : baseName
        let folder = stagingDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let dest = folder.appendingPathComponent(sanitizedBase).appendingPathExtension(ext)
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }

        var coordinationError: NSError?
        var copyError: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: sourceURL, options: [], error: &coordinationError) { coordinatedURL in
            do {
                try FileManager.default.copyItem(at: coordinatedURL, to: dest)
            } catch {
                copyError = error
            }
        }
        if let copyError {
            throw copyError
        }
        if let coordinationError {
            throw coordinationError
        }
        return dest
    }

    /// Claims a file delivered by `UIDocumentPickerViewController(forOpeningContentTypes:asCopy: true)`.
    /// Attempts an O(1) move on the same sandbox volume first, falling back to coordinated copy.
    static func claimPickedFile(from sourceURL: URL, preferredExtension: String? = nil) throws -> URL {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let ext = preferredExtension ?? (sourceURL.pathExtension.isEmpty ? "dat" : sourceURL.pathExtension)
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let sanitizedBase = baseName.isEmpty ? "media" : baseName
        let folder = stagingDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let dest = folder.appendingPathComponent(sanitizedBase).appendingPathExtension(ext)
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }

        do {
            try FileManager.default.moveItem(at: sourceURL, to: dest)
            return dest
        } catch {
            try? FileManager.default.removeItem(at: folder)
            return try copyToStaging(from: sourceURL, preferredExtension: ext)
        }
    }

    static func uniqueOutputURL(
        in directory: URL,
        baseName: String,
        fileExtension: String,
        suffix: String = "_compressed"
    ) -> URL {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let cleanBase = baseName.isEmpty ? "output" : baseName
        let candidate = directory
            .appendingPathComponent("\(cleanBase)\(suffix)")
            .appendingPathExtension(fileExtension)
        if !FileManager.default.fileExists(atPath: candidate.path) {
            return candidate
        }
        let stamp = Int(Date().timeIntervalSince1970)
        return directory
            .appendingPathComponent("\(cleanBase)\(suffix)_\(stamp)_\(UUID().uuidString.prefix(4))")
            .appendingPathExtension(fileExtension)
    }

    static func fileSize(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    static func clearStagingCache() {
        let fm = FileManager.default
        if fm.fileExists(atPath: stagingDirectory.path) {
            try? fm.removeItem(at: stagingDirectory)
        }
        try? fm.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
    }
}

enum MediaInspectorError: LocalizedError {
    case missingVideoTrack
    case invalidImageSource

    var errorDescription: String? {
        switch self {
        case .missingVideoTrack:
            return "未在文件中找到有效的视频轨道"
        case .invalidImageSource:
            return "无法读取该图片文件"
        }
    }
}

enum MediaInspector {
    static func inspectVideo(at url: URL) async throws -> VideoMetadata {
        let asset = AVURLAsset(url: url)
        let durationTime = try await asset.load(.duration)
        let duration = max(0.0, CMTimeGetSeconds(durationTime))

        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let videoTrack = videoTracks.first else {
            throw MediaInspectorError.missingVideoTrack
        }

        let naturalSize = try await videoTrack.load(.naturalSize)
        let preferredTransform = try await videoTrack.load(.preferredTransform)
        let nominalFPS = Double(try await videoTrack.load(.nominalFrameRate))
        let estimatedRate = Int((try await videoTrack.load(.estimatedDataRate)).rounded())
        let formatDescriptions = try await videoTrack.load(.formatDescriptions)

        let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let displayWidth = max(2, Int(abs(transformedRect.width).rounded()))
        let displayHeight = max(2, Int(abs(transformedRect.height).rounded()))

        var codecName = "Unknown"
        var isHDR = false
        if let desc = formatDescriptions.first {
            let subType = CMFormatDescriptionGetMediaSubType(desc)
            codecName = fourCCString(subType)
            if let extensions = CMFormatDescriptionGetExtensions(desc) as? [String: Any],
               let transfer = extensions[kCMFormatDescriptionExtension_TransferFunction as String] as? String {
                let hdrTransfers: Set<String> = [
                    kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String,
                    kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String
                ]
                isHDR = hdrTransfers.contains(transfer)
            }
        }

        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        var hasAudio = false
        var audioChannels = 0
        var audioSampleRate = 48000
        if let audioTrack = audioTracks.first {
            hasAudio = true
            let audioDescriptions = try await audioTrack.load(.formatDescriptions)
            if let audioDesc = audioDescriptions.first,
               let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(audioDesc)?.pointee {
                audioChannels = Int(asbd.mChannelsPerFrame)
                audioSampleRate = Int(asbd.mSampleRate.rounded())
            }
        }

        let fileSize = FileStaging.fileSize(at: url)
        return VideoMetadata(
            url: url,
            fileName: url.lastPathComponent,
            fileSize: fileSize,
            duration: duration.isFinite ? duration : 0,
            naturalWidth: Int(abs(naturalSize.width).rounded()),
            naturalHeight: Int(abs(naturalSize.height).rounded()),
            displayWidth: displayWidth,
            displayHeight: displayHeight,
            frameRate: nominalFPS > 0 ? nominalFPS : 30.0,
            videoBitrate: max(0, estimatedRate),
            codecName: codecName,
            hasAudio: hasAudio,
            audioChannels: max(audioChannels, hasAudio ? 2 : 0),
            audioSampleRate: audioSampleRate > 0 ? audioSampleRate : 48000,
            isHDR: isHDR
        )
    }

    static func generateVideoThumbnail(at url: URL, maxDimension: CGFloat = 640) async -> UIImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxDimension, height: maxDimension)
        do {
            let result = try await generator.image(at: .zero)
            return UIImage(cgImage: result.image)
        } catch {
            return nil
        }
    }

    static func inspectImage(at url: URL) throws -> ImageMetadata {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw MediaInspectorError.invalidImageSource
        }
        let properties = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        var width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        var height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        // Orientations 5, 6, 7, 8 swap width and height
        if (5...8).contains(orientation) {
            swap(&width, &height)
        }

        let structuralExifKeys: Set<String> = [
            kCGImagePropertyExifColorSpace as String,
            kCGImagePropertyExifPixelXDimension as String,
            kCGImagePropertyExifPixelYDimension as String,
            kCGImagePropertyExifVersion as String,
            kCGImagePropertyExifFlashPixVersion as String,
            kCGImagePropertyExifComponentsConfiguration as String
        ]
        let exifDict = (properties[kCGImagePropertyExifDictionary] as? [String: Any]) ?? [:]
        let hasEXIF = exifDict.keys.contains { !structuralExifKeys.contains($0) }
        let hasGPS = properties[kCGImagePropertyGPSDictionary] != nil
        let colorSpace = properties[kCGImagePropertyColorModel] as? String ?? "RGB"

        var formatName = url.pathExtension.uppercased()
        if let utiString = CGImageSourceGetType(source) as String?,
           let utType = UTType(utiString) {
            formatName = utType.preferredFilenameExtension?.uppercased() ?? formatName
        }

        return ImageMetadata(
            url: url,
            fileName: url.lastPathComponent,
            fileSize: FileStaging.fileSize(at: url),
            width: max(1, width),
            height: max(1, height),
            formatName: formatName.isEmpty ? "IMG" : formatName,
            hasEXIF: hasEXIF,
            hasGPS: hasGPS,
            colorSpaceName: colorSpace
        )
    }

    private static func fourCCString(_ code: FourCharCode) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xFF),
            UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF),
            UInt8(code & 0xFF)
        ]
        let raw = String(bytes: bytes, encoding: .ascii)?.trimmingCharacters(in: .whitespaces) ?? "VID"
        switch raw.lowercased() {
        case "hvc1", "hev1": return "HEVC"
        case "avc1": return "H.264"
        case "apch", "apcn", "apcs", "apco", "ap4h": return "ProRes"
        default: return raw.uppercased()
        }
    }
}
