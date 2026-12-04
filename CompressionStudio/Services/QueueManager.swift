import Foundation
import Observation

@MainActor
@Observable
final class QueueManager {
    private(set) var jobs: [CompressionJob] = []
    private var activeTask: Task<Void, Never>?
    private var activeJobID: UUID?
    private weak var historyStore: HistoryStore?

    init(historyStore: HistoryStore? = nil) {
        self.historyStore = historyStore
    }

    func attachHistoryStore(_ store: HistoryStore) {
        self.historyStore = store
    }

    var activeBadgeCount: Int {
        jobs.filter { !$0.status.isTerminal }.count
    }

    var runningJob: CompressionJob? {
        jobs.first { $0.status.isRunning }
    }

    var pendingJobs: [CompressionJob] {
        jobs.filter { $0.status == .pending }
    }

    var finishedJobs: [CompressionJob] {
        jobs.filter { $0.status.isTerminal }
    }

    @discardableResult
    func enqueueVideo(
        sourceName: String,
        sourceURL: URL,
        originalBytes: Int64,
        settings: VideoCompressionSettings
    ) -> CompressionJob {
        let job = CompressionJob(
            kind: .video,
            sourceName: sourceName,
            sourceURL: sourceURL,
            originalBytes: originalBytes,
            videoSettings: settings,
            summaryDescription: settings.shortSummary
        )
        jobs.insert(job, at: 0)
        startProcessingIfNeeded()
        return job
    }

    @discardableResult
    func enqueueImage(
        sourceName: String,
        sourceURL: URL,
        originalBytes: Int64,
        settings: ImageCompressionSettings
    ) -> CompressionJob {
        let job = CompressionJob(
            kind: .image,
            sourceName: sourceName,
            sourceURL: sourceURL,
            originalBytes: originalBytes,
            imageSettings: settings,
            summaryDescription: settings.shortSummary
        )
        jobs.insert(job, at: 0)
        startProcessingIfNeeded()
        return job
    }

    func cancelJob(id: UUID) {
        if activeJobID == id {
            activeTask?.cancel()
            activeTask = nil
            activeJobID = nil
        }
        if let idx = jobs.firstIndex(where: { $0.id == id }) {
            jobs[idx].status = .cancelled
            jobs[idx].finishedAt = Date()
        }
        startProcessingIfNeeded()
    }

    func retryJob(id: UUID) {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[idx].status = .pending
        jobs[idx].outputURL = nil
        jobs[idx].outputBytes = nil
        jobs[idx].finishedAt = nil
        startProcessingIfNeeded()
    }

    func removeJob(id: UUID) {
        if activeJobID == id {
            cancelJob(id: id)
        }
        jobs.removeAll { $0.id == id }
    }

    func clearFinished() {
        jobs.removeAll { $0.status.isTerminal }
    }

    private func startProcessingIfNeeded() {
        guard activeTask == nil else { return }
        // Process oldest pending job first (bottom of list since we insert at 0)
        guard let nextJob = jobs.last(where: { $0.status == .pending }) else { return }
        activeJobID = nextJob.id

        activeTask = Task { [weak self] in
            guard let self else { return }
            await self.runJob(nextJob)
            self.activeTask = nil
            self.activeJobID = nil
            self.startProcessingIfNeeded()
        }
    }

    private func runJob(_ job: CompressionJob) async {
        updateJob(id: job.id) {
            $0.status = .running(progress: 0.02, stage: "准备中…")
        }

        do {
            let outputURL: URL
            switch job.kind {
            case .video:
                guard let settings = job.videoSettings else {
                    throw VideoCompressionError.failedToCreateComposition
                }
                outputURL = try await VideoCompressor.compress(
                    sourceURL: job.sourceURL,
                    outputDirectory: FileStaging.outputDirectory,
                    settings: settings
                ) { [weak self] progress, stage in
                    Task { @MainActor [weak self] in
                        self?.updateJob(id: job.id) {
                            if case .running = $0.status {
                                $0.status = .running(progress: progress, stage: stage)
                            }
                        }
                    }
                }
            case .image:
                guard let settings = job.imageSettings else {
                    throw ImageCompressionError.invalidSource
                }
                updateJob(id: job.id) {
                    $0.status = .running(progress: 0.4, stage: "正在压缩图片…")
                }
                outputURL = try await ImageCompressor.compress(
                    sourceURL: job.sourceURL,
                    outputDirectory: FileStaging.outputDirectory,
                    settings: settings
                )
            }

            let outSize = FileStaging.fileSize(at: outputURL)
            updateJob(id: job.id) {
                $0.outputURL = outputURL
                $0.outputBytes = outSize
                $0.status = .completed
                $0.finishedAt = Date()
            }
            if let completedJob = jobs.first(where: { $0.id == job.id }) {
                historyStore?.recordCompletion(from: completedJob)
            }
        } catch is CancellationError {
            updateJob(id: job.id) {
                $0.status = .cancelled
                $0.finishedAt = Date()
            }
        } catch let err as VideoCompressionError where err == .cancelled {
            updateJob(id: job.id) {
                $0.status = .cancelled
                $0.finishedAt = Date()
            }
        } catch {
            updateJob(id: job.id) {
                $0.status = .failed(error.localizedDescription)
                $0.finishedAt = Date()
            }
        }
    }

    private func updateJob(id: UUID, mutate: (inout CompressionJob) -> Void) {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return }
        mutate(&jobs[idx])
    }
}

private extension VideoCompressionError {
    static func == (lhs: VideoCompressionError, rhs: VideoCompressionError) -> Bool {
        switch (lhs, rhs) {
        case (.cancelled, .cancelled): return true
        default: return false
        }
    }
}
