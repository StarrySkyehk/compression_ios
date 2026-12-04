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
    let initialSaveStatus: String?

    @Environment(\.dismiss) private var dismiss
    @State private var selectedOutcomeID: UUID?
    @State private var selectedIDs: Set<UUID>
    @State private var saveStatusMessage: String?
    @State private var isSavingAll = false
    @State private var shareBatch: ShareableBatch?

    init(outcomes: [ImageCompressionOutcome], initialSaveStatus: String? = nil) {
        self.outcomes = outcomes
        self.initialSaveStatus = initialSaveStatus
        self._selectedIDs = State(initialValue: Set(outcomes.map(\.id)))
        self._saveStatusMessage = State(initialValue: initialSaveStatus)
    }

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

    private var allSelected: Bool {
        !outcomes.isEmpty && selectedIDs.count == outcomes.count
    }

    private var selectedURLs: [URL] {
        outcomes.filter { selectedIDs.contains($0.id) }.map(\.compressedURL)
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
                            Task { await saveSelectedToPhotos() }
                        } label: {
                            Label(
                                isSavingAll ? "保存中…" : "批量导出到相册 (\(selectedIDs.count) 张)",
                                systemImage: "square.and.arrow.down.on.square.fill"
                            )
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.cyan)
                        .disabled(selectedIDs.isEmpty || isSavingAll)

                        Button {
                            let urls = selectedURLs
                            if !urls.isEmpty {
                                shareBatch = ShareableBatch(urls: urls)
                            }
                        } label: {
                            Label("批量分享", systemImage: "square.and.arrow.up")
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.bordered)
                        .disabled(selectedIDs.isEmpty)
                    }

                    GlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("输出明细 (勾选导出 / 点击对比)")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button(allSelected ? "取消全选" : "全选") {
                                    if allSelected {
                                        selectedIDs.removeAll()
                                    } else {
                                        selectedIDs = Set(outcomes.map(\.id))
                                    }
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.cyan)
                            }

                            ForEach(outcomes) { item in
                                HStack(spacing: 10) {
                                    Button {
                                        if selectedIDs.contains(item.id) {
                                            selectedIDs.remove(item.id)
                                        } else {
                                            selectedIDs.insert(item.id)
                                        }
                                    } label: {
                                        Image(systemName: selectedIDs.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                            .font(.title3)
                                            .foregroundStyle(selectedIDs.contains(item.id) ? .cyan : .secondary)
                                    }
                                    .buttonStyle(.plain)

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
                                                Image(systemName: "eye.circle.fill")
                                                    .foregroundStyle(.cyan)
                                            }
                                        }
                                        .padding(.vertical, 6)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }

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
            .sheet(item: $shareBatch) { batch in
                ActivityShareSheet(activityItems: batch.urls)
            }
        }
    }

    private func saveSelectedToPhotos() async {
        let urls = selectedURLs
        guard !urls.isEmpty else { return }
        isSavingAll = true
        defer { isSavingAll = false }
        do {
            let savedCount = try await PhotoLibrarySaver.saveImages(at: urls)
            saveStatusMessage = "已批量导出 \(savedCount) 张图片到系统相册"
        } catch {
            saveStatusMessage = error.localizedDescription
        }
    }
}
