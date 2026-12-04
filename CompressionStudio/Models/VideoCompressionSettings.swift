import Foundation
import AVFoundation
import CoreGraphics

enum VideoContainer: String, CaseIterable, Codable, Identifiable, Sendable {
    case mp4
    case mov
    case m4v

    var id: String { rawValue }

    var displayName: String {
        rawValue.uppercased()
    }

    var fileExtension: String { rawValue }

    var avFileType: AVFileType {
        switch self {
        case .mp4: return .mp4
        case .mov: return .mov
        case .m4v: return .m4v
        }
    }
}

enum VideoCodecOption: String, CaseIterable, Codable, Identifiable, Sendable {
    case hevc
    case h264
    case hevc10Bit

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .hevc: return "H.265 / HEVC"
        case .h264: return "H.264 / AVC"
        case .hevc10Bit: return "HEVC 10-bit"
        }
    }

    var shortName: String {
        switch self {
        case .hevc: return "HEVC"
        case .h264: return "H.264"
        case .hevc10Bit: return "HEVC 10bit"
        }
    }

    var avCodecType: AVVideoCodecType {
        switch self {
        case .hevc, .hevc10Bit: return .hevc
        case .h264: return .h264
        }
    }

    /// Relative bitrate efficiency factor compared to H.264 baseline.
    var efficiencyFactor: Double {
        switch self {
        case .hevc: return 0.62
        case .hevc10Bit: return 0.68
        case .h264: return 1.0
        }
    }
}

enum ResolutionCap: String, CaseIterable, Codable, Identifiable, Sendable {
    case original
    case uhd4K
    case fhd1080
    case hd720
    case sd480
    case sd360

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .original: return "原始尺寸"
        case .uhd4K: return "4K (2160p)"
        case .fhd1080: return "1080p"
        case .hd720: return "720p"
        case .sd480: return "480p"
        case .sd360: return "360p"
        }
    }

    var maxShortEdge: CGFloat? {
        switch self {
        case .original: return nil
        case .uhd4K: return 2160
        case .fhd1080: return 1080
        case .hd720: return 720
        case .sd480: return 480
        case .sd360: return 360
        }
    }

    /// Preserves aspect ratio, never upscales, and rounds both dimensions to even integers >= 2.
    func targetSize(forDisplaySize size: CGSize) -> CGSize {
        let safeW = max(2, size.width)
        let safeH = max(2, size.height)
        guard let cap = maxShortEdge else {
            return FormattingHelpers.evenSize(CGSize(width: safeW, height: safeH))
        }
        let shortEdge = min(safeW, safeH)
        guard shortEdge > cap else {
            return FormattingHelpers.evenSize(CGSize(width: safeW, height: safeH))
        }
        let scale = cap / shortEdge
        let scaledW = safeW * scale
        let scaledH = safeH * scale
        return FormattingHelpers.evenSize(CGSize(width: scaledW, height: scaledH))
    }
}

enum FrameRateOption: String, CaseIterable, Codable, Identifiable, Sendable {
    case original
    case fps60
    case fps30
    case fps24
    case fps15

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .original: return "保持原帧率"
        case .fps60: return "60 fps"
        case .fps30: return "30 fps"
        case .fps24: return "24 fps"
        case .fps15: return "15 fps"
        }
    }

    var numericValue: Double? {
        switch self {
        case .original: return nil
        case .fps60: return 60
        case .fps30: return 30
        case .fps24: return 24
        case .fps15: return 15
        }
    }

    func resolvedFPS(sourceFPS: Double) -> Double {
        let safeSource = max(1.0, sourceFPS)
        guard let cap = numericValue else { return safeSource }
        return min(safeSource, cap)
    }
}

enum RateControlMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case quality
    case bitrate
    case targetSize

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .quality: return "画质优先"
        case .bitrate: return "固定码率"
        case .targetSize: return "目标体积"
        }
    }
}

enum AudioBitrateOption: Int, CaseIterable, Codable, Identifiable, Sendable {
    case kbps64 = 64
    case kbps96 = 96
    case kbps128 = 128
    case kbps192 = 192
    case kbps256 = 256
    case kbps320 = 320

    var id: Int { rawValue }

    var displayName: String {
        "\(rawValue) kbps"
    }
}

enum AudioChannelMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case stereo
    case mono

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .stereo: return "立体声 (2.0)"
        case .mono: return "单声道 (1.0)"
        }
    }

    var channelCount: Int {
        switch self {
        case .stereo: return 2
        case .mono: return 1
        }
    }
}

enum VideoPreset: String, CaseIterable, Identifiable, Sendable {
    case fast1080p
    case social720p
    case hq1080p60
    case archive4K
    case chatCompact
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fast1080p: return "极速分享 1080p"
        case .social720p: return "社交小体积 720p"
        case .hq1080p60: return "画质优先 1080p60"
        case .archive4K: return "4K 归档"
        case .chatCompact: return "聊天发送 20MB"
        case .custom: return "自定义"
        }
    }

    var subtitle: String {
        switch self {
        case .fast1080p: return "HEVC · 1080p · 30fps"
        case .social720p: return "HEVC · 720p · 省流"
        case .hq1080p60: return "HEVC · 1080p · 60fps"
        case .archive4K: return "10-bit HEVC · 4K"
        case .chatCompact: return "H.264 · 目标 20MB"
        case .custom: return "自由调校所有参数"
        }
    }

    var systemImage: String {
        switch self {
        case .fast1080p: return "bolt.circle.fill"
        case .social720p: return "paperplane.circle.fill"
        case .hq1080p60: return "sparkles.tv.fill"
        case .archive4K: return "archivebox.circle.fill"
        case .chatCompact: return "message.circle.fill"
        case .custom: return "slider.horizontal.3"
        }
    }

    func makeSettings() -> VideoCompressionSettings {
        switch self {
        case .fast1080p:
            return VideoCompressionSettings(
                preset: .fast1080p,
                container: .mp4,
                optimizeForNetworkUse: true,
                codec: .hevc,
                resolutionCap: .fhd1080,
                frameRate: .fps30,
                rateControlMode: .quality,
                quality: 0.65,
                bitrateMbps: 5.0,
                targetSizeMB: 25,
                keyframeIntervalSeconds: 2,
                allowBFrames: true,
                audioEnabled: true,
                audioBitrate: .kbps128,
                audioChannels: .stereo,
                audioSampleRate: 48000,
                stripMetadata: false
            )
        case .social720p:
            return VideoCompressionSettings(
                preset: .social720p,
                container: .mp4,
                optimizeForNetworkUse: true,
                codec: .hevc,
                resolutionCap: .hd720,
                frameRate: .fps30,
                rateControlMode: .quality,
                quality: 0.55,
                bitrateMbps: 2.5,
                targetSizeMB: 15,
                keyframeIntervalSeconds: 2,
                allowBFrames: true,
                audioEnabled: true,
                audioBitrate: .kbps96,
                audioChannels: .stereo,
                audioSampleRate: 44100,
                stripMetadata: true
            )
        case .hq1080p60:
            return VideoCompressionSettings(
                preset: .hq1080p60,
                container: .mp4,
                optimizeForNetworkUse: true,
                codec: .hevc,
                resolutionCap: .fhd1080,
                frameRate: .fps60,
                rateControlMode: .quality,
                quality: 0.80,
                bitrateMbps: 10.0,
                targetSizeMB: 80,
                keyframeIntervalSeconds: 2,
                allowBFrames: true,
                audioEnabled: true,
                audioBitrate: .kbps192,
                audioChannels: .stereo,
                audioSampleRate: 48000,
                stripMetadata: false
            )
        case .archive4K:
            return VideoCompressionSettings(
                preset: .archive4K,
                container: .mov,
                optimizeForNetworkUse: true,
                codec: .hevc10Bit,
                resolutionCap: .uhd4K,
                frameRate: .original,
                rateControlMode: .quality,
                quality: 0.85,
                bitrateMbps: 20.0,
                targetSizeMB: 200,
                keyframeIntervalSeconds: 2,
                allowBFrames: true,
                audioEnabled: true,
                audioBitrate: .kbps256,
                audioChannels: .stereo,
                audioSampleRate: 48000,
                stripMetadata: false
            )
        case .chatCompact:
            return VideoCompressionSettings(
                preset: .chatCompact,
                container: .mp4,
                optimizeForNetworkUse: true,
                codec: .h264,
                resolutionCap: .hd720,
                frameRate: .fps30,
                rateControlMode: .targetSize,
                quality: 0.55,
                bitrateMbps: 2.0,
                targetSizeMB: 20,
                keyframeIntervalSeconds: 2,
                allowBFrames: true,
                audioEnabled: true,
                audioBitrate: .kbps96,
                audioChannels: .stereo,
                audioSampleRate: 44100,
                stripMetadata: true
            )
        case .custom:
            var s = VideoPreset.fast1080p.makeSettings()
            s.presetName = VideoPreset.custom.rawValue
            return s
        }
    }
}

struct VideoCompressionSettings: Codable, Equatable, Sendable {
    var presetName: String
    var container: VideoContainer
    var optimizeForNetworkUse: Bool
    var codec: VideoCodecOption
    var resolutionCap: ResolutionCap
    var frameRate: FrameRateOption
    var rateControlMode: RateControlMode
    var quality: Double
    var bitrateMbps: Double
    var targetSizeMB: Double
    var keyframeIntervalSeconds: Int
    var allowBFrames: Bool
    var audioEnabled: Bool
    var audioBitrate: AudioBitrateOption
    var audioChannels: AudioChannelMode
    var audioSampleRate: Int
    var stripMetadata: Bool
    var trimStartSeconds: Double?
    var trimEndSeconds: Double?

    init(
        preset: VideoPreset = .fast1080p,
        container: VideoContainer = .mp4,
        optimizeForNetworkUse: Bool = true,
        codec: VideoCodecOption = .hevc,
        resolutionCap: ResolutionCap = .fhd1080,
        frameRate: FrameRateOption = .fps30,
        rateControlMode: RateControlMode = .quality,
        quality: Double = 0.65,
        bitrateMbps: Double = 5.0,
        targetSizeMB: Double = 25.0,
        keyframeIntervalSeconds: Int = 2,
        allowBFrames: Bool = true,
        audioEnabled: Bool = true,
        audioBitrate: AudioBitrateOption = .kbps128,
        audioChannels: AudioChannelMode = .stereo,
        audioSampleRate: Int = 48000,
        stripMetadata: Bool = false,
        trimStartSeconds: Double? = nil,
        trimEndSeconds: Double? = nil
    ) {
        self.presetName = preset.rawValue
        self.container = container
        self.optimizeForNetworkUse = optimizeForNetworkUse
        self.codec = codec
        self.resolutionCap = resolutionCap
        self.frameRate = frameRate
        self.rateControlMode = rateControlMode
        self.quality = quality
        self.bitrateMbps = bitrateMbps
        self.targetSizeMB = targetSizeMB
        self.keyframeIntervalSeconds = keyframeIntervalSeconds
        self.allowBFrames = allowBFrames
        self.audioEnabled = audioEnabled
        self.audioBitrate = audioBitrate
        self.audioChannels = audioChannels
        self.audioSampleRate = audioSampleRate
        self.stripMetadata = stripMetadata
        self.trimStartSeconds = trimStartSeconds
        self.trimEndSeconds = trimEndSeconds
    }

    var preset: VideoPreset {
        get { VideoPreset(rawValue: presetName) ?? .custom }
        set { presetName = newValue.rawValue }
    }

    func effectiveDuration(sourceDuration: Double) -> Double {
        let safeDuration = max(0.1, sourceDuration)
        let start = max(0.0, min(trimStartSeconds ?? 0.0, safeDuration - 0.1))
        let end = max(start + 0.1, min(trimEndSeconds ?? safeDuration, safeDuration))
        return end - start
    }

    func resolvedVideoBitrate(
        effectiveDuration: Double,
        outputSize: CGSize,
        outputFPS: Double,
        hasAudioTrack: Bool
    ) -> Int {
        switch rateControlMode {
        case .bitrate:
            return max(200_000, Int((bitrateMbps * 1_000_000.0).rounded()))

        case .targetSize:
            let duration = max(0.5, effectiveDuration)
            // Reserve 4% for container overhead
            let totalBits = targetSizeMB * 8.0 * 1_000_000.0 * 0.96
            let audioBitsPerSec = (audioEnabled && hasAudioTrack) ? Double(audioBitrate.rawValue * 1000) : 0.0
            let availableVideoBits = max(duration * 200_000.0, totalBits - audioBitsPerSec * duration)
            let bps = Int((availableVideoBits / duration).rounded())
            return min(max(200_000, bps), 80_000_000)

        case .quality:
            // Perceptual bits-per-pixel model scaled by resolution, fps, codec efficiency, and quality slider
            let pixels = max(1.0, Double(outputSize.width * outputSize.height))
            let fpsFactor = pow(max(12.0, outputFPS) / 30.0, 0.72)
            let qualityCurve = 0.28 + pow(min(max(quality, 0.1), 1.0), 1.45) * 1.42
            // Baseline ~0.075 bits per pixel at 30fps for H.264 medium quality
            let baseBPP = 0.078
            let rawBitrate = pixels * max(12.0, outputFPS) * baseBPP * (fpsFactor / (max(12.0, outputFPS) / 30.0)) * qualityCurve * codec.efficiencyFactor
            let clamped = min(max(250_000, Int(rawBitrate.rounded())), 55_000_000)
            return clamped
        }
    }

    func estimatedOutputBytes(for metadata: VideoMetadata) -> Int64 {
        let duration = effectiveDuration(sourceDuration: metadata.duration)
        let outSize = resolutionCap.targetSize(forDisplaySize: metadata.displaySize)
        let outFPS = frameRate.resolvedFPS(sourceFPS: metadata.frameRate)
        let videoBps = resolvedVideoBitrate(
            effectiveDuration: duration,
            outputSize: outSize,
            outputFPS: outFPS,
            hasAudioTrack: metadata.hasAudio
        )
        let audioBps = (audioEnabled && metadata.hasAudio) ? audioBitrate.rawValue * 1000 : 0
        let totalBits = Double(videoBps + audioBps) * duration
        let withMuxOverhead = totalBits / 8.0 * 1.02
        return max(1024, Int64(withMuxOverhead.rounded()))
    }

    var shortSummary: String {
        let res = resolutionCap.displayName
        let fps = frameRate == .original ? "原帧率" : frameRate.displayName
        return "\(codec.shortName) · \(res) · \(fps) · \(container.displayName)"
    }
}
