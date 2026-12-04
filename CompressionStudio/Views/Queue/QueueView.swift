import SwiftUI

struct QueueView: View {
    @Environment(QueueManager.self) private var queueManager

    @State private var previewJob: CompressionJob?
    @State private var shareItem: ShareableURL?
    @State private var toastMessage: String?
    @State private var isSelectingBatch = false
    @State private var selectedJobIDs: Set<UUID> = []
    @State private var isBatchSaving = false

    private var completedExportableJobs: [CompressionJob] {
        queueManager.finishedJobs.filter { $0.status == .completed && $0.outputURL != nil }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if queueManager.jobs.isEmpty {
                        emptyCard
                    } else {
                        if let running = queueManager.runningJob {
                            runningJobCard(running)
                        }

                        if !queueManager.pendingJobs.isEmpty {
                            sectionTitle("等待中 (\(queueManager.pendingJobs.count))")
                            ForEach(queueManager.pendingJobs) { job in
                                jobRowCard(job)
                            }
                        }

                        if !queueManager.finishedJobs.isEmpty {
                            HStack(spacing: 10) {
                                sectionTitle("已完成 / 已结束 (\(queueManager.finishedJobs.count))")
                                Spacer()
                                if !completedExportableJobs.isEmpty {
                                    Button(isBatchSaving ? "导出中…" : "全部存相册(\(completedExportableJobs.count))") {
                                        Task { await saveBatchJobsToPhotos(completedExportableJobs) }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.cyan)
                                    .disabled(isBatchSaving)

                                    Button(isSelectingBatch ? "取消多选" : "多选") {
                                        withAnimation {
                                            isSelectingBatch.toggle()
                                            if isSelectingBatch {
                                                selectedJobIDs = Set(completedExportableJobs.map(\.id))
                                            } else {
                                                selectedJobIDs.removeAll()
                                            }
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                }
                                Button("清空记录") {
                                    isSelectingBatch = false
                                    selectedJobIDs.removeAll()
                                    queueManager.clearFinished()
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            }
                            ForEach(queueManager.finishedJobs) { job in
                                jobRowCard(job)
                            }
                        }
                    }
                }
                .padding(16)
                .padding(.bottom, isSelectingBatch ? 80 : 16)
            }
            .background(AmbientGlassBackground())
            .navigationTitle("压缩队列")
            .safeAreaInset(edge: .bottom) {
                if isSelectingBatch && !completedExportableJobs.isEmpty {
                    batchActionBar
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
            .sheet(item: $previewJob) { job in
                if let outURL = job.outputURL, let outBytes = job.outputBytes {
                    if job.kind == .video {
                        VideoPreviewSheet(
                            sourceName: job.sourceName,
                            originalBytes: job.originalBytes,
                            compressedURL: outURL,
                            compressedBytes: outBytes,
                            summaryDescription: job.summaryDescription
                        )
                    } else {
                        ImageResultSheet(outcomes: [
                            ImageCompressionOutcome(
                                sourceName: job.sourceName,
                                originalURL: job.sourceURL,
                                originalBytes: job.originalBytes,
                                compressedURL: outURL,
                                compressedBytes: outBytes
                            )
                        ])
                    }
                }
            }
            .sheet(item: $shareItem) { item in
                ActivityShareSheet(activityItems: [item.url])
            }
        }
    }

    private var emptyCard: some View {
        GlassCard {
            VStack(spacing: 12) {
                Image(systemName: "tray")
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary)
                Text("队列空空如也")
                    .font(.headline)
                Text("在“影片”或“图片”页点击“加入队列”，即可在此批量顺序处理多个媒体文件。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
        }
    }

    private func runningJobCard(_ job: CompressionJob) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: job.kind == .video ? "film.fill" : "photo.fill")
                        .foregroundStyle(.cyan)
                    Text(job.sourceName)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    Button("取消", role: .destructive) {
                        queueManager.cancelJob(id: job.id)
                    }
                    .font(.caption.weight(.semibold))
                }

                if case .running(let progress, let stage) = job.status {
                    ProgressView(value: progress, total: 1.0)
                        .tint(.cyan)
                    HStack {
                        Text(stage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int((progress * 100).rounded()))%")
                            .font(.caption.monospacedDigit().bold())
                            .foregroundStyle(.cyan)
                    }
                }
                Text(job.summaryDescription)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func jobRowCard(_ job: CompressionJob) -> some View {
        GlassCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    if isSelectingBatch && job.status == .completed && job.outputURL != nil {
                        Button {
                            if selectedJobIDs.contains(job.id) {
                                selectedJobIDs.remove(job.id)
                            } else {
                                selectedJobIDs.insert(job.id)
                            }
                        } label: {
                            Image(systemName: selectedJobIDs.contains(job.id) ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(selectedJobIDs.contains(job.id) ? .cyan : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    Image(systemName: job.kind == .video ? "film" : "photo")
                        .foregroundStyle(.cyan)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(job.sourceName)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(job.summaryDescription)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    statusBadge(for: job)
                }

                if job.status == .completed, let outURL = job.outputURL, let outBytes = job.outputBytes {
                    HStack {
                        Text("\(FormattingHelpers.formatBytes(job.originalBytes)) → \(FormattingHelpers.formatBytes(outBytes))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("预览") { previewJob = job }
                            .font(.caption.weight(.semibold))
                        Button("相册") {
                            Task { await saveJobToPhotos(kind: job.kind, url: outURL) }
                        }
                        .font(.caption.weight(.semibold))
                        Button("导出") { shareItem = ShareableURL(url: outURL) }
                            .font(.caption.weight(.semibold))
                    }
                } else if case .failed(let message) = job.status {
                    HStack {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .lineLimit(2)
                        Spacer()
                        Button("重试") {
                            queueManager.retryJob(id: job.id)
                        }
                        .font(.caption.weight(.semibold))
                    }
                } else if job.status == .pending {
                    HStack {
                        Text("原始大小: \(FormattingHelpers.formatBytes(job.originalBytes))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("移除", role: .destructive) {
                            queueManager.removeJob(id: job.id)
                        }
                        .font(.caption)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func statusBadge(for job: CompressionJob) -> some View {
        switch job.status {
        case .pending:
            Text("排队中")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.secondary.opacity(0.18), in: Capsule())
        case .running:
            Text("处理中")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.cyan)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.cyan.opacity(0.18), in: Capsule())
        case .completed:
            let outBytes = job.outputBytes ?? job.originalBytes
            Text(FormattingHelpers.savingsSummary(original: job.originalBytes, compressed: outBytes))
                .font(.caption2.bold())
                .foregroundStyle(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.green.opacity(0.16), in: Capsule())
        case .failed:
            Text("失败")
                .font(.caption2.bold())
                .foregroundStyle(.red)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.red.opacity(0.16), in: Capsule())
        case .cancelled:
            Text("已取消")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.orange.opacity(0.16), in: Capsule())
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }

    private var batchActionBar: some View {
        let allSelected = selectedJobIDs.count == completedExportableJobs.count && !completedExportableJobs.isEmpty
        return GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    if allSelected {
                        selectedJobIDs.removeAll()
                    } else {
                        selectedJobIDs = Set(completedExportableJobs.map(\.id))
                    }
                } label: {
                    Text(allSelected ? "取消全选" : "全选")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }

                Button {
                    let targets = completedExportableJobs.filter { selectedJobIDs.contains($0.id) }
                    Task { await saveBatchJobsToPhotos(targets) }
                } label: {
                    Label(
                        isBatchSaving ? "导出中…" : "批量导出到相册 (\(selectedJobIDs.count))",
                        systemImage: "square.and.arrow.down.on.square.fill"
                    )
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .glassEffect(.regular.tint(.cyan).interactive(), in: .capsule)
                }
                .disabled(selectedJobIDs.isEmpty || isBatchSaving)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private func saveBatchJobsToPhotos(_ jobs: [CompressionJob]) async {
        let items: [(kind: MediaKind, url: URL)] = jobs.compactMap { job in
            guard let url = job.outputURL else { return nil }
            return (job.kind, url)
        }
        guard !items.isEmpty else { return }
        isBatchSaving = true
        defer { isBatchSaving = false }
        do {
            let count = try await PhotoLibrarySaver.saveMediaBatch(items)
            isSelectingBatch = false
            selectedJobIDs.removeAll()
            showToast("已批量保存 \(count) 项到系统相册")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    private func saveJobToPhotos(kind: MediaKind, url: URL) async {
        do {
            if kind == .video {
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
