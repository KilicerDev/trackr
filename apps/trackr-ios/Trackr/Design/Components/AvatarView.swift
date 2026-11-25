import SwiftUI
import TrackrKit

/// Initials on the user's server color.
struct AvatarView: View {
    let user: API.DisplayUser?
    var size: CGFloat = 22

    var body: some View {
        Circle()
            .fill(Color(css: user?.color))
            .frame(width: size, height: size)
            .overlay {
                Text(initials)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityLabel(user?.name ?? "Unknown user")
    }

    private var initials: String {
        let parts = (user?.name ?? "?").split(separator: " ")
        return parts.prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }
}

/// Overlapping avatars, e.g. a task's assignees.
struct AvatarStack: View {
    let users: [API.DisplayUser?]
    var size: CGFloat = 22

    var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(Array(users.prefix(3).enumerated()), id: \.offset) { _, user in
                AvatarView(user: user, size: size)
                    .overlay(Circle().stroke(.background, lineWidth: 1.5))
            }
        }
    }
}
