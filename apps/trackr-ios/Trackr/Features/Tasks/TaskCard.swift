import SwiftUI
import TrackrKit

/// Board card: status, overdue and blocked pills and key, title, time or due date,
/// assignees and the play/pause timer button.
struct TaskCard: View {
    let task: API.Task
    let isSelected: Bool
    var showsStatus = true

    @Environment(Workspace.self) private var workspace
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if showsStatus { Pill(text: task.taskStatus.label, tint: task.taskStatus.tint, size: .small) }
                if task.overdueDays != nil { Pill(text: "Überfällig", tint: .danger, size: .small) }
                // Waits on a prerequisite that isn't done (web: blocked badge).
                if task.blocked == true, !task.taskStatus.isClosed {
                    Pill(text: "Blockiert", tint: Tint(background: Palette.fill, dot: Palette.waiting, text: Palette.inkSoft), size: .small)
                }
                Spacer(minLength: 6)
                Text(task.key)
                    .font(.geist(12.5))
                    .foregroundStyle(Palette.secondary)
                    .lineLimit(1)
            }

            Text(task.title)
                .font(.cardTitle)
                .foregroundStyle(task.taskStatus.isClosed ? Palette.secondary : Palette.ink)
                .strikethrough(task.taskStatus == .done, color: Palette.tertiary)
                .multilineTextAlignment(.leading)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 12) {
                TaskMeta(task: task).layoutPriority(1)
                Spacer(minLength: 4)
                AvatarStack(users: (task.assignees ?? []).map { workspace.tasks.users[$0] }, size: 28)
                TimerButton(taskID: task.id)
            }
        }
        .padding(14)
        .background(Palette.card, in: .rect(cornerRadius: Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card)
                .strokeBorder(isSelected ? Palette.limeDeep : Palette.cardBorder, lineWidth: isSelected ? 2 : 1)
        }
        .background {
            // Lime glow around the open card.
            RoundedRectangle(cornerRadius: Radius.card + 3)
                .fill(Palette.lime.opacity(isSelected ? 0.45 : 0))
                .padding(-3)
                .blur(radius: 3)
        }
        .scaleEffect(hovering ? 1.01 : 1)
        .onHover { hovering = $0 }
        .animation(Motion.respecting(Motion.snappy), value: isSelected)
        .animation(Motion.snappy, value: hovering)
        .accessibilityElement(children: .contain)
    }
}

/// The quiet facts line: tracked/estimate (or due), checklist, estimate.
struct TaskMeta: View {
    let task: API.Task
    @Environment(Workspace.self) private var workspace

    var body: some View {
        let running = workspace.timer.isRunning(task.id)
        TimelineView(.periodic(from: .now, by: running ? 1 : 3600)) { context in
            let tracked = task.trackedMinutes(timer: workspace.timer, now: context.date)
            // Whole pieces only: drop the checklist count before cutting a
            // duration into "4l…" on narrow rows.
            ViewThatFits(in: .horizontal) {
                pieces(tracked: tracked, running: running, checklist: true)
                pieces(tracked: tracked, running: running, checklist: false)
            }
            .font(.meta)
            .monospacedDigit()
            .lineLimit(1)
        }
    }

    @ViewBuilder
    private func pieces(tracked: Int, running: Bool, checklist: Bool) -> some View {
        HStack(spacing: 12) {
            if tracked > 0 || running {
                label("clock") {
                    Text(Format.duration(minutes: tracked))
                        .foregroundStyle(running ? Palette.ink : Palette.inkSoft)
                        .contentTransition(.numericText(value: Double(tracked)))
                    if let estimate = task.estimate {
                        Text("/ \(Format.duration(minutes: estimate))").foregroundStyle(Palette.tertiary)
                    }
                }
            } else if let due = task.dueDate {
                label("calendar") {
                    Text(Format.day(due)).foregroundStyle(task.overdueDays != nil ? Palette.danger : Palette.inkSoft)
                }
            }
            if checklist, let total = task.checklistTotal, total > 0 {
                label("checkmark.square") {
                    Text("\(task.checklistDone ?? 0) / \(total)").foregroundStyle(Palette.inkSoft)
                }
            }
            if tracked == 0, !running, let estimate = task.estimate {
                label("clock") { Text(Format.duration(minutes: estimate)).foregroundStyle(Palette.inkSoft) }
            }
        }
    }

    private func label<Content: View>(_ icon: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Palette.secondary)
            content()
        }
        .fixedSize()
    }
}

/// Play ↔ pause. Running: black disc with a breathing lime ring.
struct TimerButton: View {
    let taskID: String
    var size: CGFloat = 32

    @Environment(Workspace.self) private var workspace
    @Environment(OverlayCenter.self) private var overlays
    @State private var pulse = false

    var body: some View {
        let running = workspace.timer.isRunning(taskID)
        Button {
            TimerActions.toggle(taskID, workspace: workspace, overlays: overlays)
        } label: {
            Image(systemName: running ? "pause.fill" : "play.fill")
                .font(.system(size: size * 0.32, weight: .bold))
                .foregroundStyle(running ? Palette.surface : Palette.ink)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .background(running ? Palette.ink : Palette.fill, in: .circle)
                .background {
                    if running {
                        Circle()
                            .stroke(Palette.limeDeep, lineWidth: 2)
                            .scaleEffect(pulse ? 1.45 : 1)
                            .opacity(pulse ? 0 : 0.9)
                            .animation(Motion.respecting(.easeOut(duration: 1.4).repeatForever(autoreverses: false)), value: pulse)
                            .onAppear { pulse = true }
                            .onDisappear { pulse = false }
                    }
                }
        }
        .buttonStyle(.press)
        .animation(Motion.respecting(Motion.pop), value: running)
        .sensoryFeedback(.impact(weight: .medium), trigger: running)
        .accessibilityLabel(running ? "Timer stoppen" : "Timer starten")
    }
}

@MainActor
enum TimerActions {
    /// Start or stop; stopping tells how much got logged.
    static func toggle(_ taskID: String, workspace: Workspace, overlays: OverlayCenter) {
        Task {
            do {
                if workspace.timer.isRunning(taskID) {
                    let minutes = try await workspace.timer.stop()
                    overlays.toast(
                        minutes > 0 ? "\(Format.duration(minutes: minutes)) erfasst" : "Unter einer Minute – nichts erfasst",
                        tone: minutes > 0 ? .success : .info
                    )
                } else {
                    try await workspace.timer.start(taskID)
                }
            } catch {
                overlays.error(error)
            }
        }
    }
}
