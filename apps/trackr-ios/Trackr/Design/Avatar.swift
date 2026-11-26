import SwiftUI
import TrackrKit

/// Initials on a pastel of the user's color.
struct Avatar: View {
    let user: API.DisplayUser?
    var size: CGFloat = 26

    var body: some View {
        Circle()
            .fill(Color.pastel(css: user?.color))
            .frame(width: size, height: size)
            .overlay {
                Text(Format.initials(user?.name))
                    .font(.geist(size * 0.38, .semibold))
                    .foregroundStyle(Palette.ink.opacity(0.78))
                    .minimumScaleFactor(0.6)
            }
            .accessibilityLabel(user?.name ?? "Unbekannt")
    }
}

/// Overlapping avatars (a task's assignees), ringed in the card color.
struct AvatarStack: View {
    let users: [API.DisplayUser?]
    var size: CGFloat = 26
    var ring: Color = Palette.card
    /// Faces shown before the rest collapse into "+n".
    var limit = 3

    var body: some View {
        HStack(spacing: -size * 0.32) {
            ForEach(Array(users.prefix(limit).enumerated()), id: \.offset) { index, user in
                Avatar(user: user, size: size)
                    .padding(1.5)
                    .background(ring, in: .circle)
                    .zIndex(Double(3 - index))
            }
            if users.count > limit {
                Text("+\(users.count - limit)")
                    .font(.geist(size * 0.36, .semibold))
                    .foregroundStyle(Palette.secondary)
                    .frame(width: size, height: size)
                    .background(Palette.fill, in: .circle)
                    .padding(1.5)
                    .background(ring, in: .circle)
            }
        }
    }
}

/// The trackr mark: four lime bars. While `isLive` (a timer runs) they
/// sway like a level meter.
struct LogoMark: View {
    var isLive = false
    var height: CGFloat = 20

    private let rest: [CGFloat] = [0.55, 0.85, 1, 0.7]

    var body: some View {
        TimelineView(.animation(paused: !isLive)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: height * 0.14) {
                ForEach(0 ..< 4) { i in
                    let wave = isLive ? 0.25 * sin(t * 3.4 + Double(i) * 1.3) : 0
                    Capsule()
                        .fill(i == 2 ? Palette.limeDeep : Palette.lime)
                        .frame(width: height * 0.16, height: height * max(0.3, min(1, rest[i] + wave)))
                }
            }
            .frame(height: height, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}
