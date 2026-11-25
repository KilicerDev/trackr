//
//  The signed-in shell — one declaration for every device:
//
//    • iPhone, folded Duo: bottom tab bar
//    • iPad portrait / narrower windows: the same bottom tab bar — iPadOS
//      would float it at the top, where it collides with each screen's
//      toolbar (search, view options)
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

    /// Narrower regular-width windows get the bottom tab bar.
    private static let sidebarMinWidth: CGFloat = 1100

    var body: some View {
        GeometryReader { geometry in
            tabs.environment(\.horizontalSizeClass, tabBarSizeClass(width: geometry.size.width))
        }
        .task { await workspace.refresh() }
        .onChange(of: visibleSections) {
            if !visibleSections.contains(selection) { selection = .inbox }
        }
    }

    /// Compact makes UIKit draw the iPhone-style bottom bar; screens get the
    /// real size class back in `screen(for:)`.
    private func tabBarSizeClass(width: CGFloat) -> UserInterfaceSizeClass? {
        sizeClass == .regular && width >= Self.sidebarMinWidth ? .regular : .compact
    }

    private var tabs: some View {
        TabView(selection: $selection) {
            ForEach(sections(in: .primary)) { tab(for: $0) }

            // iPadOS lists ungrouped tabs above all sections, so everything
            // after the primary tabs lives in this section.
            TabSection("Workspace") {
                ForEach(sections(in: .workspace)) { tab(for: $0) }
            }

            Tab(value: AppSection.search, role: .search) {
                screen(for: .search)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        // Wide iPad windows open with the sidebar rather than the top bar.
        .defaultAdaptableTabBarPlacement(.sidebar)
        // The bottom bar shrinks while scrolling the board/list.
        .tabBarMinimizeBehavior(.onScrollDown)
    }

    private func tab(for section: AppSection) -> some TabContent<AppSection> {
        Tab(section.title, systemImage: section.systemImage, value: section) {
            screen(for: section)
        }
        .badge(section == .inbox ? workspace.me?.unreadCount ?? 0 : 0)
    }

    private func screen(for section: AppSection) -> some View {
        SectionScreen(section: section)
            .environment(\.horizontalSizeClass, sizeClass)
    }

    private var visibleSections: [AppSection] {
        AppSection.allCases.filter { $0.isVisible(for: workspace.me?.capabilities.surfaces) }
    }

    private func sections(in group: AppSection.Group) -> [AppSection] {
        visibleSections.filter { $0.group == group }
    }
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
