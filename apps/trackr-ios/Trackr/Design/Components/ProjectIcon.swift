import SwiftUI
import TrackrKit

/// Web ProjectIcon parity: rounded tile in the project color (soft diagonal
/// gradient) with its single-character icon. Looks the project up by key in
/// the workspace; unknown keys get a neutral tile with the key's first letter.
struct ProjectIcon: View {
    @Environment(Workspace.self) private var workspace
    let key: String
    var size: CGFloat = 20

    var body: some View {
        let project = workspace.projects.project(key: key)
        let color = Color(css: project?.color, fallback: Color(hex: 0x7C7C84))
        RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
            .fill(LinearGradient(
                colors: [color, color.mix(with: .black, by: 0.3)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ))
            .frame(width: size, height: size)
            .overlay {
                Text(project?.icon ?? String(key.prefix(1)))
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityLabel(project?.name ?? key)
    }
}
