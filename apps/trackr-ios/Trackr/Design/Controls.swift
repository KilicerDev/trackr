//
//  The custom control kit: buttons, pills, chips, the List/Board switch,
//  toggles, check circles, progress. Everything presses with a little
//  squash and springs back.
//

import SwiftUI
import TrackrKit

// MARK: - Press feel

/// Squash on press, spring back on release.
struct PressStyle: ButtonStyle {
    var scale: CGFloat = 0.95

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .brightness(configuration.isPressed ? -0.03 : 0)
            .animation(Motion.respecting(Motion.snappy), value: configuration.isPressed)
            .contentShape(.rect)
    }
}

extension ButtonStyle where Self == PressStyle {
    static var press: PressStyle { PressStyle() }
    static var pressSoft: PressStyle { PressStyle(scale: 0.98) }
}

// MARK: - Buttons

/// Round grey icon button (search, link, close, bookmark).
struct IconButton: View {
    let systemImage: String
    var size: CGFloat = 40
    var isActive = false
    var label: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.36, weight: .medium))
                .foregroundStyle(isActive ? Palette.surface : Palette.ink)
                .frame(width: size, height: size)
                .background(isActive ? Palette.ink : Palette.fill, in: .circle)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.press)
        .accessibilityLabel(label)
    }
}

/// Black capsule — the primary action ("Neue Aufgabe", "Aufgabe erstellen").
struct InkButton: View {
    let title: String
    var leadingIcon: String?
    var trailingIcon: String?
    var isBusy = false
    var height: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let leadingIcon { Image(systemName: leadingIcon).font(.system(size: 14, weight: .semibold)) }
                Text(title).font(.geist(15, .semibold))
                if isBusy {
                    BusyDots(color: Palette.surface)
                } else if let trailingIcon {
                    Image(systemName: trailingIcon).font(.system(size: 13, weight: .semibold))
                }
            }
            .foregroundStyle(Palette.surface)
            .padding(.horizontal, 18)
            .frame(height: height)
            .background(Palette.ink, in: .capsule)
        }
        .buttonStyle(.press)
    }
}

/// Light grey capsule — the secondary action ("Abbrechen").
struct SoftButton: View {
    let title: String
    var height: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.geist(15, .semibold))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 18)
                .frame(height: height)
                .background(Palette.fill, in: .capsule)
        }
        .buttonStyle(.press)
    }
}

/// Three dots breathing in turn — "working on it".
struct BusyDots: View {
    var color: Color = Palette.ink

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0 ..< 3) { i in
                    Circle()
                        .fill(color)
                        .frame(width: 4, height: 4)
                        .opacity(0.35 + 0.65 * max(0, sin(t * 6 - Double(i) * 0.7)))
                }
            }
        }
        .accessibilityLabel("Lädt")
    }
}

// MARK: - Pills & chips

/// Rounded status-like label with an optional leading dot.
struct Pill: View {
    let text: String
    var tint: Tint = .neutral
    var size: PillSize = .regular
    var trailingIcon: String?

    enum PillSize { case small, regular }

    var body: some View {
        HStack(spacing: 5) {
            if let dot = tint.dot {
                Circle().fill(dot).frame(width: 6, height: 6)
            }
            Text(text)
                .font(size == .small ? .geist(12, .medium, relativeTo: .caption) : .pill)
                .lineLimit(1)
            if let trailingIcon {
                Image(systemName: trailingIcon).font(.system(size: 9, weight: .bold)).opacity(0.6)
            }
        }
        .foregroundStyle(tint.text)
        .padding(.horizontal, size == .small ? 8 : 10)
        .frame(height: size == .small ? 24 : 27)
        .background(tint.background, in: .capsule)
    }
}

/// Property chip in the new-task modal: solid when set, dashed outline
/// when it's still an invitation ("Fällig am", "Schätzung").
struct FieldChip<Leading: View>: View {
    let title: String
    var isSet: Bool
    var showsChevron = true
    @ViewBuilder var leading: Leading

    var body: some View {
        HStack(spacing: 7) {
            leading
            Text(title)
                .font(.geist(14, isSet ? .semibold : .regular))
                .foregroundStyle(isSet ? Palette.ink : Palette.secondary)
                .lineLimit(1)
            if isSet, showsChevron {
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.secondary)
            }
        }
        .padding(.horizontal, 13)
        .frame(height: 37)
        .background {
            if isSet {
                Capsule().fill(Palette.fill)
            } else {
                Capsule().strokeBorder(Palette.tertiary.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
        .contentShape(.capsule)
        .animation(Motion.respecting(Motion.snappy), value: isSet)
    }
}

// MARK: - Switches

/// The List | Board switch: a black capsule slides under the chosen option.
struct SegmentedSwitch<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let isOn = option == selection
                Button {
                    animate(Motion.snappy) { selection = option }
                } label: {
                    Text(title(option))
                        .font(.geist(14.5, .medium))
                        .foregroundStyle(isOn ? Palette.surface : Palette.secondary)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background {
                            if isOn {
                                Capsule().fill(Palette.ink)
                                    .matchedGeometryEffect(id: "thumb", in: namespace)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Palette.fill, in: .capsule)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// On/off switch in the design's colors (ink track when on).
struct ToggleSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Button {
            animate(Motion.pop) { isOn.toggle() }
        } label: {
            Capsule()
                .fill(isOn ? Palette.ink : Palette.fillPressed)
                .frame(width: 42, height: 26)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle().fill(isOn ? Palette.surface : Palette.knob).padding(3)
                        .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                }
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isOn)
    }
}

/// Round checkbox: the check draws itself in when ticked.
struct CheckCircle: View {
    let isOn: Bool
    var size: CGFloat = 20

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(isOn ? Palette.ink : Palette.tertiary, lineWidth: 1.5)
                .background(Circle().fill(isOn ? Palette.ink : .clear))
            CheckShape()
                .trim(from: 0, to: isOn ? 1 : 0)
                .stroke(Palette.lime, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .padding(size * 0.28)
        }
        .frame(width: size, height: size)
        .scaleEffect(isOn ? 1 : 0.94)
        .animation(Motion.respecting(Motion.pop), value: isOn)
    }

    private nonisolated struct CheckShape: Shape {
        func path(in rect: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.05))
                p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.38, y: rect.maxY - rect.height * 0.08))
                p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.1))
            }
        }
    }
}

// MARK: - Progress

/// Logged vs. estimate: lime up to the estimate, coral for the overrun.
/// Grows in from zero the first time it shows.
struct ProgressTrack: View {
    let logged: Double
    let estimate: Double
    @State private var shown = false

    var body: some View {
        GeometryReader { geo in
            let total = max(logged, estimate, 1)
            let within = min(logged, estimate > 0 ? estimate : logged) / total
            let over = estimate > 0 ? max(0, logged - estimate) / total : 0
            HStack(spacing: 0) {
                Capsule().fill(Palette.limeDeep).frame(width: geo.size.width * within * (shown ? 1 : 0))
                if over > 0 {
                    Rectangle().fill(Palette.overrun).frame(width: geo.size.width * over * (shown ? 1 : 0))
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.fillPressed)
            .clipShape(.capsule)
        }
        .frame(height: 7)
        .onAppear { withAnimation(Motion.respecting(.spring(response: 0.9, dampingFraction: 0.85)).delay(0.12)) { shown = true } }
        .animation(Motion.respecting(Motion.snappy), value: logged)
    }
}

// MARK: - Entrance

extension View {
    /// Fades and lifts in once, `index` steps after its siblings.
    func staggeredAppear(_ index: Int) -> some View {
        modifier(StaggeredAppear(index: index))
    }
}

private struct StaggeredAppear: ViewModifier {
    let index: Int
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 10)
            .onAppear {
                guard !shown else { return }
                withAnimation(Motion.respecting(Motion.snappy).delay(Double(min(index, 12)) * 0.035)) { shown = true }
            }
    }
}
