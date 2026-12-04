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

    static func saveVideo(at url: URL) async throws {
        try await ensureAuthorization()
        try await performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .video, fileURL: url, options: nil)
        }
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
