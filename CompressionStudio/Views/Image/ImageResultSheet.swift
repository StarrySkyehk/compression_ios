import SwiftUI

struct ImageCompressionOutcome: Identifiable, Sendable {
    let id = UUID()
    let sourceName: String
    let originalURL: URL
    let originalBytes: Int64
    let compressedURL: URL
    let compressedBytes: Int64
}

struct ImageResultSheet: View {
    let outcomes: [ImageCompressionOutcome]

    @Environment(\.dismiss) private var dismiss
    @State private var selectedOutcomeID: UUID?
    @State private var saveStatusMessage: String?
    @State private var isSavingAll = false
    @State private var shareItem: ShareableURL?

    private var activeOutcome: ImageCompressionOutcome? {
        if let selectedOutcomeID {
            return outcomes.first { $0.id == selectedOutcomeID } ?? outcomes.first
        }
        return outcomes.first
    }

    private var totalOriginal: Int64 {
        outcomes.reduce(0) { $0 + $1.originalBytes }
    }

    private var totalCompressed: Int64 {
        outcomes.reduce(0) { $0 + $1.compressedBytes }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    GlassCard {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("批量压缩完成 (\(outcomes.count) 张)")
                                    .font(.headline)
                                Text("\(FormattingHelpers.formatBytes(totalOriginal)) → \(FormattingHelpers.formatBytes(totalCompressed))")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(FormattingHelpers.savingsSummary(original: totalOriginal, compressed: totalCompressed))
                                .font(.subheadline.bold())
                                .foregroundStyle(.green)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.green.opacity(0.16), in: Capsule())
                        }
                    }

                    if let active = activeOutcome {
                        BeforeAfterSliderView(
                            originalURL: active.originalURL,
                            compressedURL: active.compressedURL,
                            originalBytes: active.originalBytes,
                            compressedBytes: active.compressedBytes
                        )
                        .frame(height: 300)
                    }

                    if let saveStatusMessage {
                        Text(saveStatusMessage)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.green.opacity(0.14), in: Capsule())
                    }

                    HStack(spacing: 12) {
                        Button {
                            Task { await saveAllToPhotos() }
                        } label: {
                            Label(isSavingAll ? "保存中…" : "全部保存到相册", systemImage: "square.and.arrow.down.on.square.fill")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.cyan)
                        .disabled(isSavingAll)

                        if let active = activeOutcome {
                            Button {
                                shareItem = ShareableURL(url: active.compressedURL)
                            } label: {
                                Label("分享当前", systemImage: "square.and.arrow.up")
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    GlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("输出明细 (点击切换对比)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)

                            ForEach(outcomes) { item in
                                Button {
                                    selectedOutcomeID = item.id
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.sourceName)
                                                .font(.subheadline.weight(.medium))
                                                .lineLimit(1)
                                            Text("\(FormattingHelpers.formatBytes(item.originalBytes)) → \(FormattingHelpers.formatBytes(item.compressedBytes))")
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text(FormattingHelpers.savingsSummary(original: item.originalBytes, compressed: item.compressedBytes))
                                            .font(.caption.bold())
                                            .foregroundStyle(.green)
                                        if activeOutcome?.id == item.id {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(.cyan)
                                        }
                                    }
                                    .padding(.vertical, 6)
                                }
                                .buttonStyle(.plain)

                                if item.id != outcomes.last?.id {
                                    Divider()
                                }
                            }
                        }
                    }
                }
                .padding()
            }
            .background(AmbientGlassBackground())
            .navigationTitle("图片压缩结果")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $shareItem) { item in
                ActivityShareSheet(activityItems: [item.url])
            }
        }
    }

    private func saveAllToPhotos() async {
        isSavingAll = true
        defer { isSavingAll = false }
        var savedCount = 0
        for item in outcomes {
            do {
                try await PhotoLibrarySaver.saveImage(at: item.compressedURL)
                savedCount += 1
            } catch {
                saveStatusMessage = error.localizedDescription
                return
            }
        }
        saveStatusMessage = "已保存 \(savedCount) 张图片到系统相册"
    }
}
