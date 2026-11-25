import SwiftUI

/// Tags as capsules; with a `limit`, the rest collapse to "+N".
///   • `.compact`: small accent-wash chips for cards and rows
///   • `.pill`: same, at pill height
///   • `.neutral`: grey chips with plain text (detail panel)
struct TagChips: View {
    enum Size { case compact, pill, neutral }

    let tags: [String]
    var limit: Int?
    var size: Size = .compact

    var body: some View {
        let shown = limit.map { Array(tags.prefix($0)) } ?? tags
        HStack(spacing: size == .compact ? 5 : 6) {
            ForEach(shown, id: \.self) { tag in
                chip(tag)
            }
            if tags.count > shown.count {
                Text("+\(tags.count - shown.count)")
                    .font(.mono(size == .compact ? .caption2 : .subheadline))
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func chip(_ tag: String) -> some View {
        switch size {
        case .compact:
            Text(tag)
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.brand.opacity(0.12), in: .capsule)
                .foregroundStyle(Color.brand)
        case .pill:
            Text(tag)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.brand.opacity(0.14), in: .capsule)
                // A darker shade of the accent reads better as text on its wash.
                .foregroundStyle(Color.brand.mix(with: .black, by: 0.25))
        case .neutral:
            Text(tag)
                .font(.subheadline)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color(.systemGray6), in: .capsule)
                .foregroundStyle(.primary)
        }
    }
}
