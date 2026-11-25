import SwiftUI
import TrackrKit

/// One message or comment, flat on the panel: avatar, bold name, an
/// optional role ("Customer") in grey, a compact age, the markdown body.
/// Internal notes sit in a soft accent box labelled "Internal", so they're
/// never mistaken for a reply the customer sees.
struct MessageRow: View {
    let author: API.DisplayUser?
    var role: LocalizedStringKey?
    let timestamp: String?
    let text: String
    var isInternal = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                AvatarView(user: author, size: 26)
                Text(author?.name ?? "Unknown").font(.subheadline.weight(.semibold))
                if isInternal {
                    Label("Internal", systemImage: "lock")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.brand.mix(with: .black, by: 0.2))
                } else if let role {
                    Text(role).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                RelativeTime(timestamp: timestamp, style: .compact)
            }
            MarkdownText(text)
                .textSelection(.enabled)
        }
        .padding(.vertical, isInternal ? 14 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if isInternal {
                // Bleeds past the text column so the text stays aligned with
                // the rows above.
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.brand.opacity(0.08))
                    .padding(.horizontal, -14)
            }
        }
    }
}
