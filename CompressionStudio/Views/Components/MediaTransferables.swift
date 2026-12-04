import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct StagedVideoFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { item in
            SentTransferredFile(item.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let staged = try FileStaging.copyToStaging(from: received.file, preferredExtension: ext)
            return StagedVideoFile(url: staged)
        }
    }
}

struct StagedImageFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .image) { item in
            SentTransferredFile(item.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "jpg" : received.file.pathExtension
            let staged = try FileStaging.copyToStaging(from: received.file, preferredExtension: ext)
            return StagedImageFile(url: staged)
        }
    }
}
