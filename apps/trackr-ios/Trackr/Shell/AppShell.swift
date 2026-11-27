//
//  The signed-in shell, fully custom:
//
//    • wide windows: top bar across, icon rail on the left, the section
//      fills the rest; task details float in from the right
//    • phones: compact top bar, the section, a floating dock at the bottom;
//      details slide up as a sheet
//
//  Modals (new task, add workspace) dim the whole window; popups and
//  toasts sit above everything in the overlay host.
//

import QuickLook
import SwiftUI
import TrackrKit

struct AppShell: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.scenePhase) private var scenePhase
    @State private var shell = ShellModel()
    @State private var overlays = OverlayCenter()
    @State private var island = IslandModel()
    @State private var keyboardUp = false
    @Namespace private var islandNamespace

    static let wideMinWidth: CGFloat = 760

    var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width >= Self.wideMinWidth
            ZStack {
                CanvasBackground()

                if isWide {
                    VStack(spacing: 0) {
                        TopBar(islandNamespace: islandNamespace)
                        HStack(alignment: .top, spacing: 0) {
                            SideRail(sections: visibleSections)
                                .ignoresSafeArea(.keyboard)
                            sectionScreen
                                .overlay(alignment: .topTrailing) { widePanel(width: geo.size.width) }
                        }
                    }
                } else {
                    VStack(spacing: 0) {
                        TopBar(islandNamespace: islandNamespace)
                        sectionScreen
                    }
                    .overlay(alignment: .bottom) {
                        // Out of the way while typing (it would ride on the keyboard).
                        if shell.panelItem == nil, !keyboardUp {
                            TabDock(sections: visibleSections.filter { $0 != .settings })
                                .ignoresSafeArea(.keyboard)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                }

                if !isWide { phoneSheet }
                IslandLayer(namespace: islandNamespace)
                modals
                lightbox
                OverlayHost()
            }
            .environment(\.isWide, isWide)
        }
        .coordinateSpace(.named(rootSpace))
        .quickLookPreview($shell.quickLook)
        .environment(shell)
        .environment(overlays)
        .environment(island)
        .task {
            await workspace.refresh()
            // The island needs today's blocks and the inbox from the start.
            if workspace.week.state == .idle { await workspace.week.load() }
            await workspace.inbox.load()
        }
        // A planned block starting: the island asks, then starts the timer.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                island.tick(workspace: workspace, overlays: overlays)
                try? await Task.sleep(for: .seconds(10))
            }
        }
        .onChange(of: workspace.inbox.arrival) { _, arrival in
            if let arrival { island.show(arrival) }
        }
        // Live updates only while the app is in front.
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active { workspace.startLiveUpdates() } else { workspace.stopLiveUpdates() }
        }
        .onDisappear { workspace.stopLiveUpdates() }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            animate(Motion.snappy) { keyboardUp = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            animate(Motion.snappy) { keyboardUp = false }
        }
        .onChange(of: visibleSections) {
            if !visibleSections.contains(shell.section) { shell.section = .tasks }
        }
    }

    @ViewBuilder
    private var sectionScreen: some View {
        Group {
            switch shell.section {
            case .tasks: TasksScreen()
            case .tickets: TicketsScreen()
            case .week: WeekScreen()
            case .projects: ProjectsSection()
            case .notes: WissenSection()
            case .settings: SettingsScreen()
            default: ComingSoonScreen(section: shell.section)
            }
        }
        .id(shell.section)
        .transition(.opacity.combined(with: .scale(scale: 0.99)))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: - Detail panel

    private func closePanel() { shell.closePanel() }

    @ViewBuilder
    private func panel(_ item: PanelItem) -> some View {
        switch item {
        case .task(let id): TaskPanel(taskID: id, close: closePanel)
        case .ticket(let id): TicketPanel(ticketID: id, close: closePanel)
        }
    }

    /// Wide: a floating card over the board's right side. Switching items
    /// cross-fades the content; opening/closing slides the card.
    @ViewBuilder
    private func widePanel(width: CGFloat) -> some View {
        if let item = shell.panelItem {
            ZStack {
                panel(item)
                    .id(item)
                    .transition(.opacity.combined(with: .offset(y: 6)))
            }
            .frame(width: min(470, width * 0.46))
            .frame(maxHeight: .infinity)
            .background(Palette.raised, in: .rect(cornerRadius: Radius.panel))
            .clipShape(.rect(cornerRadius: Radius.panel))
            .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(Palette.hairline.opacity(0.6)))
            .floatingShadow(1.3)
            .padding(.trailing, 20)
            .padding(.bottom, 20)
            .transition(.move(edge: .trailing).combined(with: .opacity))
            .animation(Motion.respecting(Motion.snappy), value: item)
        }
    }

    /// Phones: a sheet sliding up over everything; drag the handle down
    /// (or tap the dimmed edge) to close.
    @ViewBuilder
    private var phoneSheet: some View {
        ZStack(alignment: .bottom) {
            if let item = shell.panelItem {
                Palette.backdrop.opacity(0.28)
                    .ignoresSafeArea()
                    .onTapGesture(perform: closePanel)
                    .transition(.opacity)
                PhoneSheet(close: closePanel) {
                    panel(item).id(item)
                }
                .transition(.move(edge: .bottom))
            }
        }
        .animation(Motion.respecting(Motion.panel), value: shell.panelItem)
    }

    @ViewBuilder
    private var modals: some View {
        ModalLayer(isPresented: shell.newTask != nil, dismiss: { shell.newTask = nil }) {
            if let request = shell.newTask {
                NewTaskModal(request: request)
            }
        }
        ModalLayer(isPresented: shell.finishBlock != nil, dismiss: { shell.finishBlock = nil }) {
            if let request = shell.finishBlock {
                FinishBlockModal(request: request)
            }
        }
        ModalLayer(isPresented: shell.repeatEditor != nil, dismiss: { shell.repeatEditor = nil }) {
            if let request = shell.repeatEditor {
                RepeatModal(request: request)
            }
        }
        ModalLayer(isPresented: shell.todoTasks != nil, dismiss: { shell.todoTasks = nil }) {
            if let request = shell.todoTasks {
                TodoTasksModal(request: request)
            }
        }
        ModalLayer(isPresented: shell.newTicket != nil, dismiss: { shell.newTicket = nil }) {
            if let request = shell.newTicket {
                NewTicketModal(request: request)
            }
        }
        ModalLayer(isPresented: shell.blockEditor != nil, dismiss: { shell.blockEditor = nil }) {
            if let request = shell.blockEditor {
                BlockEditorModal(request: request)
            }
        }
        ModalLayer(isPresented: shell.logTime != nil, dismiss: { shell.logTime = nil }) {
            if let request = shell.logTime {
                LogTimeModal(request: request)
            }
        }
        ModalLayer(isPresented: shell.isCreatingProject, dismiss: { shell.isCreatingProject = false }) {
            NewProjectModal()
        }
        ModalLayer(isPresented: shell.newMeeting != nil, dismiss: { shell.newMeeting = nil }) {
            if let request = shell.newMeeting {
                NewMeetingModal(request: request)
            }
        }
        ModalLayer(isPresented: shell.publish != nil, dismiss: { shell.publish = nil }) {
            if let request = shell.publish {
                PublishModal(request: request)
            }
        }
        ModalLayer(isPresented: shell.nameRequest != nil, dismiss: { shell.nameRequest = nil }) {
            if let request = shell.nameRequest {
                NameModal(request: request)
            }
        }
        ModalLayer(isPresented: shell.isAddingWorkspace, dismiss: { shell.isAddingWorkspace = false }) {
            SignInCard(onCancel: { animate(Motion.panel) { shell.isAddingWorkspace = false } })
                .frame(maxWidth: 460)
                .padding(20)
        }
    }

    @ViewBuilder
    private var lightbox: some View {
        ZStack {
            if let attachment = shell.lightbox {
                AttachmentLightbox(attachment: attachment) {
                    animate(Motion.panel) { shell.lightbox = nil }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(Motion.respecting(Motion.panel), value: shell.lightbox)
    }

    private var visibleSections: [AppSection] {
        AppSection.allCases.filter { $0.isVisible(for: workspace.me?.capabilities.surfaces) }
    }
}

/// A dimmed, blurred backdrop with a card springing up from it. Centered on
/// wide windows, at the bottom on phones (above the keyboard).
struct ModalLayer<Content: View>: View {
    let isPresented: Bool
    let dismiss: () -> Void
    @ViewBuilder var content: Content
    @Environment(\.isWide) private var isWide

    var body: some View {
        ZStack(alignment: isWide ? .center : .bottom) {
            if isPresented {
                Rectangle()
                    .fill(Palette.backdrop.opacity(0.32))
                    .background(.ultraThinMaterial.opacity(0.55))
                    .ignoresSafeArea()
                    .onTapGesture { animate(Motion.panel) { dismiss() } }
                    .transition(.opacity)

                content
                    .transition(isWide
                        ? .scale(scale: 0.94).combined(with: .opacity).combined(with: .offset(y: 14))
                        : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.respecting(Motion.panel), value: isPresented)
    }
}

// MARK: - Top bar

struct TopBar: View {
    let islandNamespace: Namespace.ID

    @Environment(IslandModel.self) private var island
    @Environment(Workspace.self) private var workspace
    @Environment(AuthSession.self) private var auth
    @Environment(ShellModel.self) private var shell
    @Environment(\.isWide) private var isWide
    @FocusState private var searchFocused: Bool
    @State private var accountMenu = false
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 10) {
            if !(shell.isSearching && !isWide) {
                brand.layoutPriority(-1)
                Spacer(minLength: 8)
            }

            if !shell.isSearching || isWide {
                if !shell.isSearching {
                    IslandPill(namespace: islandNamespace)
                        .layoutPriority(1)
                    Spacer(minLength: 8)
                }
            }

            if shell.isSearching {
                searchField
            } else {
                IconButton(systemImage: "magnifyingglass", label: "Suchen") { startSearch() }
                    .matchedGeometryEffect(id: "search", in: namespace)
            }

            if !(shell.isSearching && !isWide) {
                bell.fixedSize()
                accountButton
            }
        }
        .padding(.horizontal, isWide ? 24 : 16)
        .frame(height: isWide ? 76 : 60)
    }

    private var brand: some View {
        Button {
            shell.open(.tasks)
        } label: {
            HStack(spacing: 12) {
                LogoMark(isLive: workspace.timer.running != nil, height: 20)
                    .frame(width: isWide ? 28 : nil)
                // Phones: the island takes the middle, the mark stays.
                if isWide {
                    Text(verbatim: "Trackr")
                        .font(.geist(18, .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                }
            }
            .padding(.leading, isWide ? 4 : 0)
        }
        .buttonStyle(.pressSoft)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.secondary)
            @Bindable var shell = shell
            TextField(searchPrompt, text: $shell.search)
                .font(.geist(15))
                .focused($searchFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
            Button {
                animate(Motion.snappy) {
                    shell.search = ""
                    shell.isSearching = false
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Palette.secondary)
                    .frame(width: 26, height: 26)
                    .background(Palette.fillPressed, in: .circle)
            }
            .buttonStyle(.press)
        }
        .padding(.leading, 14)
        .padding(.trailing, 7)
        .frame(width: isWide ? 340 : nil, height: 40)
        .frame(maxWidth: isWide ? nil : .infinity)
        .background(Palette.fill, in: .capsule)
        .matchedGeometryEffect(id: "search", in: namespace)
        .onAppear { searchFocused = true }
    }

    private var searchPrompt: String {
        switch shell.section {
        case .tickets: "Tickets durchsuchen…"
        case .projects: "Projekte durchsuchen…"
        case .notes: "Wissen durchsuchen…"
        default: "Aufgaben durchsuchen…"
        }
    }

    private func startSearch() {
        animate(Motion.snappy) { shell.isSearching = true }
    }

    private var bell: some View {
        let unread = workspace.me?.unreadCount ?? 0
        return Button {
            // The island's notification list; the full inbox comes with Home.
            island.open(.events)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "bell").font(.system(size: 14, weight: .medium))
                if unread > 0 {
                    Text("+\(unread)")
                        .font(.geist(13.5, .medium))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(unread)))
                }
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, unread > 0 ? 14 : 0)
            .frame(minWidth: 40, minHeight: 40)
            .background(Palette.fill, in: .capsule)
            .animation(Motion.snappy, value: unread)
        }
        .buttonStyle(.press)
        .accessibilityLabel("Benachrichtigungen, \(unread) ungelesen")
    }

    private var accountButton: some View {
        Button {
            accountMenu.toggle()
        } label: {
            Avatar(user: me, size: 40)
                .overlay(Circle().strokeBorder(.white.opacity(0.6), lineWidth: accountMenu ? 2 : 0))
        }
        .buttonStyle(.press)
        .popup(isPresented: $accountMenu, edge: .trailing, width: 300) {
            AccountMenu { accountMenu = false }
        }
    }

    private var me: API.DisplayUser? {
        guard let user = workspace.me?.user else { return nil }
        return API.DisplayUser(name: user.name, color: workspace.tasks.users[user.id]?.color ?? "")
    }
}

/// "2 / 5 Aufgaben heute erledigt": done today vs. what's due or planned
/// today plus what got done.
struct TodayPill: View {
    @Environment(Workspace.self) private var workspace
    var isCompact = false

    var body: some View {
        let progress = TaskFacts.todayProgress(workspace.tasks.tasks)
        HStack(spacing: 10) {
            Text("\(progress.done) / \(progress.total)")
                .font(.geist(isCompact ? 12.5 : 13.5, .semibold))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(progress.done)))
                .foregroundStyle(Palette.limeInk)
                .padding(.horizontal, 10)
                .frame(height: isCompact ? 24 : 30)
                .background(Palette.lime, in: .capsule)
            Text(isCompact ? "heute erledigt" : "Aufgaben heute erledigt")
                .font(.geist(isCompact ? 13 : 14))
                .foregroundStyle(Palette.inkSoft)
                .padding(.trailing, 6)
        }
        .padding(4)
        .background(Palette.fill.opacity(0.9), in: .capsule)
        .animation(Motion.pop, value: progress.done)
    }
}

// MARK: - Rail & dock

/// Wide windows: icon column, the current section on a black disc.
struct SideRail: View {
    let sections: [AppSection]
    @Environment(ShellModel.self) private var shell
    @Namespace private var namespace

    var body: some View {
        VStack(spacing: 0) {
            ForEach(sections.filter { $0 != .settings }) { section in
                item(section)
            }
            Spacer()
            if sections.contains(.settings) { item(.settings) }
        }
        .padding(.top, 8)
        .padding(.bottom, 20)
        .frame(width: 76)
    }

    private func item(_ section: AppSection) -> some View {
        let isOn = shell.section == section
        return Button {
            shell.open(section)
        } label: {
            Image(systemName: section.icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(isOn ? Palette.surface : Palette.inkSoft)
                .frame(width: 46, height: 46)
                .background {
                    if isOn {
                        Circle().fill(Palette.ink).matchedGeometryEffect(id: "rail", in: namespace)
                    }
                }
                // The whole row of the rail answers, not just the disc.
                .frame(width: 76, height: 54)
                .contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityLabel(section.title)
        .sensoryFeedback(.selection, trigger: isOn)
    }
}

/// Phones: a floating capsule dock with the same icons.
struct TabDock: View {
    let sections: [AppSection]
    @Environment(ShellModel.self) private var shell
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 4) {
            ForEach(sections) { section in
                let isOn = shell.section == section
                Button {
                    shell.open(section)
                } label: {
                    Image(systemName: section.icon)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(isOn ? Palette.surface : Palette.inkSoft)
                        .frame(width: 48, height: 48)
                        .background {
                            if isOn {
                                Circle().fill(Palette.ink).matchedGeometryEffect(id: "dock", in: namespace)
                            }
                        }
                        .contentShape(.circle)
                }
                .buttonStyle(.press)
                .accessibilityLabel(section.title)
            }
        }
        .padding(6)
        .background(Palette.raised, in: .capsule)
        .overlay(Capsule().strokeBorder(Palette.hairline))
        .floatingShadow(1.2)
        .padding(.bottom, 6)
        .sensoryFeedback(.selection, trigger: shell.section)
    }
}

/// A tall card from the bottom with a drag handle; follows the finger and
/// closes past a threshold (or on a quick flick).
struct PhoneSheet<Content: View>: View {
    let close: () -> Void
    @ViewBuilder var content: Content
    @State private var drag: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Palette.tertiary.opacity(0.6))
                .frame(width: 40, height: 5)
                .frame(maxWidth: .infinity, minHeight: 22)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { drag = max(0, $0.translation.height) }
                        .onEnded { value in
                            if value.translation.height > 140 || value.predictedEndTranslation.height > 380 {
                                close()
                            }
                            animate(Motion.panel) { drag = 0 }
                        }
                )
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.raised, in: UnevenRoundedRectangle(topLeadingRadius: Radius.panel, topTrailingRadius: Radius.panel))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: Radius.panel, topTrailingRadius: Radius.panel))
        .floatingShadow(1.4)
        .padding(.top, 10)
        .offset(y: drag)
        .ignoresSafeArea(.container, edges: .bottom)
    }
}

/// Height the dock covers at the bottom on phones; scroll content pads by it.
let dockClearance: CGFloat = 84
