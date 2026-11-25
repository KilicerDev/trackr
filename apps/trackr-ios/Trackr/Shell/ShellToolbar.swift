import SwiftUI

/// "Show the sidebar" — set by the shell while the sidebar is hidden on a
/// wide iPad window. Always compares equal: it's a stable intent, so
/// passing it down never invalidates the screens (a bare closure in the
/// environment would, on every update).
struct ShowSidebarAction: Equatable {
    let perform: () -> Void

    func callAsFunction() { perform() }

    static func == (_: Self, _: Self) -> Bool { true }
}

extension EnvironmentValues {
    @Entry var showSidebar: ShowSidebarAction?
    /// Height of the floating bottom tab bar where it overlaps panels that
    /// don't get its safe area (the iPad inspector); 0 elsewhere. Use it as
    /// plain padding on bottom-pinned controls (a composer) — never as the
    /// inspector's safe area: changing that makes the tab view and the
    /// inspector re-lay each other out endlessly.
    @Entry var floatingTabBarInset: CGFloat = 0
}

extension View {
    /// Shell controls inside a screen's own toolbar row — currently the
    /// "show sidebar" button, so bringing the sidebar back never adds a
    /// second bar above the screen. Apply inside the screen's
    /// NavigationStack.
    func shellToolbar() -> some View {
        modifier(ShellToolbar())
    }
}

private struct ShellToolbar: ViewModifier {
    @Environment(\.showSidebar) private var showSidebar

    func body(content: Content) -> some View {
        content.toolbar {
            if let showSidebar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Show Sidebar", systemImage: "sidebar.left") { showSidebar() }
                }
            }
        }
    }
}
