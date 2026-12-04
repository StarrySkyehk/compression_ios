import SwiftUI
import PhotosUI
import AVKit
import UniformTypeIdentifiers

struct VideoWorkspaceView: View {
    let switchToQueueTab: () -> Void

    @Environment(QueueManager.self) private var queueManager
    @Environment(HistoryStore.self) private var historyStore

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showFileImporter = false
    @State private var isLoadingSource = false
    @State private var loadErrorMessage: String?

    @State private var metadata: VideoMetadata?
    @State private var thumbnail: UIImage?
    @State private var settings: VideoCompressionSettings = VideoPreset.fast1080p.makeSettings()
    @State private var showSourcePlayer = false

    @State private var isCompressingNow = false
    @State private var liveProgress: Double = 0
    @State private var liveStage: String = ""
    @State private var directCompressTask: Task<Void, Never>?

    @State private var completedPreview: VideoPreviewResult?
    @State private var toastMessage: String?

    struct VideoPreviewResult: Identifiable {
        let id = UUID()
        let sourceName: String
        let originalBytes: Int64
        let compressedURL: URL
        let compressedBytes: Int64
        let summaryDescription: String
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    importSection

                    if let metadata {
                        sourceInspectorCard(metadata)
                        presetStripSection
                        estimationBanner(metadata)
                        VideoParametersSection(settings: $settings, metadata: metadata)
                    } else {
                        emptyStateCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, metadata == nil ? 30 : 110)
            }
            .background(AmbientGlassBackground())
            .navigationTitle("压影工坊 · 影片")
            .safeAreaInset(edge: .bottom) {
                if let metadata {
                    bottomActionBar(metadata)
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
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.movie, .video, .mpeg4Movie, .quickTimeMovie],
                allowsMultipleSelection: false
            ) { result in
                handleFileImporter(result)
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task { await loadPickedPhotoVideo(newItem) }
            }
            .sheet(isPresented: $showSourcePlayer) {
                if let url = metadata?.url {
                    NavigationStack {
                        VideoPlayer(player: AVPlayer(url: url))
                            .ignoresSafeArea(edges: .bottom)
                            .navigationTitle(metadata?.fileName ?? "原片预览")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Button("关闭") { showSourcePlayer = false }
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
                    summaryDescription: result.summaryDescription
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
                PhotosPicker(selection: $selectedPhotoItem, matching: .videos, photoLibrary: .shared()) {
                    Label(isLoadingSource ? "加载中…" : "从相册选择影片", systemImage: "photo.on.rectangle.angled")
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
                    showSourcePlayer = true
                } label: {
                    ZStack {
                        if let thumbnail {
                            Image(uiImage: thumbnail)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Color.secondary.opacity(0.2)
                        }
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
                    Text(meta.fileName)
                        .font(.headline)
                        .lineLimit(1)

                    Text("\(FormattingHelpers.formatBytes(meta.fileSize)) · 时长 \(FormattingHelpers.formatDuration(meta.duration))")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)

                    MediaBadgeRow(badges: buildBadges(meta))
                }
                Spacer(minLength: 0)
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
                                    let oldTrimStart = settings.trimStartSeconds
                                    let oldTrimEnd = settings.trimEndSeconds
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

    private func estimationBanner(_ meta: VideoMetadata) -> some View {
        let estBytes = settings.estimatedOutputBytes(for: meta)
        let savings = FormattingHelpers.savingsSummary(original: meta.fileSize, compressed: estBytes)

        return GlassCard(cornerRadius: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("预估输出体积")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(FormattingHelpers.formatBytes(estBytes))
                            .font(.title3.bold().monospacedDigit())
                            .foregroundStyle(.cyan)
                        Text("(\(savings))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(estBytes < meta.fileSize ? .green : .orange)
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

    private var emptyStateCard: some View {
        GlassCard {
            VStack(spacing: 14) {
                Image(systemName: "film.stack.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(.cyan)
                Text("导入影片开始硬件级压缩")
                    .font(.title3.bold())
                Text("支持 HEVC / H.264 / 10-bit 编码、分辨率限制、帧率控制、目标体积模式、音频重编码与片头片尾裁剪，全程本地 VideoToolbox 硬件加速。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
        }
    }

    private func bottomActionBar(_ meta: VideoMetadata) -> some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    queueManager.enqueueVideo(
                        sourceName: meta.fileName,
                        sourceURL: meta.url,
                        originalBytes: meta.fileSize,
                        settings: settings
                    )
                    showToast("已加入后台压缩队列")
                } label: {
                    Label("加入队列", systemImage: "tray.and.arrow.down.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }

                Button {
                    startDirectCompression(meta)
                } label: {
                    Label("立即压缩", systemImage: "wand.and.stars")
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
                VStack(spacing: 16) {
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
                .frame(width: 280)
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

    private func loadPickedPhotoVideo(_ item: PhotosPickerItem) async {
        isLoadingSource = true
        defer { isLoadingSource = false }
        do {
            guard let staged = try await item.loadTransferable(type: StagedVideoFile.self) else {
                loadErrorMessage = "未能读取所选相册视频"
                return
            }
            await inspectAndSetVideo(url: staged.url)
        } catch {
            loadErrorMessage = error.localizedDescription
        }
    }

    private func handleFileImporter(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            Task {
                isLoadingSource = true
                defer { isLoadingSource = false }
                do {
                    let staged = try FileStaging.copyToStaging(from: url)
                    await inspectAndSetVideo(url: staged)
                } catch {
                    loadErrorMessage = error.localizedDescription
                }
            }
        case .failure(let error):
            loadErrorMessage = error.localizedDescription
        }
    }

    private func inspectAndSetVideo(url: URL) async {
        do {
            let meta = try await MediaInspector.inspectVideo(at: url)
            let thumb = await MediaInspector.generateVideoThumbnail(at: url)
            self.metadata = meta
            self.thumbnail = thumb
            self.settings.trimStartSeconds = nil
            self.settings.trimEndSeconds = nil
        } catch {
            loadErrorMessage = error.localizedDescription
        }
    }

    private func startDirectCompression(_ meta: VideoMetadata) {
        isCompressingNow = true
        liveProgress = 0.02
        liveStage = "准备硬件编码器…"

        directCompressTask = Task {
            do {
                let outURL = try await VideoCompressor.compress(
                    sourceURL: meta.url,
                    outputDirectory: FileStaging.outputDirectory,
                    settings: settings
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
                    videoSettings: settings,
                    summaryDescription: settings.shortSummary
                )
                job.outputURL = outURL
                job.outputBytes = outBytes
                job.status = .completed
                historyStore.recordCompletion(from: job)

                isCompressingNow = false
                completedPreview = VideoPreviewResult(
                    sourceName: meta.fileName,
                    originalBytes: meta.fileSize,
                    compressedURL: outURL,
                    compressedBytes: outBytes,
                    summaryDescription: settings.shortSummary
                )
            } catch is CancellationError {
                isCompressingNow = false
                showToast("已取消压缩")
            } catch {
                isCompressingNow = false
                loadErrorMessage = error.localizedDescription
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
