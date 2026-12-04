import SwiftUI

struct RootTabView: View {
    @Environment(QueueManager.self) private var queueManager
    @State private var selectedTab: Int = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("影片", systemImage: "film.stack", value: 0) {
                VideoWorkspaceView(switchToQueueTab: { selectedTab = 2 })
            }

            Tab("图片", systemImage: "photo.stack", value: 1) {
                ImageWorkspaceView(switchToQueueTab: { selectedTab = 2 })
            }

            Tab("队列", systemImage: "tray.full", value: 2) {
                QueueView()
            }
            .badge(queueManager.activeBadgeCount)

            Tab("统计", systemImage: "chart.bar.doc.horizontal", value: 3) {
                HistoryView()
            }
        }
        .tint(.cyan)
    }
}
