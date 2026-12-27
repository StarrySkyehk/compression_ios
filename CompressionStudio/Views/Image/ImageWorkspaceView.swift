import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct ImageWorkspaceView: View {
    let switchToQueueTab: () -> Void

    @Environment(QueueManager.self) private var queueManager
    @Environment(HistoryStore.self) private var historyStore

    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var showFileImporter = false
    @State private var isLoadingImages = false
    @State private var errorMessage: String?

    @State private var loadedImages: [ImageMetadata] = []
    @State private var settings: ImageCompressionSettings = ImagePreset.heicBalanced.makeSettings()

    @State private var isCompressingBatch = false
    @State private var batchDoneCount = 0
    @State private var batchTotalCount = 0
    @State private var batchTask: Task<Void, Never>?

    @State private var resultBundle: ResultBundle?
    @State private var toastMessage: String?
    @AppStorage("imageAutoSaveToPhotos") private var autoSaveToPhotos: Bool = false

    struct ResultBundle: Identifiable {
        let id = UUID()
        let outcomes: [ImageCompressionOutcome]
        let initialSaveStatus: String?
    }

    private var totalSelectedBytes: Int64 {
        loadedImages.reduce(0) { $0 + $1.fileSize }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    importSection

                    if !loadedImages.isEmpty {
                        selectedImagesStrip
                        presetStripSection
                        imageParametersCard
                    } else {
                        emptyStateCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, loadedImages.isEmpty ? 30 : 110)
            }
            .background(AmbientGlassBackground())
            .navigationTitle("压影工坊 · 图片")
            .safeAreaInset(edge: .bottom) {
                if !loadedImages.isEmpty {
                    bottomActionBar
                }
            }
            .overlay {
                if isCompressingBatch {
                    batchProgressOverlay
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
            .sheet(isPresented: $showFileImporter) {
                DocumentPickerSheet(
                    contentTypes: MediaContentTypes.image,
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
                Task { await loadPickedPhotos(newItems) }
            }
            .sheet(item: $resultBundle) { bundle in
                ImageResultSheet(
                    outcomes: bundle.outcomes,
                    initialSaveStatus: bundle.initialSaveStatus
                )
            }
            .alert("提示", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var importSection: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 10) {
                PhotosPicker(
                    selection: $selectedPhotoItems,
                    maxSelectionCount: 50,
                    matching: .images,
                    photoLibrary: .shared()
                ) {
                    Label(isLoadingImages ? "导入中…" : "选择图片 (可多选)", systemImage: "photo.stack.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .glassEffect(.regular.tint(.cyan).interactive(), in: .capsule)
                }
                .disabled(isLoadingImages)

                Button {
                    showFileImporter = true
                } label: {
                    Label("文件", systemImage: "folder.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }
                .disabled(isLoadingImages)
            }
        }
    }

    private var selectedImagesStrip: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("已选 \(loadedImages.count) 张图片 · 总计 \(FormattingHelpers.formatBytes(totalSelectedBytes))")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button("清空") {
                        loadedImages.removeAll()
                        selectedPhotoItems.removeAll()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(loadedImages, id: \.url) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                ZStack(alignment: .topTrailing) {
                                    AsyncThumbnailView(url: item.url)
                                        .frame(width: 82, height: 82)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                    Button {
                                        loadedImages.removeAll { $0.url == item.url }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(.white, .black.opacity(0.65))
                                    }
                                    .padding(4)
                                }

                                Text(FormattingHelpers.formatBytes(item.fileSize))
                                    .font(.caption2.monospacedDigit().weight(.medium))
                                Text(item.resolutionLabel)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(width: 84)
                        }
                    }
                }
            }
        }
    }

    private var presetStripSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("图片预设")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        ForEach(ImagePreset.allCases.filter { $0 != .custom }) { preset in
                            PresetChipView(
                                title: preset.title,
                                subtitle: preset.subtitle,
                                systemImage: preset.systemImage,
                                isSelected: settings.preset == preset
                            ) {
                                withAnimation(.spring(duration: 0.28)) {
                                    settings = preset.makeSettings()
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var imageParametersCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                Label("输出与压缩参数", systemImage: "slider.horizontal.3")
                    .font(.headline)

                Picker("输出格式", selection: binding(\.format)) {
                    ForEach(ImageOutputFormat.allCases) { fmt in
                        Text(fmt.displayName).tag(fmt)
                    }
                }
                .pickerStyle(.segmented)

                if settings.format.supportsLossyQuality {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("压缩质量")
                                .font(.subheadline)
                            Spacer()
                            Text("\(Int((settings.quality * 100).rounded()))%")
                                .font(.subheadline.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.cyan)
                        }
                        Slider(value: binding(\.quality), in: 0.1...1.0, step: 0.05)
                            .tint(.cyan)
                    }
                } else {
                    Text("PNG 为无损编码，文件体积主要受分辨率尺寸影响。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider()

                Picker("尺寸调整", selection: binding(\.resizeMode)) {
                    ForEach(ImageResizeMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                switch settings.resizeMode {
                case .original:
                    EmptyView()
                case .maxEdge:
                    HStack {
                        Text("长边像素上限")
                            .font(.subheadline)
                        Spacer()
                        Picker("长边上限", selection: binding(\.maxEdgePixels)) {
                            ForEach([800, 1280, 1600, 1920, 2048, 2560, 3840], id: \.self) { px in
                                Text("\(px) px").tag(px)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                case .percentage:
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("缩放比例")
                                .font(.subheadline)
                            Spacer()
                            Text("\(Int((settings.scalePercentage * 100).rounded()))%")
                                .font(.subheadline.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.cyan)
                        }
                        Slider(value: binding(\.scalePercentage), in: 0.25...1.0, step: 0.05)
                            .tint(.cyan)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("隐私与元数据策略")
                        .font(.subheadline.weight(.medium))
                    Picker("元数据策略", selection: binding(\.metadataPolicy)) {
                        ForEach(MetadataPolicy.allCases) { policy in
                            Text(policy.displayName).tag(policy)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Divider()

                Toggle(isOn: $autoSaveToPhotos) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("压缩完成后自动保存到相册")
                            .font(.subheadline.weight(.medium))
                        Text("批量压缩结束后一键自动写入系统相册，无需逐张点击")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(.cyan)
            }
        }
    }

    private var emptyStateCard: some View {
        GlassCard {
            VStack(spacing: 14) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 46))
                    .foregroundStyle(.cyan)
                Text("批量智能压缩图片")
                    .font(.title3.bold())
                Text("支持 HEIC / JPEG / PNG 转换、有损质量调节、按长边或百分比缩放、GPS/EXIF 隐私擦除，以及实时分屏画质对比。")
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
                    for img in loadedImages {
                        queueManager.enqueueImage(
                            sourceName: img.fileName,
                            sourceURL: img.url,
                            originalBytes: img.fileSize,
                            settings: settings
                        )
                    }
                    showToast("已将 \(loadedImages.count) 个任务加入队列")
                } label: {
                    Label("加入队列", systemImage: "tray.and.arrow.down.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }

                Button {
                    startBatchCompression()
                } label: {
                    Label("立即压缩 (\(loadedImages.count))", systemImage: "wand.and.stars")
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

    private var batchProgressOverlay: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
            GlassCard {
                VStack(spacing: 14) {
                    ProgressView(
                        value: Double(batchDoneCount),
                        total: Double(max(1, batchTotalCount))
                    )
                    .tint(.cyan)
                    Text("正在压缩图片 \(batchDoneCount) / \(batchTotalCount)…")
                        .font(.subheadline.weight(.medium))
                    Button("取消", role: .destructive) {
                        batchTask?.cancel()
                    }
                    .buttonStyle(.bordered)
                }
                .frame(width: 260)
            }
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<ImageCompressionSettings, Value>) -> Binding<Value> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { newValue in
                settings[keyPath: keyPath] = newValue
                settings.preset = .custom
            }
        )
    }

    private func loadPickedPhotos(_ items: [PhotosPickerItem]) async {
        isLoadingImages = true
        defer { isLoadingImages = false }
        var imported: [ImageMetadata] = []
        for item in items {
            do {
                if let staged = try await item.loadTransferable(type: StagedImageFile.self) {
                    let meta = try MediaInspector.inspectImage(at: staged.url)
                    imported.append(meta)
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        if !imported.isEmpty {
            loadedImages.append(contentsOf: imported)
        }
        selectedPhotoItems.removeAll()
    }

    private func handlePickedFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task {
            isLoadingImages = true
            defer { isLoadingImages = false }
            var imported: [ImageMetadata] = []
            for url in urls {
                do {
                    let meta = try await Task.detached(priority: .userInitiated) {
                        try MediaInspector.inspectImage(at: url)
                    }.value
                    imported.append(meta)
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
            if !imported.isEmpty {
                loadedImages.append(contentsOf: imported)
            }
        }
    }

    private func startBatchCompression() {
        let targets = loadedImages
        guard !targets.isEmpty else { return }
        isCompressingBatch = true
        batchDoneCount = 0
        batchTotalCount = targets.count

        batchTask = Task {
            var outcomes: [ImageCompressionOutcome] = []
            for item in targets {
                if Task.isCancelled { break }
                do {
                    let outURL = try await ImageCompressor.compress(
                        sourceURL: item.url,
                        outputDirectory: FileStaging.outputDirectory,
                        settings: settings
                    )
                    let outBytes = FileStaging.fileSize(at: outURL)
                    var job = CompressionJob(
                        kind: .image,
                        sourceName: item.fileName,
                        sourceURL: item.url,
                        originalBytes: item.fileSize,
                        imageSettings: settings,
                        summaryDescription: settings.shortSummary
                    )
                    job.outputURL = outURL
                    job.outputBytes = outBytes
                    job.status = .completed
                    historyStore.recordCompletion(from: job)

                    outcomes.append(ImageCompressionOutcome(
                        sourceName: item.fileName,
                        originalURL: item.url,
                        originalBytes: item.fileSize,
                        compressedURL: outURL,
                        compressedBytes: outBytes
                    ))
                    batchDoneCount += 1
                } catch is CancellationError {
                    break
                } catch {
                    errorMessage = error.localizedDescription
                }
            }

            var initialStatus: String?
            if autoSaveToPhotos && !outcomes.isEmpty {
                do {
                    let count = try await PhotoLibrarySaver.saveImages(at: outcomes.map(\.compressedURL))
                    initialStatus = "已自动批量保存 \(count) 张图片到系统相册"
                } catch {
                    initialStatus = error.localizedDescription
                }
            }

            isCompressingBatch = false
            if !outcomes.isEmpty {
                resultBundle = ResultBundle(outcomes: outcomes, initialSaveStatus: initialStatus)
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

private struct AsyncThumbnailView: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.15)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .task(id: url) {
            image = await Task.detached(priority: .utility) {
                guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                let opts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 220
                ]
                guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
                return UIImage(cgImage: cg)
            }.value
        }
    }
}
