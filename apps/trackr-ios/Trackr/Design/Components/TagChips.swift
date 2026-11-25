import SwiftUI

/// Tags as small tinted capsules; with a `limit`, the rest collapse to "+N".
struct TagChips: View {
    let tags: [String]
    var limit: Int?

    var body: some View {
        let shown = limit.map { Array(tags.prefix($0)) } ?? tags
        HStack(spacing: 5) {
            ForEach(shown, id: \.self) { tag in
                Text(tag)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(.tint.opacity(0.12), in: .capsule)
                    .foregroundStyle(.tint)
            }
            if tags.count > shown.count {
                Text("+\(tags.count - shown.count)")
                    .font(.mono(.caption2))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
