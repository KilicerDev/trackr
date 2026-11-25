//
//  Pieces every board screen (Tasks, Tickets, …) shares: the layout switch,
//  the view-options menu, the load/empty overlay and the detail inspector.
//

import SwiftUI
import TrackrKit

enum BoardLayout: String, CaseIterable {
    case board, list

    var systemImage: String {
        switch self {
        case .board: "rectangle.split.3x1"
        case .list: "list.bullet"
        }
    }
}

/// Layout + grouping settings for one board screen, persisted per screen.
struct BoardSettings: DynamicProperty {
    @AppStorage var layout: BoardLayout
    @AppStorage var columns: Grouping
    @AppStorage var rows: Grouping
    @AppStorage var listGroup: Grouping

    init(key: String, columns: Grouping, rows: Grouping = .status, listGroup: Grouping = .status) {
        _layout = AppStorage(wrappedValue: .board, "\(key).layout")
        _columns = AppStorage(wrappedValue: columns, "\(key).board.columns")
        _rows = AppStorage(wrappedValue: rows, "\(key).board.rows")
        _listGroup = AppStorage(wrappedValue: listGroup, "\(key).list.group")
    }
}

/// Toolbar menu: Board/List, then the groupings for the current layout,
/// then screen-specific options (e.g. "My Tasks / All Tasks").
struct BoardOptionsMenu<Extra: View>: View {
    let settings: BoardSettings
    let columnOptions: [Grouping]
    let rowOptions: [Grouping]
    @ViewBuilder let extra: () -> Extra

    var body: some View {
        Menu {
            Picker("Layout", selection: settings.$layout) {
                Label("Board", systemImage: BoardLayout.board.systemImage).tag(BoardLayout.board)
                Label("List", systemImage: BoardLayout.list.systemImage).tag(BoardLayout.list)
            }
            .pickerStyle(.inline)

            switch settings.layout {
            case .board:
                picker("Columns", settings.$columns, columnOptions)
                picker("Rows", settings.$rows, rowOptions)
            case .list:
                picker("Group By", settings.$listGroup, columnOptions)
            }
            extra()
        } label: {
            Label("View Options", systemImage: settings.layout.systemImage)
        }
    }

    private func picker(_ title: LocalizedStringKey, _ selection: Binding<Grouping>, _ options: [Grouping]) -> some View {
        Picker(title, selection: selection) {
            ForEach(options) { Text($0.label).tag($0) }
        }
        .pickerStyle(.menu)
    }
}

/// Spinner, error with retry, or empty state — whichever applies.
struct LoadStateOverlay: View {
    let state: LoadState
    let isEmpty: Bool
    let search: String
    let noun: LocalizedStringKey
    let emptyImage: String
    let retry: () async -> Void

    var body: some View {
        if isEmpty {
            switch state {
            case .idle, .loading:
                ProgressView()
            case .failed(let message):
                ContentUnavailableView {
                    Label("Couldn't Load \(Text(noun))", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { Task { await retry() } }
                }
            case .loaded:
                if search.isEmpty {
                    ContentUnavailableView("No \(Text(noun))", systemImage: emptyImage)
                } else {
                    ContentUnavailableView.search(text: search)
                }
            }
        }
    }
}

/// A screen's NavigationStack plus the detail inspector for its selected
/// item, placed where it works on each width:
///
///   • iPad / unfolded Duo: inside the stack, so the inspector shares the
///     screen's navigation bar — the screen's toolbar stays at the trailing
///     edge instead of shifting left when the panel opens, and ✕ joins it.
///   • iPhone: outside the stack, as a sheet with its own bar and ✕ (inside,
///     the sheet's stack would count as nested and lose its toolbar).
///
/// On iPhone the sheet can be swiped away. On iPad the panel only closes via
/// ✕ (which clears `selection` itself); a `false` from the system there
/// comes from the shell rebuilding on rotation and must not drop the item.
///
/// `isCompact` comes from the screen. Nothing here may read the size class
/// itself: the inspector's split view changes that trait, which would re-run
/// this view, which updates the inspector again — an endless layout loop.
struct InspectorStack<Content: View, Detail: View>: View {
    @Binding var selection: String?
    let isCompact: Bool
    @ViewBuilder let content: () -> Content
    @ViewBuilder let detail: (String) -> Detail

    var body: some View {
        if isCompact {
            NavigationStack { content() }
                .inspector(isPresented: isPresented) {
                    if let selection {
                        // The sheet itself is white; grey under DetailForm's
                        // white cards (the iPad panel keeps its material).
                        NavigationStack {
                            panel(selection).background(Color(.systemGroupedBackground))
                        }
                    }
                }
        } else {
            NavigationStack {
                content()
                    .inspector(isPresented: isPresented) {
                        if let selection { panel(selection) }
                    }
            }
        }
    }

    private func panel(_ id: String) -> some View {
        detail(id)
            .id(id)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close", systemImage: "xmark") { selection = nil }
                }
            }
            .inspectorColumnWidth(min: 360, ideal: 420, max: 560)
    }

    private var isPresented: Binding<Bool> {
        Binding(get: { selection != nil }, set: { presented in
            if !presented, isCompact { selection = nil }
        })
    }
}
