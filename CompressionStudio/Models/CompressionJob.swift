import Foundation

enum MediaKind: String, Codable, Sendable {
    case video
    case image

    var displayName: String {
        switch self {
        case .video: return "影片"
        case .image: return "图片"
        }
    }
}

enum JobStatus: Equatable, Sendable {
    case pending
    case running(progress: Double, stage: String)
    case completed
    case failed(String)
    case cancelled

    var isTerminal: Bool {
        switch self {
        case .completed, .failed, .cancelled: return true
        case .pending, .running: return false
        }
    }

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }
}

struct CompressionJob: Identifiable, Sendable {
    let id: UUID
    let kind: MediaKind
    let sourceName: String
    let sourceURL: URL
    let originalBytes: Int64
    var outputURL: URL?
    var outputBytes: Int64?
    var status: JobStatus
    let createdAt: Date
    var finishedAt: Date?
    let videoSettings: VideoCompressionSettings?
    let imageSettings: ImageCompressionSettings?
    let summaryDescription: String

    init(
        id: UUID = UUID(),
        kind: MediaKind,
        sourceName: String,
        sourceURL: URL,
        originalBytes: Int64,
        videoSettings: VideoCompressionSettings? = nil,
        imageSettings: ImageCompressionSettings? = nil,
        summaryDescription: String
    ) {
        self.id = id
        self.kind = kind
        self.sourceName = sourceName
        self.sourceURL = sourceURL
        self.originalBytes = originalBytes
        self.outputURL = nil
        self.outputBytes = nil
        self.status = .pending
        self.createdAt = Date()
        self.finishedAt = nil
        self.videoSettings = videoSettings
        self.imageSettings = imageSettings
        self.summaryDescription = summaryDescription
    }
}

struct HistoryRecord: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let kind: MediaKind
    let fileName: String
    let outputFileName: String
    let originalBytes: Int64
    let compressedBytes: Int64
    let summaryDescription: String
    let createdAt: Date

    var savedBytes: Int64 {
        originalBytes - compressedBytes
    }
}
