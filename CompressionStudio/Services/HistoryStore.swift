import Foundation
import Observation

@MainActor
@Observable
final class HistoryStore {
    private(set) var records: [HistoryRecord] = []

    private let historyFileURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.historyFileURL = docs.appendingPathComponent("history.json")
        load()
    }

    var totalOriginalBytes: Int64 {
        records.reduce(0) { $0 + $1.originalBytes }
    }

    var totalCompressedBytes: Int64 {
        records.reduce(0) { $0 + $1.compressedBytes }
    }

    var totalSavedBytes: Int64 {
        max(0, totalOriginalBytes - totalCompressedBytes)
    }

    var averageSavingsPercent: Int {
        guard totalOriginalBytes > 0 else { return 0 }
        let ratio = FormattingHelpers.savingsRatio(original: totalOriginalBytes, compressed: totalCompressedBytes)
        return max(0, Int((ratio * 100.0).rounded()))
    }

    func recordCompletion(from job: CompressionJob) {
        guard let outputURL = job.outputURL, let outputBytes = job.outputBytes else { return }
        let record = HistoryRecord(
            id: job.id,
            kind: job.kind,
            fileName: job.sourceName,
            outputFileName: outputURL.lastPathComponent,
            originalBytes: job.originalBytes,
            compressedBytes: outputBytes,
            summaryDescription: job.summaryDescription,
            createdAt: Date()
        )
        records.insert(record, at: 0)
        save()
    }

    func outputURL(for record: HistoryRecord) -> URL? {
        let url = FileStaging.outputDirectory.appendingPathComponent(record.outputFileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func deleteRecord(_ record: HistoryRecord) {
        if let url = outputURL(for: record) {
            try? FileManager.default.removeItem(at: url)
        }
        records.removeAll { $0.id == record.id }
        save()
    }

    func clearAllHistory() {
        for record in records {
            if let url = outputURL(for: record) {
                try? FileManager.default.removeItem(at: url)
            }
        }
        records.removeAll()
        save()
    }

    func clearTempCache() {
        FileStaging.clearStagingCache()
    }

    private func load() {
        guard let data = try? Data(contentsOf: historyFileURL) else { return }
        if let decoded = try? JSONDecoder().decode([HistoryRecord].self, from: data) {
            self.records = decoded
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        try? data.write(to: historyFileURL, options: .atomic)
    }
}
