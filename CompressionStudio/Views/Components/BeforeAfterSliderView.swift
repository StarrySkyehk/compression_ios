import SwiftUI
import UIKit
import ImageIO

struct BeforeAfterSliderView: View {
    let originalURL: URL
    let compressedURL: URL
    let originalBytes: Int64
    let compressedBytes: Int64

    @State private var splitRatio: CGFloat = 0.5
    @State private var originalImage: UIImage?
    @State private var compressedImage: UIImage?

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let height = max(1, geo.size.height)
            let splitX = width * splitRatio

            ZStack {
                Color.black.opacity(0.9)

                if let compressedImage {
                    Image(uiImage: compressedImage)
                        .resizable()
                        .scaledToFit()
                        .frame(width: width, height: height)
                }

                if let originalImage {
                    Image(uiImage: originalImage)
                        .resizable()
                        .scaledToFit()
                        .frame(width: width, height: height)
                        .mask(
                            HStack(spacing: 0) {
                                Rectangle()
                                    .frame(width: splitX)
                                Spacer(minLength: 0)
                            }
                        )
                }

                // Divider line & knob
                Path { path in
                    path.move(to: CGPoint(x: splitX, y: 0))
                    path.addLine(to: CGPoint(x: splitX, y: height))
                }
                .stroke(Color.white.opacity(0.9), lineWidth: 2)

                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 36, height: 36)
                    .overlay(
                        Image(systemName: "arrow.left.and.right")
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                    )
                    .glassEffect(.regular.interactive(), in: .circle)
                    .position(x: splitX, y: height / 2)

                // Corner labels
                VStack {
                    HStack {
                        labelPill("原图 · \(FormattingHelpers.formatBytes(originalBytes))", tint: .orange)
                        Spacer()
                        labelPill("压缩后 · \(FormattingHelpers.formatBytes(compressedBytes))", tint: .green)
                    }
                    .padding(12)
                    Spacer()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let clamped = min(max(value.location.x / width, 0.05), 0.95)
                        splitRatio = clamped
                    }
            )
        }
        .task(id: compressedURL) {
            await loadImages()
        }
    }

    private func labelPill(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tint.opacity(0.75), in: Capsule())
    }

    private func loadImages() async {
        async let orig = loadDownsampledImage(url: originalURL)
        async let comp = loadDownsampledImage(url: compressedURL)
        originalImage = await orig
        compressedImage = await comp
    }

    private func loadDownsampledImage(url: URL) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1600
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                return UIImage(contentsOfFile: url.path)
            }
            return UIImage(cgImage: cg)
        }.value
    }
}
