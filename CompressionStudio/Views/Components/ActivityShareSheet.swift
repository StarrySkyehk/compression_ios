import SwiftUI
import UIKit

struct ShareableURL: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareableBatch: Identifiable {
    let id = UUID()
    let urls: [URL]
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
