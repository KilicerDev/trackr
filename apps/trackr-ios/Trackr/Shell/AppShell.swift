//
//  The signed-in shell. The top of every screen is always exactly one
//  toolbar row — the tab bar never sits up there, because iPadOS' floating
//  top tab bar shares that row with each screen's toolbar (search, view
//  options) and makes it jump whenever space changes:
//
//    • iPhone, folded Duo, iPad portrait, narrower windows:
//      bottom tab bar
//    • wide iPad windows (landscape): sidebar; hide it and the sections
//      move into the same bottom tab bar
//
//  Placement is chosen by width only; the screens always get the real size
//  class, so boards, inspectors and lists keep their iPad layouts.
//

import SwiftUI
import TrackrKit

struct AppShell: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.horizontalSizeClass) private var sizeClass
    @SceneStorage("shell.section") private var selection: AppSection = .inbox
    @SceneStorage("shell.sidebarVisible") private var sidebarVisible = true

    /// Narrower windows get the bottom tab bar instead of the sidebar.
    private static let sidebarMinWidth: CGFloat = 1100

    var body: some View {
        GeometryReader { geometry in
            if sizeClass == .regular, geometry.size.width >= Self.sidebarMinWidth {
                if sidebarVisible {
                    sidebarShell
                } else {
                    // Wide: the centered bar clears the inspector.
                    tabShell(barOverlapsInspector: false)
                        .environment(\.showSidebar, ShowSidebarAction { [sidebar = $sidebarVisible] in
                            withAnimation { sidebar.wrappedValue = true }
                        })
                }
            } else {
                // iPad portrait: the bar reaches under the inspector.
                tabShell(barOverlapsInspector: sizeClass == .regular)
            }
        }
        .task { await workspace.refresh() }
        .onChange(of: visibleSections) {
            if !visibleSections.contains(selection) { selection = .inbox }
        }
    }

    // MARK: - Sidebar (wide windows)

    /// A plain column next to the screen, not a NavigationSplitView: the
    /// split view takes over the screens' toolbars (and their inspectors'),
    /// so with it the board's title and buttons jumped into its bar.
    /// Hiding the sidebar switches to the bottom-bar shell; the screens then
    /// offer "show sidebar" in their toolbar (shellToolbar).
    private var sidebarShell: some View {
        HStack(spacing: 0) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(sections(in: .primary)) { sidebarRow($0) }
                        sidebarRow(.search)
                        Text("Workspace")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.top, 20)
                            .padding(.bottom, 6)
                        ForEach(sections(in: .workspace)) { sidebarRow($0) }
                    }
                    .padding(.horizontal, 12)
                }
                .background(Color(.systemGroupedBackground))
                .navigationTitle("trackr")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Hide Sidebar", systemImage: "sidebar.left") {
                            withAnimation { sidebarVisible = false }
                        }
                    }
                }
            }
            .frame(width: Self.sidebarWidth)

            Divider().ignoresSafeArea()

            screen(for: selection)
        }
    }

    private static let sidebarWidth: CGFloat = 300
    private static let floatingTabBarHeight: CGFloat = 72

    /// Sidebar row: tinted icon, title, unread count; the selected one sits
    /// on a rounded highlight like the system sidebar.
    private func sidebarRow(_ section: AppSection) -> some View {
        let isSelected = selection == section
        let count = section == .inbox ? workspace.me?.unreadCount ?? 0 : 0
        return Button { selection = section } label: {
            HStack(spacing: 12) {
                Image(systemName: section.systemImage)
                    .foregroundStyle(.tint)
                    .frame(width: 24)
                Text(section.title)
                    .foregroundStyle(.primary)
                Spacer()
                if count > 0 {
                    Text("\(count)").font(.mono(.subheadline)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(isSelected ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Bottom tab bar

    /// The compact size class makes UIKit draw the iPhone-style bottom bar
    /// on iPad too; `screen(for:)` hands the real size class back.
    private func tabShell(barOverlapsInspector: Bool) -> some View {
        let inset = barOverlapsInspector ? Self.floatingTabBarHeight : 0
        return TabView(selection: $selection) {
            ForEach(sections(in: .primary)) { tab(for: $0, inset: inset) }
            TabSection("Workspace") {
                ForEach(sections(in: .workspace)) { tab(for: $0, inset: inset) }
            }
            Tab(value: AppSection.search, role: .search) {
                screen(for: .search)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabBarMinimizeBehavior(.onScrollDown)
        .environment(\.horizontalSizeClass, .compact)
    }

    /// `inset`: how far the floating bar reaches into the inspector, for its
    /// composer (iPhone shows details as sheets above the bar: 0).
    private func tab(for section: AppSection, inset: CGFloat) -> some TabContent<AppSection> {
        Tab(section.title, systemImage: section.systemImage, value: section) {
            screen(for: section)
                .environment(\.floatingTabBarInset, inset)
        }
        .badge(section == .inbox ? workspace.me?.unreadCount ?? 0 : 0)
    }

    // MARK: - Helpers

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
