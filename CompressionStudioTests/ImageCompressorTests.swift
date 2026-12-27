import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import CompressionStudio

final class ImageCompressorTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CompressionStudioTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir, FileManager.default.fileExists(atPath: tempDir.path) {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func createSyntheticJPEG(width: Int, height: Int, includeGPS: Bool, includeEXIF: Bool) throws -> URL {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            XCTFail("Failed to allocate CGContext")
            throw ImageCompressionError.invalidSource
        }

        context.setFillColor(red: 0.15, green: 0.45, blue: 0.85, alpha: 1.0)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(red: 0.95, green: 0.75, blue: 0.25, alpha: 1.0)
        context.fill(CGRect(x: 40, y: 40, width: width / 2, height: height / 2))

        guard let cgImage = context.makeImage() else {
            throw ImageCompressionError.invalidSource
        }

        let sourceURL = tempDir.appendingPathComponent("sample.jpg")
        guard let dest = CGImageDestinationCreateWithURL(
            sourceURL as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw ImageCompressionError.failedToCreateDestination
        }

        var props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.95
        ]
        if includeEXIF {
            props[kCGImagePropertyExifDictionary] = [
                kCGImagePropertyExifUserComment: "CompressionStudioTest"
            ]
        }
        if includeGPS {
            props[kCGImagePropertyGPSDictionary] = [
                kCGImagePropertyGPSLatitude: 22.3193,
                kCGImagePropertyGPSLongitude: 114.1694
            ]
        }

        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return sourceURL
    }

    func testResizeAndFormatCompression() throws {
        let srcURL = try createSyntheticJPEG(width: 1200, height: 800, includeGPS: true, includeEXIF: true)
        let outDir = tempDir.appendingPathComponent("out", isDirectory: true)

        // JPEG maxEdge 600 -> 600x400
        var jpegSettings = ImagePreset.webLight.makeSettings()
        jpegSettings.format = .jpeg
        jpegSettings.resizeMode = .maxEdge
        jpegSettings.maxEdgePixels = 600
        jpegSettings.quality = 0.7
        let jpegOut = try ImageCompressor.compressSynchronously(sourceURL: srcURL, outputDirectory: outDir, settings: jpegSettings)
        let jpegMeta = try MediaInspector.inspectImage(at: jpegOut)
        XCTAssertEqual(jpegMeta.width, 600)
        XCTAssertEqual(jpegMeta.height, 400)
        XCTAssertGreaterThan(jpegMeta.fileSize, 0)

        // PNG lossless
        var pngSettings = ImagePreset.losslessPNG.makeSettings()
        pngSettings.resizeMode = .percentage
        pngSettings.scalePercentage = 0.5
        let pngOut = try ImageCompressor.compressSynchronously(sourceURL: srcURL, outputDirectory: outDir, settings: pngSettings)
        let pngMeta = try MediaInspector.inspectImage(at: pngOut)
        XCTAssertEqual(pngMeta.width, 600)
        XCTAssertEqual(pngMeta.height, 400)

        // HEIC
        let heicSettings = ImagePreset.heicBalanced.makeSettings()
        let heicOut = try ImageCompressor.compressSynchronously(sourceURL: srcURL, outputDirectory: outDir, settings: heicSettings)
        let heicMeta = try MediaInspector.inspectImage(at: heicOut)
        XCTAssertEqual(heicMeta.width, 1200)
        XCTAssertEqual(heicMeta.height, 800)
    }

    func testMetadataStrippingPolicies() throws {
        let srcURL = try createSyntheticJPEG(width: 800, height: 600, includeGPS: true, includeEXIF: true)
        let outDir = tempDir.appendingPathComponent("privacy", isDirectory: true)

        var stripGPSSettings = ImagePreset.universalJPEG.makeSettings()
        stripGPSSettings.metadataPolicy = .stripGPS
        let noGPSOut = try ImageCompressor.compressSynchronously(sourceURL: srcURL, outputDirectory: outDir, settings: stripGPSSettings)
        let noGPSMeta = try MediaInspector.inspectImage(at: noGPSOut)
        XCTAssertFalse(noGPSMeta.hasGPS)
        XCTAssertTrue(noGPSMeta.hasEXIF)
        let noGPSExif = readExifDictionary(at: noGPSOut)
        XCTAssertEqual(noGPSExif[kCGImagePropertyExifUserComment as String] as? String, "CompressionStudioTest")

        var stripAllSettings = ImagePreset.universalJPEG.makeSettings()
        stripAllSettings.metadataPolicy = .stripAll
        let cleanOut = try ImageCompressor.compressSynchronously(sourceURL: srcURL, outputDirectory: outDir, settings: stripAllSettings)
        let cleanMeta = try MediaInspector.inspectImage(at: cleanOut)
        XCTAssertFalse(cleanMeta.hasGPS)
        XCTAssertFalse(cleanMeta.hasEXIF)
        let cleanExif = readExifDictionary(at: cleanOut)
        XCTAssertNil(cleanExif[kCGImagePropertyExifUserComment as String])
    }

    func testPhotoLibrarySaverChunking() {
        XCTAssertTrue(PhotoLibrarySaver.chunked([Int](), size: 20).isEmpty)
        XCTAssertTrue(PhotoLibrarySaver.chunked([1, 2, 3], size: 0).isEmpty)

        let exact = Array(1...40)
        let exactChunks = PhotoLibrarySaver.chunked(exact, size: 20)
        XCTAssertEqual(exactChunks.count, 2)
        XCTAssertEqual(exactChunks.map(\.count), [20, 20])

        let fifty = Array(1...50)
        let chunks = PhotoLibrarySaver.chunked(fifty, size: 20)
        XCTAssertEqual(chunks.count, 3)
        XCTAssertEqual(chunks.map(\.count), [20, 20, 10])
        XCTAssertEqual(chunks.flatMap { $0 }, fifty)
    }

    func testFileStagingClaimAndCopy() throws {
        let srcCopy = tempDir.appendingPathComponent("picked_copy.txt")
        try Data("hello-copy".utf8).write(to: srcCopy)
        let copied = try FileStaging.copyToStaging(from: srcCopy)
        XCTAssertTrue(FileManager.default.fileExists(atPath: srcCopy.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: copied.path))
        XCTAssertEqual(try Data(contentsOf: copied), Data("hello-copy".utf8))
        try? FileManager.default.removeItem(at: copied.deletingLastPathComponent())

        let srcMove = tempDir.appendingPathComponent("picked_move.txt")
        try Data("hello-move".utf8).write(to: srcMove)
        let claimed = try FileStaging.claimPickedFile(from: srcMove)
        XCTAssertTrue(FileManager.default.fileExists(atPath: claimed.path))
        XCTAssertEqual(try Data(contentsOf: claimed), Data("hello-move".utf8))
        try? FileManager.default.removeItem(at: claimed.deletingLastPathComponent())
    }

    private func readExifDictionary(at url: URL) -> [String: Any] {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let exif = props[kCGImagePropertyExifDictionary] as? [String: Any] else {
            return [:]
        }
        return exif
    }
}
