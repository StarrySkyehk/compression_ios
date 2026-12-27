import SwiftUI
import AVKit

struct VideoPreviewSheet: View {
    let sourceName: String
    let originalBytes: Int64
    let compressedURL: URL
    let compressedBytes: Int64
    let summaryDescription: String
    let initialSaveStatus: String?

    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var compressedMeta: VideoMetadata?
    @State private var saveBanner: String?
    @State private var isSaving = false
    @State private var shareItem: ShareableURL?

    init(
        sourceName: String,
        originalBytes: Int64,
        compressedURL: URL,
        compressedBytes: Int64,
        summaryDescription: String,
        initialSaveStatus: String? = nil
    ) {
        self.sourceName = sourceName
        self.originalBytes = originalBytes
        self.compressedURL = compressedURL
        self.compressedBytes = compressedBytes
        self.summaryDescription = summaryDescription
        self.initialSaveStatus = initialSaveStatus
        self._saveBanner = State(initialValue: initialSaveStatus)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let player {
                        VideoPlayer(player: player)
                            .frame(height: 260)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }

                    GlassCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("压缩对比")
                                    .font(.headline)
                                Spacer()
                                Text(FormattingHelpers.savingsSummary(original: originalBytes, compressed: compressedBytes))
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.green)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Color.green.opacity(0.16), in: Capsule())
                            }

                            HStack(spacing: 16) {
                                statColumn(title: "原始大小", value: FormattingHelpers.formatBytes(originalBytes), color: .secondary)
                                Image(systemName: "arrow.right")
                                    .foregroundStyle(.cyan)
                                statColumn(title: "压缩后", value: FormattingHelpers.formatBytes(compressedBytes), color: .cyan)
                                Spacer()
                            }

                            Text(summaryDescription)
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            if let compressedMeta {
                                MediaBadgeRow(badges: [
                                    MediaBadge(text: compressedMeta.resolutionLabel, tint: .blue),
                                    MediaBadge(text: compressedMeta.codecName, tint: .indigo),
                                    MediaBadge(text: String(format: "%.0f fps", compressedMeta.frameRate), tint: .cyan),
                                    MediaBadge(text: FormattingHelpers.formatBitrate(compressedMeta.videoBitrate), tint: .mint)
                                ])
                            }
                        }
                    }

                    if let saveBanner {
                        Text(saveBanner)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.green.opacity(0.14), in: Capsule())
                    }

                    HStack(spacing: 12) {
                        Button {
                            Task { await saveToPhotos() }
                        } label: {
                            Label(isSaving ? "保存中…" : "保存到相册", systemImage: "square.and.arrow.down.fill")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.cyan)
                        .disabled(isSaving)

                        Button {
                            shareItem = ShareableURL(url: compressedURL)
                        } label: {
                            Label("分享 / 导出", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding()
            }
            .background(AmbientGlassBackground())
            .navigationTitle(sourceName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $shareItem) { item in
                ActivityShareSheet(activityItems: [item.url])
            }
            .task {
                player = AVPlayer(url: compressedURL)
                compressedMeta = try? await MediaInspector.inspectVideo(at: compressedURL)
            }
            .onDisappear {
                player?.pause()
                player = nil
            }
        }
    }

    private func statColumn(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.bold().monospacedDigit())
                .foregroundStyle(color)
        }
    }

    private func saveToPhotos() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await PhotoLibrarySaver.saveVideo(at: compressedURL)
            saveBanner = "已保存到系统相册"
        } catch {
            saveBanner = error.localizedDescription
        }
    }
}
