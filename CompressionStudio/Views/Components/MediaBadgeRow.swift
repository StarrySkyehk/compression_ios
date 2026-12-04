import SwiftUI

struct MediaBadge: Identifiable {
    let id = UUID()
    let text: String
    let tint: Color
}

struct MediaBadgeRow: View {
    let badges: [MediaBadge]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(badges) { badge in
                    Text(badge.text)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(badge.tint.opacity(0.16), in: Capsule())
                        .foregroundStyle(badge.tint)
                }
            }
        }
    }
}
