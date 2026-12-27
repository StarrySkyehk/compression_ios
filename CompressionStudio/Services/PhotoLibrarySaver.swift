import Foundation
import Photos

enum PhotoLibraryError: LocalizedError {
    case permissionDenied
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "未获得相册写入权限，请在系统设置中允许访问相册"
        case .saveFailed(let detail):
            return "保存到相册失败: \(detail)"
        }
    }
}

enum PhotoLibrarySaver {
    static func saveImage(at url: URL) async throws {
        try await ensureAuthorization()
        try await performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, fileURL: url, options: nil)
        }
    }

    static func saveImages(at urls: [URL]) async throws -> Int {
        guard !urls.isEmpty else { return 0 }
        try await ensureAuthorization()
        for chunk in chunked(urls, size: 20) {
            try await performChanges {
                for url in chunk {
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .photo, fileURL: url, options: nil)
                }
            }
        }
        return urls.count
    }

    static func saveMediaBatch(_ items: [(kind: MediaKind, url: URL)]) async throws -> Int {
        guard !items.isEmpty else { return 0 }
        try await ensureAuthorization()
        for chunk in chunked(items, size: 20) {
            try await performChanges {
                for item in chunk {
                    let request = PHAssetCreationRequest.forAsset()
                    let resourceType: PHAssetResourceType = item.kind == .video ? .video : .photo
                    request.addResource(with: resourceType, fileURL: item.url, options: nil)
                }
            }
        }
        return items.count
    }

    static func chunked<T>(_ items: [T], size: Int = 20) -> [[T]] {
        guard size > 0, !items.isEmpty else { return [] }
        return stride(from: 0, to: items.count, by: size).map {
            Array(items[$0..<min($0 + size, items.count)])
        }
    }

    static func saveVideo(at url: URL) async throws {
        try await ensureAuthorization()
        try await performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .video, fileURL: url, options: nil)
        }
    }

    static func saveVideos(at urls: [URL]) async throws -> Int {
        guard !urls.isEmpty else { return 0 }
        try await ensureAuthorization()
        for chunk in chunked(urls, size: 20) {
            try await performChanges {
                for url in chunk {
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .video, fileURL: url, options: nil)
                }
            }
        }
        return urls.count
    }

    private static func ensureAuthorization() async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw PhotoLibraryError.permissionDenied
        }
    }

    private static func performChanges(_ block: @escaping @Sendable () -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges(block) { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(
                        throwing: PhotoLibraryError.saveFailed(error?.localizedDescription ?? "未知错误")
                    )
                }
            }
        }
    }
}
