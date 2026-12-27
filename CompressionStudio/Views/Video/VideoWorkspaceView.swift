import SwiftUI
import PhotosUI
import AVKit
import UniformTypeIdentifiers

struct VideoWorkspaceView: View {
    let switchToQueueTab: () -> Void

    @Environment(QueueManager.self) private var queueManager
    @Environment(HistoryStore.self) private var historyStore

    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var showFileImporter = false
    @State private var isLoadingSource = false
    @State private var loadErrorMessage: String?

    @State private var loadedVideos: [VideoMetadata] = []
    @State private var settings: VideoCompressionSettings = VideoPreset.fast1080p.makeSettings()
    @State private var previewSourceVideo: VideoMetadata?

    @State private var isCompressingNow = false
    @State private var liveProgress: Double = 0
    @State private var liveStage: String = ""
    @State private var batchCurrentIndex: Int = 0
    @State private var batchTotalCount: Int = 0
    @State private var batchCurrentFileName: String = ""
    @State private var directCompressTask: Task<Void, Never>?

    @State private var completedPreview: VideoPreviewResult?
    @State private var batchResultBundle: VideoBatchResultBundle?
    @State private var toastMessage: String?
    @AppStorage("videoAutoSaveToPhotos") private var autoSaveToPhotos: Bool = false

    struct VideoPreviewResult: Identifiable {
        let id = UUID()
        let sourceName: String
        let originalBytes: Int64
        let compressedURL: URL
        let compressedBytes: Int64
        let summaryDescription: String
        let initialSaveStatus: String?
    }

    struct VideoBatchResultBundle: Identifiable {
        let id = UUID()
        let outcomes: [VideoCompressionOutcome]
        let initialSaveStatus: String?
    }

    private var singleVideo: VideoMetadata? {
        loadedVideos.count == 1 ? loadedVideos.first : nil
    }

    private var isBatchMode: Bool {
        loadedVideos.count > 1
    }

    private var totalSelectedBytes: Int64 {
        loadedVideos.reduce(0) { $0 + $1.fileSize }
    }

    private var totalEstimatedBytes: Int64 {
        let effectiveSettings = effectiveSettingsForSelection
        return loadedVideos.reduce(0) { $0 + effectiveSettings.estimatedOutputBytes(for: $1) }
    }

    private var effectiveSettingsForSelection: VideoCompressionSettings {
        var copy = settings
        if isBatchMode {
            copy.trimStartSeconds = nil
            copy.trimEndSeconds = nil
        }
        return copy
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    importSection

                    if let meta = singleVideo {
                        sourceInspectorCard(meta)
                        presetStripSection
                        estimationBanner(
                            originalBytes: meta.fileSize,
                            estimatedBytes: effectiveSettingsForSelection.estimatedOutputBytes(for: meta),
                            title: "预估输出体积"
                        )
                        VideoParametersSection(settings: $settings, metadata: meta)
                        autoSaveCard
                    } else if isBatchMode {
                        selectedVideosStrip
                        presetStripSection
                        estimationBanner(
                            originalBytes: totalSelectedBytes,
                            estimatedBytes: totalEstimatedBytes,
                            title: "批量预估总体积 (\(loadedVideos.count) 个)"
                        )
                        VideoParametersSection(settings: $settings, metadata: nil)
                        autoSaveCard
                    } else {
                        emptyStateCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, loadedVideos.isEmpty ? 30 : 110)
            }
            .background(AmbientGlassBackground())
            .navigationTitle("压影工坊 · 影片")
            .safeAreaInset(edge: .bottom) {
                if !loadedVideos.isEmpty {
                    bottomActionBar
                }
            }
            .overlay {
                if isCompressingNow {
                    compressionProgressOverlay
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
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .sheet(isPresented: $showFileImporter) {
                DocumentPickerSheet(
                    contentTypes: MediaContentTypes.video,
                    allowsMultipleSelection: true,
                    onPick: { urls in
                        showFileImporter = false
                        handlePickedFiles(urls)
                    },
                    onCancel: {
                        showFileImporter = false
                    }
                )
                .ignoresSafeArea()
            }
            .onChange(of: selectedPhotoItems) { _, newItems in
                guard !newItems.isEmpty else { return }
                Task { await loadPickedPhotoVideos(newItems) }
            }
            .sheet(isPresented: Binding(
                get: { previewSourceVideo != nil },
                set: { if !$0 { previewSourceVideo = nil } }
            )) {
                if let video = previewSourceVideo {
                    NavigationStack {
                        VideoPlayer(player: AVPlayer(url: video.url))
                            .ignoresSafeArea(edges: .bottom)
                            .navigationTitle(video.fileName)
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Button("关闭") { previewSourceVideo = nil }
                                }
                            }
                    }
                }
            }
            .sheet(item: $completedPreview) { result in
                VideoPreviewSheet(
                    sourceName: result.sourceName,
                    originalBytes: result.originalBytes,
                    compressedURL: result.compressedURL,
                    compressedBytes: result.compressedBytes,
                    summaryDescription: result.summaryDescription,
                    initialSaveStatus: result.initialSaveStatus
                )
            }
            .sheet(item: $batchResultBundle) { bundle in
                VideoBatchResultSheet(
                    outcomes: bundle.outcomes,
                    initialSaveStatus: bundle.initialSaveStatus
                )
            }
            .alert("导入提示", isPresented: Binding(
                get: { loadErrorMessage != nil },
                set: { if !$0 { loadErrorMessage = nil } }
            )) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(loadErrorMessage ?? "")
            }
        }
    }

    private var importSection: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 10) {
                PhotosPicker(
                    selection: $selectedPhotoItems,
                    maxSelectionCount: 20,
                    matching: .videos,
                    photoLibrary: .shared()
                ) {
                    Label(isLoadingSource ? "导入中…" : "选择影片 (可多选)", systemImage: "photo.on.rectangle.angled")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .glassEffect(.regular.tint(.cyan).interactive(), in: .capsule)
                }
                .disabled(isLoadingSource)

                Button {
                    showFileImporter = true
                } label: {
                    Label("文件", systemImage: "folder.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }
                .disabled(isLoadingSource)
            }
        }
    }

    private func sourceInspectorCard(_ meta: VideoMetadata) -> some View {
        GlassCard {
            HStack(spacing: 14) {
                Button {
                    previewSourceVideo = meta
                } label: {
                    ZStack {
                        AsyncVideoThumbnailView(url: meta.url)
                        Image(systemName: "play.circle.fill")
                            .font(.title)
                            .foregroundStyle(.white)
                            .shadow(radius: 4)
                    }
                    .frame(width: 92, height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(meta.fileName)
                            .font(.headline)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Button {
                            loadedVideos.removeAll()
                            selectedPhotoItems.removeAll()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    Text("\(FormattingHelpers.formatBytes(meta.fileSize)) · 时长 \(FormattingHelpers.formatDuration(meta.duration))")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)

                    MediaBadgeRow(badges: buildBadges(meta))
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var selectedVideosStrip: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("已选 \(loadedVideos.count) 个影片 · 总计 \(FormattingHelpers.formatBytes(totalSelectedBytes))")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button("清空") {
                        loadedVideos.removeAll()
                        selectedPhotoItems.removeAll()
                        settings.trimStartSeconds = nil
                        settings.trimEndSeconds = nil
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(loadedVideos, id: \.url) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                ZStack(alignment: .topTrailing) {
                                    Button {
                                        previewSourceVideo = item
                                    } label: {
                                        ZStack(alignment: .bottomLeading) {
                                            AsyncVideoThumbnailView(url: item.url)
                                                .frame(width: 96, height: 76)
                                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                            Image(systemName: "play.circle.fill")
                                                .font(.title3)
                                                .foregroundStyle(.white)
                                                .shadow(radius: 3)
                                                .frame(width: 96, height: 76)

                                            Text(FormattingHelpers.formatDuration(item.duration))
                                                .font(.caption2.monospacedDigit().weight(.semibold))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 2)
                                                .background(.black.opacity(0.65), in: Capsule())
                                                .padding(4)
                                        }
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        loadedVideos.removeAll { $0.url == item.url }
                                        if loadedVideos.count <= 1 {
                                            settings.trimStartSeconds = nil
                                            settings.trimEndSeconds = nil
                                        }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(.white, .black.opacity(0.65))
                                    }
                                    .padding(4)
                                }

                                Text(item.fileName)
                                    .font(.caption2.weight(.medium))
                                    .lineLimit(1)
                                Text("\(FormattingHelpers.formatBytes(item.fileSize)) · \(item.shortQualityTag)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(width: 98)
                        }
                    }
                }
            }
        }
    }

    private var presetStripSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("HandBrake 预设")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        ForEach(VideoPreset.allCases.filter { $0 != .custom }) { preset in
                            PresetChipView(
                                title: preset.title,
                                subtitle: preset.subtitle,
                                systemImage: preset.systemImage,
                                isSelected: settings.preset == preset
                            ) {
                                withAnimation(.spring(duration: 0.28)) {
                                    let oldTrimStart = isBatchMode ? nil : settings.trimStartSeconds
                                    let oldTrimEnd = isBatchMode ? nil : settings.trimEndSeconds
                                    settings = preset.makeSettings()
                                    settings.trimStartSeconds = oldTrimStart
                                    settings.trimEndSeconds = oldTrimEnd
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func estimationBanner(originalBytes: Int64, estimatedBytes: Int64, title: String) -> some View {
        let savings = FormattingHelpers.savingsSummary(original: originalBytes, compressed: estimatedBytes)

        return GlassCard(cornerRadius: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(FormattingHelpers.formatBytes(estimatedBytes))
                            .font(.title3.bold().monospacedDigit())
                            .foregroundStyle(.cyan)
                        Text("(\(savings))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(estimatedBytes < originalBytes ? .green : .orange)
                    }
                }
                Spacer()
                Text(settings.shortSummary)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 160, alignment: .trailing)
            }
        }
    }

    private var autoSaveCard: some View {
        GlassCard(cornerRadius: 18) {
            Toggle(isOn: $autoSaveToPhotos) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("压缩完成后自动保存到相册")
                        .font(.subheadline.weight(.medium))
                    Text("批量压缩结束后一键自动写入系统相册，无需逐个点击")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(.cyan)
        }
    }

    private var emptyStateCard: some View {
        GlassCard {
            VStack(spacing: 14) {
                Image(systemName: "film.stack.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(.cyan)
                Text("导入影片开始硬件级压缩")
                    .font(.title3.bold())
                Text("支持单个或批量导入影片，提供 HEVC / H.264 / 10-bit 编码、分辨率限制、帧率控制、目标体积模式、音频重编码与片头片尾裁剪，全程本地 VideoToolbox 硬件加速。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
        }
    }

    private var bottomActionBar: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    let jobSettings = effectiveSettingsForSelection
                    for video in loadedVideos {
                        queueManager.enqueueVideo(
                            sourceName: video.fileName,
                            sourceURL: video.url,
                            originalBytes: video.fileSize,
                            settings: jobSettings
                        )
                    }
                    if loadedVideos.count == 1 {
                        showToast("已加入后台压缩队列")
                    } else {
                        showToast("已将 \(loadedVideos.count) 个影片任务加入队列")
                    }
                } label: {
                    Label("加入队列", systemImage: "tray.and.arrow.down.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }

                Button {
                    startCompression()
                } label: {
                    Label(
                        isBatchMode ? "立即压缩 (\(loadedVideos.count))" : "立即压缩",
                        systemImage: "wand.and.stars"
                    )
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .glassEffect(.regular.tint(.cyan).interactive(), in: .capsule)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private var compressionProgressOverlay: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
            GlassCard {
                VStack(spacing: 14) {
                    if batchTotalCount > 1 {
                        HStack {
                            Text("批量压缩影片 \(batchCurrentIndex) / \(batchTotalCount)")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                        }
                        Text(batchCurrentFileName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        let overall = (Double(max(0, batchCurrentIndex - 1)) + liveProgress) / Double(max(1, batchTotalCount))
                        ProgressView(value: min(1.0, overall), total: 1.0)
                            .progressViewStyle(.linear)
                            .tint(.blue)
                    }

                    ProgressView(value: liveProgress, total: 1.0)
                        .progressViewStyle(.linear)
                        .tint(.cyan)

                    HStack {
                        Text(liveStage.isEmpty ? "正在压缩…" : liveStage)
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Text("\(Int((liveProgress * 100).rounded()))%")
                            .font(.subheadline.monospacedDigit().bold())
                            .foregroundStyle(.cyan)
                    }

                    Button("取消压缩", role: .destructive) {
                        directCompressTask?.cancel()
                    }
                    .buttonStyle(.bordered)
                }
                .frame(width: 290)
            }
        }
    }

    private func buildBadges(_ meta: VideoMetadata) -> [MediaBadge] {
        var list = [
            MediaBadge(text: meta.shortQualityTag, tint: .blue),
            MediaBadge(text: meta.codecName, tint: .indigo),
            MediaBadge(text: String(format: "%.0f fps", meta.frameRate), tint: .cyan)
        ]
        if meta.videoBitrate > 0 {
            list.append(MediaBadge(text: FormattingHelpers.formatBitrate(meta.videoBitrate), tint: .mint))
        }
        if meta.isHDR {
            list.append(MediaBadge(text: "HDR", tint: .orange))
        }
        return list
    }

    private func loadPickedPhotoVideos(_ items: [PhotosPickerItem]) async {
        isLoadingSource = true
        defer { isLoadingSource = false }
        var imported: [VideoMetadata] = []
        var firstError: String?
        for item in items {
            do {
                if let staged = try await item.loadTransferable(type: StagedVideoFile.self) {
                    let meta = try await MediaInspector.inspectVideo(at: staged.url)
                    imported.append(meta)
                }
            } catch {
                if firstError == nil {
                    firstError = error.localizedDescription
                }
            }
        }
        appendLoadedVideos(imported)
        if let firstError {
            loadErrorMessage = firstError
        }
        selectedPhotoItems.removeAll()
    }

    private func handlePickedFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task {
            isLoadingSource = true
            defer { isLoadingSource = false }
            var imported: [VideoMetadata] = []
            var firstError: String?
            for url in urls {
                do {
                    let meta = try await MediaInspector.inspectVideo(at: url)
                    imported.append(meta)
                } catch {
                    if firstError == nil {
                        firstError = "\(url.lastPathComponent): \(error.localizedDescription)"
                    }
                }
            }
            appendLoadedVideos(imported)
            if let firstError {
                loadErrorMessage = firstError
            }
        }
    }

    private func appendLoadedVideos(_ imported: [VideoMetadata]) {
        guard !imported.isEmpty else { return }
        loadedVideos.append(contentsOf: imported)
        // Trim points only apply to single-video selection
        settings.trimStartSeconds = nil
        settings.trimEndSeconds = nil
    }

    private func startCompression() {
        guard !loadedVideos.isEmpty else { return }
        if let single = singleVideo {
            startDirectSingleCompression(single)
        } else {
            startBatchCompression(loadedVideos)
        }
    }

    private func startDirectSingleCompression(_ meta: VideoMetadata) {
        let runSettings = effectiveSettingsForSelection
        isCompressingNow = true
        batchCurrentIndex = 1
        batchTotalCount = 1
        batchCurrentFileName = meta.fileName
        liveProgress = 0.02
        liveStage = "准备硬件编码器…"

        directCompressTask = Task {
            do {
                let outURL = try await VideoCompressor.compress(
                    sourceURL: meta.url,
                    outputDirectory: FileStaging.outputDirectory,
                    settings: runSettings
                ) { progress, stage in
                    Task { @MainActor in
                        self.liveProgress = progress
                        self.liveStage = stage
                    }
                }
                let outBytes = FileStaging.fileSize(at: outURL)
                var job = CompressionJob(
                    kind: .video,
                    sourceName: meta.fileName,
                    sourceURL: meta.url,
                    originalBytes: meta.fileSize,
                    videoSettings: runSettings,
                    summaryDescription: runSettings.shortSummary
                )
                job.outputURL = outURL
                job.outputBytes = outBytes
                job.status = .completed
                historyStore.recordCompletion(from: job)

                var initialStatus: String?
                if autoSaveToPhotos {
                    do {
                        try await PhotoLibrarySaver.saveVideo(at: outURL)
                        initialStatus = "已自动保存到系统相册"
                    } catch {
                        initialStatus = error.localizedDescription
                    }
                }

                isCompressingNow = false
                completedPreview = VideoPreviewResult(
                    sourceName: meta.fileName,
                    originalBytes: meta.fileSize,
                    compressedURL: outURL,
                    compressedBytes: outBytes,
                    summaryDescription: runSettings.shortSummary,
                    initialSaveStatus: initialStatus
                )
            } catch is CancellationError {
                isCompressingNow = false
                showToast("已取消压缩")
            } catch let err as VideoCompressionError {
                isCompressingNow = false
                if case .cancelled = err {
                    showToast("已取消压缩")
                } else {
                    loadErrorMessage = err.localizedDescription
                }
            } catch {
                isCompressingNow = false
                loadErrorMessage = error.localizedDescription
            }
        }
    }

    private func startBatchCompression(_ targets: [VideoMetadata]) {
        let runSettings = effectiveSettingsForSelection
        isCompressingNow = true
        batchTotalCount = targets.count
        batchCurrentIndex = 0
        liveProgress = 0
        liveStage = "准备批量压缩…"

        directCompressTask = Task {
            var outcomes: [VideoCompressionOutcome] = []
            var failures: [String] = []

            for (idx, meta) in targets.enumerated() {
                if Task.isCancelled { break }
                batchCurrentIndex = idx + 1
                batchCurrentFileName = meta.fileName
                liveProgress = 0.02
                liveStage = "准备硬件编码器…"

                do {
                    let outURL = try await VideoCompressor.compress(
                        sourceURL: meta.url,
                        outputDirectory: FileStaging.outputDirectory,
                        settings: runSettings
                    ) { progress, stage in
                        Task { @MainActor in
                            self.liveProgress = progress
                            self.liveStage = stage
                        }
                    }
                    let outBytes = FileStaging.fileSize(at: outURL)
                    var job = CompressionJob(
                        kind: .video,
                        sourceName: meta.fileName,
                        sourceURL: meta.url,
                        originalBytes: meta.fileSize,
                        videoSettings: runSettings,
                        summaryDescription: runSettings.shortSummary
                    )
                    job.outputURL = outURL
                    job.outputBytes = outBytes
                    job.status = .completed
                    historyStore.recordCompletion(from: job)

                    outcomes.append(VideoCompressionOutcome(
                        sourceName: meta.fileName,
                        originalBytes: meta.fileSize,
                        compressedURL: outURL,
                        compressedBytes: outBytes,
                        summaryDescription: runSettings.shortSummary
                    ))
                } catch is CancellationError {
                    break
                } catch let err as VideoCompressionError {
                    if case .cancelled = err { break }
                    failures.append("\(meta.fileName): \(err.localizedDescription)")
                } catch {
                    failures.append("\(meta.fileName): \(error.localizedDescription)")
                }
            }

            var initialStatus: String?
            if autoSaveToPhotos && !outcomes.isEmpty {
                do {
                    let count = try await PhotoLibrarySaver.saveVideos(at: outcomes.map(\.compressedURL))
                    initialStatus = "已自动批量保存 \(count) 个影片到系统相册"
                } catch {
                    initialStatus = error.localizedDescription
                }
            }

            isCompressingNow = false
            if !failures.isEmpty {
                loadErrorMessage = "部分影片压缩失败：\n" + failures.joined(separator: "\n")
            }
            if !outcomes.isEmpty {
                batchResultBundle = VideoBatchResultBundle(
                    outcomes: outcomes,
                    initialSaveStatus: initialStatus
                )
            } else if Task.isCancelled {
                showToast("已取消批量压缩")
            }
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

private struct AsyncVideoThumbnailView: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.2)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .task(id: url) {
            image = await MediaInspector.generateVideoThumbnail(at: url, maxDimension: 320)
        }
    }
}
