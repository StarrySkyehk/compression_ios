import Foundation
import CoreGraphics

enum FormattingHelpers {
    static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: max(0, bytes))
    }

    static func formatDuration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    static func formatBitrate(_ bitsPerSecond: Int) -> String {
        let safe = max(0, bitsPerSecond)
        if safe >= 1_000_000 {
            let mbps = Double(safe) / 1_000_000.0
            return String(format: "%.1f Mbps", mbps)
        } else {
            let kbps = Double(safe) / 1_000.0
            return String(format: "%.0f kbps", kbps)
        }
    }

    static func savingsRatio(original: Int64, compressed: Int64) -> Double {
        guard original > 0 else { return 0 }
        let diff = Double(original - compressed)
        return diff / Double(original)
    }

    static func savingsSummary(original: Int64, compressed: Int64) -> String {
        let ratio = savingsRatio(original: original, compressed: compressed)
        let percent = Int((ratio * 100.0).rounded())
        if percent >= 0 {
            return "节省 \(percent)%"
        } else {
            return "增大 \(abs(percent))%"
        }
    }

    /// Rounds a pixel dimension down/nearest to an even integer >= 2 for hardware video encoders.
    static func evenDimension(_ value: CGFloat) -> Int {
        let rounded = Int(value.rounded())
        let clamped = max(2, rounded)
        return clamped % 2 == 0 ? clamped : max(2, clamped - 1)
    }

    static func evenSize(_ size: CGSize) -> CGSize {
        CGSize(width: evenDimension(size.width), height: evenDimension(size.height))
    }
}
