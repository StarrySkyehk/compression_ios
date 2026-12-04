import SwiftUI

struct HistoryView: View {
    @Environment(HistoryStore.self) private var historyStore

    @State private var shareItem: ShareableURL?
    @State private var previewVideoRecord: (HistoryRecord, URL)?
    @State private var toastMessage: String?
    @State private var isSelectingBatch = false
    @State private var selectedRecordIDs: Set<UUID> = []
    @State private var isBatchSaving = false

    private var exportableRecords: [(record: HistoryRecord, url: URL)] {
        historyStore.records.compactMap { record in
            guard let url = historyStore.outputURL(for: record) else { return nil }
            return (record, url)
        }
    }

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
                .padding(.bottom, isSelectingBatch ? 80 : 16)
            }
            .background(AmbientGlassBackground())
            .navigationTitle("压缩统计与历史")
            .safeAreaInset(edge: .bottom) {
                if isSelectingBatch && !exportableRecords.isEmpty {
                    batchExportBar
                }
            }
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
            VStack(spacing: 10) {
                if !exportableRecords.isEmpty {
                    HStack(spacing: 10) {
                        Button {
                            Task { await saveBatchRecordsToPhotos(exportableRecords) }
                        } label: {
                            Label(
                                isBatchSaving ? "导出中…" : "全部存相册 (\(exportableRecords.count))",
                                systemImage: "square.and.arrow.down.on.square.fill"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .glassEffect(.regular.tint(.cyan).interactive(), in: .capsule)
                        }
                        .disabled(isBatchSaving)

                        Button {
                            withAnimation {
                                isSelectingBatch.toggle()
                                if isSelectingBatch {
                                    selectedRecordIDs = Set(exportableRecords.map(\.record.id))
                                } else {
                                    selectedRecordIDs.removeAll()
                                }
                            }
                        } label: {
                            Label(isSelectingBatch ? "取消多选" : "批量选择", systemImage: "checklist")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .glassEffect(.regular.interactive(), in: .capsule)
                        }
                    }
                }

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
                            isSelectingBatch = false
                            selectedRecordIDs.removeAll()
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
                    if isSelectingBatch && outURL != nil {
                        Button {
                            if selectedRecordIDs.contains(record.id) {
                                selectedRecordIDs.remove(record.id)
                            } else {
                                selectedRecordIDs.insert(record.id)
                            }
                        } label: {
                            Image(systemName: selectedRecordIDs.contains(record.id) ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(selectedRecordIDs.contains(record.id) ? .cyan : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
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

    private var batchExportBar: some View {
        let allSelected = selectedRecordIDs.count == exportableRecords.count && !exportableRecords.isEmpty
        return GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    if allSelected {
                        selectedRecordIDs.removeAll()
                    } else {
                        selectedRecordIDs = Set(exportableRecords.map(\.record.id))
                    }
                } label: {
                    Text(allSelected ? "取消全选" : "全选")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }

                Button {
                    let targets = exportableRecords.filter { selectedRecordIDs.contains($0.record.id) }
                    Task { await saveBatchRecordsToPhotos(targets) }
                } label: {
                    Label(
                        isBatchSaving ? "导出中…" : "批量导出到相册 (\(selectedRecordIDs.count))",
                        systemImage: "square.and.arrow.down.on.square.fill"
                    )
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .glassEffect(.regular.tint(.cyan).interactive(), in: .capsule)
                }
                .disabled(selectedRecordIDs.isEmpty || isBatchSaving)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private func saveBatchRecordsToPhotos(_ items: [(record: HistoryRecord, url: URL)]) async {
        let batch = items.map { (kind: $0.record.kind, url: $0.url) }
        guard !batch.isEmpty else { return }
        isBatchSaving = true
        defer { isBatchSaving = false }
        do {
            let count = try await PhotoLibrarySaver.saveMediaBatch(batch)
            isSelectingBatch = false
            selectedRecordIDs.removeAll()
            showToast("已批量保存 \(count) 项到系统相册")
        } catch {
            showToast(error.localizedDescription)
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
