//
//  Custom popups (anchored dropdowns) and toasts. Both render in one host
//  at the root of the window, above panels and modals, so a dropdown inside
//  a scrolling panel is never clipped.
//
//  A control asks for a popup with `.popup(isPresented:) { content }`; the
//  host positions the card under (or above) the control, catches taps
//  outside and closes it.
//

import SwiftUI

/// Coordinate space of the window's root view; popups anchor in it.
nonisolated let rootSpace = "trackr.root"

@Observable @MainActor
final class OverlayCenter {
    struct Popup: Identifiable {
        let id: UUID
        var anchor: CGRect
        var edge: HorizontalEdge
        var width: CGFloat
        var content: () -> AnyView
        var onDismiss: () -> Void
    }

    struct Toast: Identifiable, Equatable {
        enum Tone {
            case info, success, error

            var icon: String {
                switch self {
                case .info: "info.circle.fill"
                case .success: "checkmark.circle.fill"
                case .error: "exclamationmark.circle.fill"
                }
            }
        }
        let id = UUID()
        let text: String
        let tone: Tone
        static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
    }

    var popup: Popup?
    private(set) var toast: Toast?

    func show(_ popup: Popup) {
        animate(Motion.snappy) { self.popup = popup }
    }

    func dismissPopup(id: UUID? = nil) {
        guard let current = popup, id == nil || current.id == id else { return }
        animate(Motion.fade) { popup = nil }
        current.onDismiss()
    }

    func toast(_ text: String, tone: Toast.Tone = .info) {
        let toast = Toast(text: text, tone: tone)
        animate(Motion.pop) { self.toast = toast }
        Task {
            try? await Task.sleep(for: .seconds(tone == .error ? 4 : 2.4))
            if self.toast?.id == toast.id { animate(Motion.snappy) { self.toast = nil } }
        }
    }

    func dismissToast() {
        animate(Motion.snappy) { toast = nil }
    }

    func error(_ error: Error) {
        toast(error.localizedDescription, tone: .error)
    }
}

// MARK: - Presenting

extension View {
    /// An anchored dropdown card while `isPresented`. `edge` picks which
    /// side of the control the card lines up with.
    func popup<Content: View>(
        isPresented: Binding<Bool>,
        edge: HorizontalEdge = .leading,
        width: CGFloat = 260,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        modifier(PopupAnchor(isPresented: isPresented, edge: edge, width: width, content: { AnyView(content()) }))
    }
}

private struct PopupAnchor: ViewModifier {
    @Binding var isPresented: Bool
    let edge: HorizontalEdge
    let width: CGFloat
    let content: () -> AnyView

    @Environment(OverlayCenter.self) private var overlays
    @State private var id = UUID()
    @State private var frame: CGRect = .zero

    func body(content view: Content) -> some View {
        view
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(rootSpace)) } action: { frame = $0 }
            .onChange(of: isPresented) {
                if isPresented {
                    overlays.show(.init(id: id, anchor: frame, edge: edge, width: width, content: content) {
                        isPresented = false
                    })
                } else {
                    overlays.dismissPopup(id: id)
                }
            }
            .onChange(of: frame) {
                // Follow the control (rotation, keyboard).
                if isPresented, overlays.popup?.id == id { overlays.popup?.anchor = frame }
            }
            .onDisappear { if isPresented { overlays.dismissPopup(id: id) } }
    }
}

// MARK: - Host

/// Draws the current popup and toast. Put it last in the root ZStack,
/// inside the `rootSpace` coordinate space.
struct OverlayHost: View {
    @Environment(OverlayCenter.self) private var overlays
    @State private var cardHeight: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if let popup = overlays.popup {
                    Color.clear
                        .contentShape(.rect)
                        .ignoresSafeArea()
                        .onTapGesture { overlays.dismissPopup() }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel("Menü schließen")
                    card(popup, in: geo.size)
                        .id(popup.id)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .overlay(alignment: .top) { toastView }
        }
    }

    private func card(_ popup: OverlayCenter.Popup, in size: CGSize) -> some View {
        let margin: CGFloat = 12
        let width = min(popup.width, size.width - margin * 2)
        let x = popup.edge == .leading ? popup.anchor.minX : popup.anchor.maxX - width
        let clampedX = min(max(margin, x), size.width - width - margin)
        let below = popup.anchor.maxY + 8
        let spaceBelow = size.height - margin - below
        let spaceAbove = popup.anchor.minY - 8 - margin
        // Below when it fits there (or there's more room there than above);
        // either way the card never grows past the window's edge.
        let fitsBelow = cardHeight <= spaceBelow || spaceBelow >= spaceAbove
        let maxHeight = max(120, min(size.height * 0.62, fitsBelow ? spaceBelow : spaceAbove))
        let y = fitsBelow ? below : popup.anchor.minY - 8 - min(cardHeight, maxHeight)
        let anchor: UnitPoint = switch (popup.edge, fitsBelow) {
        case (.leading, true): .topLeading
        case (.trailing, true): .topTrailing
        case (.leading, false): .bottomLeading
        case (.trailing, false): .bottomTrailing
        }
        return CappedHeight(max: maxHeight) {
            popup.content()
        }
            .frame(width: width, alignment: .leading)
            .background(Palette.raised, in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Palette.hairline))
            .clipShape(.rect(cornerRadius: 18))
            .floatingShadow()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardHeight = $0 }
            // Placed by layout (not .offset), so the card's own frame sits
            // under the control and the scale grows out of the control —
            // with .offset it scaled around the window's corner and flew in.
            .alignmentGuide(.leading) { _ in -clampedX }
            .alignmentGuide(.top) { _ in -y }
            .transition(.scale(scale: 0.9, anchor: anchor).combined(with: .opacity))
    }

    @ViewBuilder
    private var toastView: some View {
        if let toast = overlays.toast {
            HStack(spacing: 10) {
                Image(systemName: toast.tone.icon)
                .foregroundStyle(toast.tone == .error ? Palette.overrun : Palette.lime)
                Text(toast.text)
                    .font(.geist(14, .medium))
                    .foregroundStyle(Palette.surface)
                    .lineLimit(3)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(Palette.ink, in: .capsule)
            .floatingShadow(1.4)
            .padding(.top, 8)
            .padding(.horizontal, 24)
            .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.9)))
            .onTapGesture { overlays.dismissToast() }
            .id(toast.id)
            .sensoryFeedback(toast.tone == .error ? .error : .success, trigger: toast.id)
        }
    }
}

// MARK: - Menu content

/// A dropdown's list of choices; the current one is ticked.
struct PopupList<Option: Hashable, Leading: View>: View {
    var title: String?
    let options: [Option]
    let isSelected: (Option) -> Bool
    let label: (Option) -> String
    @ViewBuilder var leading: (Option) -> Leading
    let select: (Option) -> Void

    var body: some View {
        FittingScroll {
            VStack(alignment: .leading, spacing: 2) {
                if let title { PopupHeader(title: title) }
                ForEach(options, id: \.self) { option in
                    PopupRow(title: label(option), isSelected: isSelected(option)) {
                        leading(option)
                    } action: {
                        select(option)
                    }
                }
            }
            .padding(6)
        }
    }
}

/// Its content's natural height, but never more than `max` (a plain
/// `.frame(maxHeight:)` would grow to whatever it's offered).
nonisolated struct CappedHeight: Layout {
    let max: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let ideal = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, max))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Content at its natural height; scrolls only when that doesn't fit.
struct FittingScroll<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }.scrollBounceBehavior(.basedOnSize)
        }
    }
}

struct PopupHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.geist(12, .medium, relativeTo: .caption))
            .foregroundStyle(Palette.tertiary)
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 2)
    }
}

struct PopupRow<Leading: View>: View {
    let title: String
    var isSelected = false
    var tone: Color = Palette.ink
    @ViewBuilder var leading: Leading
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                leading
                Text(title).font(.geist(14.5, isSelected ? .semibold : .regular)).foregroundStyle(tone)
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.ink)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 38)
            .background(isSelected ? Palette.fill : .clear, in: .rect(cornerRadius: 11))
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle(scale: 0.98))
    }
}

extension PopupRow where Leading == EmptyView {
    init(title: String, isSelected: Bool = false, tone: Color = Palette.ink, action: @escaping () -> Void) {
        self.init(title: title, isSelected: isSelected, tone: tone, leading: { EmptyView() }, action: action)
    }
}
