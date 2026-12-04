import Foundation
import AVFoundation
import CoreMedia
import VideoToolbox

enum VideoCompressionError: LocalizedError {
    case noVideoTrack
    case failedToCreateComposition
    case cannotStartReading(String)
    case cannotStartWriting(String)
    case encodingFailed(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .noVideoTrack:
            return "源视频不包含可用的视频轨道"
        case .failedToCreateComposition:
            return "无法构建视频处理管线"
        case .cannotStartReading(let detail):
            return "读取源视频失败: \(detail)"
        case .cannotStartWriting(let detail):
            return "初始化视频编码器失败: \(detail)"
        case .encodingFailed(let detail):
            return "视频压缩失败: \(detail)"
        case .cancelled:
            return "已取消压缩任务"
        }
    }
}

enum VideoCompressor {
    static func compress(
        sourceURL: URL,
        outputDirectory: URL,
        settings: VideoCompressionSettings,
        progressHandler: @escaping @Sendable (Double, String) -> Void
    ) async throws -> URL {
        try Task.checkCancellation()
        progressHandler(0.02, "正在分析视频轨道…")

        let asset = AVURLAsset(url: sourceURL)
        let sourceDurationTime = try await asset.load(.duration)
        let totalSourceSeconds = max(0.1, CMTimeGetSeconds(sourceDurationTime))

        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let sourceVideoTrack = videoTracks.first else {
            throw VideoCompressionError.noVideoTrack
        }

        let naturalSize = try await sourceVideoTrack.load(.naturalSize)
        let preferredTransform = try await sourceVideoTrack.load(.preferredTransform)
        let nominalFPS = Double(try await sourceVideoTrack.load(.nominalFrameRate))
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let sourceAudioTrack = audioTracks.first

        // Compute trim window
        let startSec = max(0.0, min(settings.trimStartSeconds ?? 0.0, totalSourceSeconds - 0.1))
        let endSec = max(startSec + 0.1, min(settings.trimEndSeconds ?? totalSourceSeconds, totalSourceSeconds))
        let effectiveDuration = endSec - startSec
        let timeRange = CMTimeRange(
            start: CMTime(seconds: startSec, preferredTimescale: 600),
            duration: CMTime(seconds: effectiveDuration, preferredTimescale: 600)
        )

        // Build composition so timestamps start cleanly at .zero and A/V stay synced
        let composition = AVMutableComposition()
        guard let compVideoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw VideoCompressionError.failedToCreateComposition
        }
        try compVideoTrack.insertTimeRange(timeRange, of: sourceVideoTrack, at: .zero)
        compVideoTrack.preferredTransform = preferredTransform

        var compAudioTrack: AVMutableCompositionTrack?
        if settings.audioEnabled, let sourceAudioTrack {
            if let track = composition.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ) {
                try? track.insertTimeRange(timeRange, of: sourceAudioTrack, at: .zero)
                compAudioTrack = track
            }
        }

        // Compute upright display size and target scaled size (even dimensions)
        let rawRect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let uprightSize = CGSize(width: abs(rawRect.width), height: abs(rawRect.height))
        let targetSize = settings.resolutionCap.targetSize(forDisplaySize: uprightSize)
        let outputFPS = settings.frameRate.resolvedFPS(sourceFPS: nominalFPS > 0 ? nominalFPS : 30.0)

        // Bake preferredTransform + scale into AVMutableVideoComposition
        let originFix = CGAffineTransform(translationX: -rawRect.origin.x, y: -rawRect.origin.y)
        let uprightTransform = preferredTransform.concatenating(originFix)
        let scaleX = targetSize.width / max(1.0, uprightSize.width)
        let scaleY = targetSize.height / max(1.0, uprightSize.height)
        let finalTransform = uprightTransform.concatenating(CGAffineTransform(scaleX: scaleX, y: scaleY))

        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = targetSize
        let fpsTimescale = max(1, Int32(outputFPS.rounded()))
        videoComposition.frameDuration = CMTime(value: 1, timescale: fpsTimescale)

        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(
            start: .zero,
            duration: CMTime(seconds: effectiveDuration, preferredTimescale: 600)
        )
        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: compVideoTrack)
        layerInstruction.setTransform(finalTransform, at: .zero)
        instruction.layerInstructions = [layerInstruction]
        videoComposition.instructions = [instruction]

        let outputURL = FileStaging.uniqueOutputURL(
            in: outputDirectory,
            baseName: sourceURL.deletingPathExtension().lastPathComponent,
            fileExtension: settings.container.fileExtension
        )

        let targetVideoBitrate = settings.resolvedVideoBitrate(
            effectiveDuration: effectiveDuration,
            outputSize: targetSize,
            outputFPS: outputFPS,
            hasAudioTrack: compAudioTrack != nil
        )

        let sourceMetadataItems: [AVMetadataItem]
        if settings.stripMetadata {
            sourceMetadataItems = []
        } else {
            sourceMetadataItems = (try? await asset.load(.metadata)) ?? []
        }

        let session = try VideoTranscodeSession(
            composition: composition,
            videoComposition: videoComposition,
            compVideoTrack: compVideoTrack,
            compAudioTrack: compAudioTrack,
            outputURL: outputURL,
            settings: settings,
            targetSize: targetSize,
            outputFPS: outputFPS,
            targetVideoBitrate: targetVideoBitrate,
            effectiveDuration: effectiveDuration,
            metadataItems: sourceMetadataItems,
            progressHandler: progressHandler
        )

        return try await withTaskCancellationHandler {
            try await session.run()
        } onCancel: {
            session.cancel()
        }
    }
}

private final class VideoTranscodeSession: @unchecked Sendable {
    private let reader: AVAssetReader
    private let writer: AVAssetWriter
    private let videoOutput: AVAssetReaderVideoCompositionOutput
    private let videoInput: AVAssetWriterInput
    private let audioOutput: AVAssetReaderTrackOutput?
    private let audioInput: AVAssetWriterInput?
    private let outputURL: URL
    private let effectiveDuration: Double
    private let progressHandler: @Sendable (Double, String) -> Void

    private let lock = NSLock()
    private var cancelled = false
    private var finished = false

    init(
        composition: AVMutableComposition,
        videoComposition: AVMutableVideoComposition,
        compVideoTrack: AVMutableCompositionTrack,
        compAudioTrack: AVMutableCompositionTrack?,
        outputURL: URL,
        settings: VideoCompressionSettings,
        targetSize: CGSize,
        outputFPS: Double,
        targetVideoBitrate: Int,
        effectiveDuration: Double,
        metadataItems: [AVMetadataItem],
        progressHandler: @escaping @Sendable (Double, String) -> Void
    ) throws {
        self.outputURL = outputURL
        self.effectiveDuration = max(0.1, effectiveDuration)
        self.progressHandler = progressHandler

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        self.reader = try AVAssetReader(asset: composition)
        self.writer = try AVAssetWriter(outputURL: outputURL, fileType: settings.container.avFileType)
        self.writer.shouldOptimizeForNetworkUse = settings.optimizeForNetworkUse
        if !metadataItems.isEmpty {
            self.writer.metadata = metadataItems
        }

        let pixelFormat: OSType = (settings.codec == .hevc10Bit)
            ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
            : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange

        let readerVideoSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: pixelFormat
        ]
        self.videoOutput = AVAssetReaderVideoCompositionOutput(
            videoTracks: [compVideoTrack],
            videoSettings: readerVideoSettings
        )
        self.videoOutput.videoComposition = videoComposition
        self.videoOutput.alwaysCopiesSampleData = false

        guard self.reader.canAdd(self.videoOutput) else {
            throw VideoCompressionError.cannotStartReading("无法添加视频解码输出")
        }
        self.reader.add(self.videoOutput)

        var compressionProps: [String: Any] = [
            AVVideoAverageBitRateKey: targetVideoBitrate,
            AVVideoAllowFrameReorderingKey: settings.allowBFrames
        ]

        switch settings.codec {
        case .h264:
            compressionProps[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
        case .hevc:
            compressionProps[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main_AutoLevel as String
        case .hevc10Bit:
            compressionProps[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String
        }

        if settings.keyframeIntervalSeconds > 0 {
            let keyframeInterval = max(1, Int((outputFPS * Double(settings.keyframeIntervalSeconds)).rounded()))
            compressionProps[AVVideoMaxKeyFrameIntervalKey] = keyframeInterval
        }

        let videoWriterSettings: [String: Any] = [
            AVVideoCodecKey: settings.codec.avCodecType,
            AVVideoWidthKey: Int(targetSize.width),
            AVVideoHeightKey: Int(targetSize.height),
            AVVideoCompressionPropertiesKey: compressionProps
        ]

        self.videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoWriterSettings)
        self.videoInput.expectsMediaDataInRealTime = false
        self.videoInput.transform = .identity

        guard self.writer.canAdd(self.videoInput) else {
            throw VideoCompressionError.cannotStartWriting("不支持当前的视频编码参数")
        }
        self.writer.add(self.videoInput)

        if let compAudioTrack {
            let readerAudioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM
            ]
            let aOutput = AVAssetReaderTrackOutput(track: compAudioTrack, outputSettings: readerAudioSettings)
            aOutput.alwaysCopiesSampleData = false

            let writerAudioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVEncoderBitRateKey: settings.audioBitrate.rawValue * 1000,
                AVNumberOfChannelsKey: settings.audioChannels.channelCount,
                AVSampleRateKey: settings.audioSampleRate
            ]
            let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: writerAudioSettings)
            aInput.expectsMediaDataInRealTime = false

            if self.reader.canAdd(aOutput) && self.writer.canAdd(aInput) {
                self.reader.add(aOutput)
                self.writer.add(aInput)
                self.audioOutput = aOutput
                self.audioInput = aInput
            } else {
                self.audioOutput = nil
                self.audioInput = nil
            }
        } else {
            self.audioOutput = nil
            self.audioInput = nil
        }
    }

    func cancel() {
        lock.lock()
        let alreadyFinished = finished
        cancelled = true
        lock.unlock()

        guard !alreadyFinished else { return }
        reader.cancelReading()
        writer.cancelWriting()
        try? FileManager.default.removeItem(at: outputURL)
    }

    private func isCancelled() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func run() async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            guard reader.startReading() else {
                let message = reader.error?.localizedDescription ?? "Unknown reader error"
                continuation.resume(throwing: VideoCompressionError.cannotStartReading(message))
                return
            }

            guard writer.startWriting() else {
                let message = writer.error?.localizedDescription ?? "Unknown writer error"
                reader.cancelReading()
                continuation.resume(throwing: VideoCompressionError.cannotStartWriting(message))
                return
            }

            writer.startSession(atSourceTime: .zero)
            progressHandler(0.05, "正在硬件加速编码…")

            let group = DispatchGroup()
            let videoQueue = DispatchQueue(label: "com.starryskyehk.compressionstudio.video")
            let audioQueue = DispatchQueue(label: "com.starryskyehk.compressionstudio.audio")

            group.enter()
            videoInput.requestMediaDataWhenReady(on: videoQueue) { [weak self] in
                guard let self else { return }
                while self.videoInput.isReadyForMoreMediaData {
                    if self.isCancelled() {
                        self.videoInput.markAsFinished()
                        group.leave()
                        return
                    }
                    if let sampleBuffer = self.videoOutput.copyNextSampleBuffer() {
                        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                        let seconds = CMTimeGetSeconds(pts)
                        if seconds.isFinite {
                            let ratio = min(0.96, max(0.05, seconds / self.effectiveDuration))
                            self.progressHandler(ratio, "正在硬件加速编码…")
                        }
                        if !self.videoInput.append(sampleBuffer) {
                            self.videoInput.markAsFinished()
                            group.leave()
                            return
                        }
                    } else {
                        self.videoInput.markAsFinished()
                        group.leave()
                        return
                    }
                }
            }

            if let audioOutput, let audioInput {
                group.enter()
                audioInput.requestMediaDataWhenReady(on: audioQueue) { [weak self] in
                    guard let self else { return }
                    while audioInput.isReadyForMoreMediaData {
                        if self.isCancelled() {
                            audioInput.markAsFinished()
                            group.leave()
                            return
                        }
                        if let sampleBuffer = audioOutput.copyNextSampleBuffer() {
                            if !audioInput.append(sampleBuffer) {
                                audioInput.markAsFinished()
                                group.leave()
                                return
                            }
                        } else {
                            audioInput.markAsFinished()
                            group.leave()
                            return
                        }
                    }
                }
            }

            group.notify(queue: DispatchQueue.global(qos: .userInitiated)) { [weak self] in
                guard let self else { return }
                if self.isCancelled() {
                    self.reader.cancelReading()
                    self.writer.cancelWriting()
                    try? FileManager.default.removeItem(at: self.outputURL)
                    self.markFinished()
                    continuation.resume(throwing: VideoCompressionError.cancelled)
                    return
                }

                if self.reader.status == .failed {
                    let msg = self.reader.error?.localizedDescription ?? "读取中断"
                    self.writer.cancelWriting()
                    try? FileManager.default.removeItem(at: self.outputURL)
                    self.markFinished()
                    continuation.resume(throwing: VideoCompressionError.encodingFailed(msg))
                    return
                }

                self.progressHandler(0.98, "正在封装视频容器…")
                self.writer.finishWriting {
                    self.markFinished()
                    if self.writer.status == .completed {
                        self.progressHandler(1.0, "完成")
                        continuation.resume(returning: self.outputURL)
                    } else {
                        let msg = self.writer.error?.localizedDescription ?? "封装写入失败"
                        try? FileManager.default.removeItem(at: self.outputURL)
                        continuation.resume(throwing: VideoCompressionError.encodingFailed(msg))
                    }
                }
            }
        }
    }

    private func markFinished() {
        lock.lock()
        finished = true
        lock.unlock()
    }
}
