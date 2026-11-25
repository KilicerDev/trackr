//
//  The signed-in shell — one declaration for every device:
//
//    • iPhone, folded Duo: bottom tab bar
//    • iPad portrait / narrower windows: the same bottom tab bar — iPadOS
//      would float it at the top, where it collides with each screen's
//      toolbar (view options, search)
//    • iPad landscape / wide windows: sidebar (its button still switches to
//      the floating top bar, which has room there)
//
//  The tab bar placement is chosen by width only; the screens inside always
//  get the real size class, so the board, inspector and split views keep
//  their regular-width layouts on iPad. No device checks anywhere.
//

import SwiftUI
import TrackrKit

struct AppShell: View {
    @Environment(Workspace.self) private var workspace
    @SceneStorage("shell.section") private var selection: AppSection = .inbox
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase

    /// Narrower regular-width windows get the bottom tab bar.
    private static let sidebarMinWidth: CGFloat = 1100
    private static let floatingTabBarHeight: CGFloat = 72

    var body: some View {
        GeometryReader { geometry in
            tabs(width: geometry.size.width)
                .environment(\.horizontalSizeClass, tabBarSizeClass(width: geometry.size.width))
        }
        .task { await workspace.refresh() }
        // Live updates only while the app is in front; the connection closes
        // in the background and when this workspace's shell goes away
        // (sign-out, switching servers).
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active { workspace.startLiveUpdates() } else { workspace.stopLiveUpdates() }
        }
        .onDisappear { workspace.stopLiveUpdates() }
        .onChange(of: visibleSections) {
            if !visibleSections.contains(selection) { selection = .inbox }
        }
    }

    /// Compact makes UIKit draw the iPhone-style bottom bar; screens get the
    /// real size class back in `screen(for:)`.
    private func tabBarSizeClass(width: CGFloat) -> UserInterfaceSizeClass? {
        sizeClass == .regular && width >= Self.sidebarMinWidth ? .regular : .compact
    }

    private func tabs(width: CGFloat) -> some View {
        // iPad with the bottom bar: it floats across the inspector without
        // giving it a safe area. iPhone shows details as sheets above it.
        let inset = sizeClass == .regular && width < Self.sidebarMinWidth ? Self.floatingTabBarHeight : 0
        return TabView(selection: $selection) {
            ForEach(sections(in: .primary)) { tab(for: $0, inset: inset) }

            // iPadOS lists ungrouped tabs above all sections, so everything
            // after the primary tabs lives in this section.
            TabSection("Workspace") {
                ForEach(sections(in: .workspace)) { tab(for: $0, inset: inset) }
            }

        }
        .tabViewStyle(.sidebarAdaptable)
        // Wide iPad windows open with the sidebar rather than the top bar.
        .defaultAdaptableTabBarPlacement(.sidebar)
        // The bottom bar shrinks while scrolling the board/list.
        .tabBarMinimizeBehavior(.onScrollDown)
    }

    private func tab(for section: AppSection, inset: CGFloat) -> some TabContent<AppSection> {
        Tab(section.title, systemImage: section.systemImage, value: section) {
            screen(for: section)
                .environment(\.floatingTabBarInset, inset)
        }
        .badge(section == .inbox ? workspace.me?.unreadCount ?? 0 : 0)
    }

    private func screen(for section: AppSection) -> some View {
        SectionScreen(section: section)
            .environment(\.horizontalSizeClass, sizeClass)
            .environment(\.isWideWindow, sizeClass == .regular)
    }

    private var visibleSections: [AppSection] {
        AppSection.allCases.filter { $0.isVisible(for: workspace.me?.capabilities.surfaces) }
    }

    private func sections(in group: AppSection.Group) -> [AppSection] {
        visibleSections.filter { $0.group == group }
    }
}

extension EnvironmentValues {
    /// Whether the app window is wide (iPad, unfolded Duo). Unlike the size
    /// class it stays true inside sheets and inspectors, which report
    /// compact for their own narrow width.
    @Entry var isWideWindow = false

    /// How far the iPad's floating bottom tab bar reaches into panels that
    /// don't get its safe area (the inspector); 0 elsewhere. Use it as plain
    /// padding on bottom-pinned controls (a composer) — never as the
    /// inspector's safe area: changing that makes the tab view and the
    /// inspector re-lay each other out endlessly.
    @Entry var floatingTabBarInset: CGFloat = 0
}

/// Maps a section to its screen. Sections without a real screen yet show
/// the placeholder — replace the case when a feature lands.
private struct SectionScreen: View {
    let section: AppSection

    var body: some View {
        switch section {
        case .tasks:
            TasksScreen()
        case .tickets:
            TicketsScreen()
        case .settings:
            SettingsView()
        default:
            SectionPlaceholder(section: section)
        }
    }
}

#Preview {
    // No server behind it: /me fails, so every section is visible.
    AppShell()
        .environment(AuthSession())
        .environment(Workspace(client: APIClient(baseURL: URL(string: "http://localhost")!, token: nil)))
}
