import SwiftUI

@main
struct CompressionStudioApp: App {
    @State private var historyStore = HistoryStore()
    @State private var queueManager = QueueManager()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(historyStore)
                .environment(queueManager)
                .onAppear {
                    queueManager.attachHistoryStore(historyStore)
                }
        }
    }
}
