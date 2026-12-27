import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum MediaContentTypes {
    static let video: [UTType] = {
        var types: [UTType] = [
            .movie,
            .video,
            .mpeg4Movie,
            .quickTimeMovie,
            .avi,
            .mpeg,
            .mpeg2Video,
            .mpeg2TransportStream
        ]
        for identifier in [
            "com.apple.m4v-video",
            "public.3gpp",
            "public.3gpp2",
            "public.windows-media-wmv",
            "org.matroska.mkv",
            "org.webmproject.webm"
        ] {
            if let type = UTType(identifier), !types.contains(type) {
                types.append(type)
            }
        }
        return types
    }()

    static let image: [UTType] = {
        var types: [UTType] = [
            .image,
            .heic,
            .heif,
            .jpeg,
            .png,
            .webP,
            .tiff,
            .gif,
            .bmp,
            .rawImage
        ]
        for identifier in ["public.avif"] {
            if let type = UTType(identifier), !types.contains(type) {
                types.append(type)
            }
        }
        return types
    }()
}

struct DocumentPickerSheet: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let allowsMultipleSelection: Bool
    let onPick: ([URL]) -> Void
    let onCancel: (() -> Void)?

    init(
        contentTypes: [UTType],
        allowsMultipleSelection: Bool = false,
        onPick: @escaping ([URL]) -> Void,
        onCancel: (() -> Void)? = nil
    ) {
        self.contentTypes = contentTypes
        self.allowsMultipleSelection = allowsMultipleSelection
        self.onPick = onPick
        self.onCancel = onCancel
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // Use asCopy: true so iOS downloads/copies unopened cloud and external files
        // directly into the app's sandbox instead of failing in-place security-scope checks.
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: contentTypes,
            asCopy: true
        )
        picker.allowsMultipleSelection = allowsMultipleSelection
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {
        uiViewController.allowsMultipleSelection = allowsMultipleSelection
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: DocumentPickerSheet

        init(_ parent: DocumentPickerSheet) {
            self.parent = parent
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            var stagedURLs: [URL] = []
            for url in urls {
                if let staged = try? FileStaging.claimPickedFile(from: url) {
                    stagedURLs.append(staged)
                } else {
                    stagedURLs.append(url)
                }
            }
            parent.onPick(stagedURLs)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onCancel?()
        }
    }
}
