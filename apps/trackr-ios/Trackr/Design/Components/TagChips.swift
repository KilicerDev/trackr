import SwiftUI

/// Tags as tinted capsules; with a `limit`, the rest collapse to "+N".
/// `.compact` for cards and rows, `.pill` to sit next to the MenuPills in
/// a detail header (same height).
struct TagChips: View {
    enum Size { case compact, pill }

    let tags: [String]
    var limit: Int?
    var size: Size = .compact

    var body: some View {
        let shown = limit.map { Array(tags.prefix($0)) } ?? tags
        HStack(spacing: size == .pill ? 8 : 5) {
            ForEach(shown, id: \.self) { tag in
                Text(tag)
                    .font(size == .pill ? .subheadline.weight(.medium) : .caption2.weight(.medium))
                    .lineLimit(1)
                    .padding(.horizontal, size == .pill ? 12 : 7)
                    .padding(.vertical, size == .pill ? 7 : 2)
                    .background(Color.accentColor.opacity(size == .pill ? 0.14 : 0.12), in: .capsule)
                    // A darker shade of the accent reads better as text on its wash.
                    .foregroundStyle(size == .pill ? Color.accentColor.mix(with: .black, by: 0.25) : .accentColor)
            }
            if tags.count > shown.count {
                Text("+\(tags.count - shown.count)")
                    .font(.mono(size == .pill ? .subheadline : .caption2))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
