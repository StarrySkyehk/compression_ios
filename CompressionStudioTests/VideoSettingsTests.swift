import XCTest
@testable import CompressionStudio

final class VideoSettingsTests: XCTestCase {
    func testEvenDimensionRounding() {
        XCTAssertEqual(FormattingHelpers.evenDimension(1080), 1080)
        XCTAssertEqual(FormattingHelpers.evenDimension(1081), 1080)
        XCTAssertEqual(FormattingHelpers.evenDimension(1), 2)
        XCTAssertEqual(FormattingHelpers.evenDimension(0), 2)
        XCTAssertEqual(FormattingHelpers.evenDimension(719.6), 720)
        XCTAssertEqual(FormattingHelpers.evenDimension(721.2), 720)
    }

    func testResolutionCapLandscapePortraitAndNoUpscale() {
        let landscape4K = CGSize(width: 3840, height: 2160)
        let downscaled1080 = ResolutionCap.fhd1080.targetSize(forDisplaySize: landscape4K)
        XCTAssertEqual(downscaled1080, CGSize(width: 1920, height: 1080))

        let portrait4K = CGSize(width: 2160, height: 3840)
        let portrait1080 = ResolutionCap.fhd1080.targetSize(forDisplaySize: portrait4K)
        XCTAssertEqual(portrait1080, CGSize(width: 1080, height: 1920))

        // Must never upscale 720p to 1080p
        let small720 = CGSize(width: 1280, height: 720)
        let noUpscale = ResolutionCap.fhd1080.targetSize(forDisplaySize: small720)
        XCTAssertEqual(noUpscale, CGSize(width: 1280, height: 720))

        // Odd aspect ratio still yields even integers
        let oddSource = CGSize(width: 1920, height: 1001)
        let scaled = ResolutionCap.hd720.targetSize(forDisplaySize: oddSource)
        XCTAssertEqual(Int(scaled.width) % 2, 0)
        XCTAssertEqual(Int(scaled.height) % 2, 0)
    }

    func testResolvedBitrateForRateControlModes() {
        var hevcSettings = VideoPreset.fast1080p.makeSettings()
        hevcSettings.codec = .hevc
        hevcSettings.rateControlMode = .quality
        hevcSettings.quality = 0.7

        var h264Settings = hevcSettings
        h264Settings.codec = .h264

        let size = CGSize(width: 1920, height: 1080)
        let hevcRate = hevcSettings.resolvedVideoBitrate(effectiveDuration: 30, outputSize: size, outputFPS: 30, hasAudioTrack: true)
        let h264Rate = h264Settings.resolvedVideoBitrate(effectiveDuration: 30, outputSize: size, outputFPS: 30, hasAudioTrack: true)
        XCTAssertLessThan(hevcRate, h264Rate)

        var fixedSettings = hevcSettings
        fixedSettings.rateControlMode = .bitrate
        fixedSettings.bitrateMbps = 4.5
        XCTAssertEqual(
            fixedSettings.resolvedVideoBitrate(effectiveDuration: 30, outputSize: size, outputFPS: 30, hasAudioTrack: true),
            4_500_000
        )

        var targetSizeSettings = hevcSettings
        targetSizeSettings.rateControlMode = .targetSize
        targetSizeSettings.targetSizeMB = 20
        targetSizeSettings.audioEnabled = true
        targetSizeSettings.audioBitrate = .kbps128
        let targetBps = targetSizeSettings.resolvedVideoBitrate(effectiveDuration: 60, outputSize: size, outputFPS: 30, hasAudioTrack: true)
        // Roughly (20MB * 8 * 0.96 / 60s) - 128kbps ≈ 2.43 Mbps
        XCTAssertGreaterThan(targetBps, 2_000_000)
        XCTAssertLessThan(targetBps, 2_800_000)
    }

    func testAllVideoPresetsProduceValidSettings() {
        let dummyMeta = VideoMetadata(
            url: URL(fileURLWithPath: "/tmp/test.mp4"),
            fileName: "test.mp4",
            fileSize: 100_000_000,
            duration: 60,
            naturalWidth: 3840,
            naturalHeight: 2160,
            displayWidth: 3840,
            displayHeight: 2160,
            frameRate: 60,
            videoBitrate: 45_000_000,
            codecName: "HEVC",
            hasAudio: true,
            audioChannels: 2,
            audioSampleRate: 48000,
            isHDR: false
        )

        for preset in VideoPreset.allCases {
            let settings = preset.makeSettings()
            let est = settings.estimatedOutputBytes(for: dummyMeta)
            XCTAssertGreaterThan(est, 1024)
            XCTAssertFalse(settings.shortSummary.isEmpty)
        }
    }
}
