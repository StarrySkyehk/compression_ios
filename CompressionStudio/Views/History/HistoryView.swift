import SwiftUI

struct HistoryView: View {
    @Environment(HistoryStore.self) private var historyStore

    @State private var shareItem: ShareableURL?
    @State private var previewVideoRecord: (HistoryRecord, URL)?
    @State private var toastMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    dashboardCard
                    storageActionsRow

                    if historyStore.records.isEmpty {
                        emptyHistoryCard
                    } else {
                        VStack(spacing: 10) {
                            ForEach(historyStore.records) { record in
                                historyRow(record)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(AmbientGlassBackground())
            .navigationTitle("压缩统计与历史")
            .overlay(alignment: .top) {
                if let toastMessage {
                    Text(toastMessage)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .glassEffect(.regular.tint(.cyan), in: .capsule)
                        .padding(.top, 8)
                }
            }
            .sheet(item: $shareItem) { item in
                ActivityShareSheet(activityItems: [item.url])
            }
            .sheet(isPresented: Binding(
                get: { previewVideoRecord != nil },
                set: { if !$0 { previewVideoRecord = nil } }
            )) {
                if let (record, url) = previewVideoRecord {
                    VideoPreviewSheet(
                        sourceName: record.fileName,
                        originalBytes: record.originalBytes,
                        compressedURL: url,
                        compressedBytes: record.compressedBytes,
                        summaryDescription: record.summaryDescription
                    )
                }
            }
        }
    }

    private var dashboardCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("累计释放存储空间", systemImage: "internaldrive.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.cyan)
                    Spacer()
                    Text("共 \(historyStore.records.count) 次压缩")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                Text(FormattingHelpers.formatBytes(historyStore.totalSavedBytes))
                    .font(.system(size: 36, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.primary)

                HStack(spacing: 20) {
                    metricPill(
                        label: "原始总大小",
                        value: FormattingHelpers.formatBytes(historyStore.totalOriginalBytes)
                    )
                    metricPill(
                        label: "压缩后总计",
                        value: FormattingHelpers.formatBytes(historyStore.totalCompressedBytes)
                    )
                    metricPill(
                        label: "平均压缩率",
                        value: "-\(historyStore.averageSavingsPercent)%"
                    )
                }
            }
        }
    }

    private var storageActionsRow: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    historyStore.clearTempCache()
                    showToast("已清理临时导入缓存")
                } label: {
                    Label("清理临时缓存", systemImage: "trash.slash")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }

                if !historyStore.records.isEmpty {
                    Button(role: .destructive) {
                        historyStore.clearAllHistory()
                        showToast("已清空历史记录与输出文件")
                    } label: {
                        Label("清空全部记录", systemImage: "trash")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .glassEffect(.regular.interactive(), in: .capsule)
                    }
                }
            }
        }
    }

    private var emptyHistoryCard: some View {
        GlassCard {
            VStack(spacing: 10) {
                Image(systemName: "chart.bar.xaxis")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text("暂无压缩记录")
                    .font(.headline)
                Text("每次压缩完成后都会自动统计节省空间并保存在此处。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        }
    }

    private func historyRow(_ record: HistoryRecord) -> some View {
        let outURL = historyStore.outputURL(for: record)
        return GlassCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: record.kind == .video ? "film.fill" : "photo.fill")
                        .foregroundStyle(.cyan)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(record.fileName)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(record.summaryDescription)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(FormattingHelpers.savingsSummary(original: record.originalBytes, compressed: record.compressedBytes))
                        .font(.caption.bold())
                        .foregroundStyle(.green)
                }

                HStack {
                    Text("\(FormattingHelpers.formatBytes(record.originalBytes)) → \(FormattingHelpers.formatBytes(record.compressedBytes))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()

                    if let outURL {
                        if record.kind == .video {
                            Button("播放") { previewVideoRecord = (record, outURL) }
                                .font(.caption.weight(.semibold))
                        }
                        Button("相册") {
                            Task { await saveRecordToPhotos(record: record, url: outURL) }
                        }
                        .font(.caption.weight(.semibold))
                        Button("导出") { shareItem = ShareableURL(url: outURL) }
                            .font(.caption.weight(.semibold))
                    } else {
                        Text("文件已移除")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Button(role: .destructive) {
                        historyStore.deleteRecord(record)
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                    }
                }
            }
        }
    }

    private func metricPill(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.bold().monospacedDigit())
        }
    }

    private func saveRecordToPhotos(record: HistoryRecord, url: URL) async {
        do {
            if record.kind == .video {
                try await PhotoLibrarySaver.saveVideo(at: url)
            } else {
                try await PhotoLibrarySaver.saveImage(at: url)
            }
            showToast("已保存到系统相册")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    private func showToast(_ message: String) {
        withAnimation { toastMessage = message }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation {
                if toastMessage == message {
                    toastMessage = nil
                }
            }
        }
    }
}
