import SwiftUI

/// One rounded field for writing a message: the text, then — inside the
/// field — an optional lock that switches between a public reply and an
/// internal note, and a round send button in the accent color. In
/// internal mode the lock closes and a soft accent wash sits behind lock
/// and send, so it's always clear who will read it. Tickets now, chat later.
struct MessageComposer: View {
    @Binding var text: String
    /// nil: no internal notes for this user — the lock isn't shown.
    var isInternal: Binding<Bool>?
    var publicPrompt: LocalizedStringKey = "Reply to customer…"
    var internalPrompt: LocalizedStringKey = "Add an internal note…"
    var isSending = false
    let send: () -> Void

    private var internalOn: Bool { isInternal?.wrappedValue ?? false }
    private var canSend: Bool {
        !isSending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            TextField(internalOn ? internalPrompt : publicPrompt, text: $text, axis: .vertical)
                .lineLimit(1 ... 6)
                .padding(.leading, 18)
                .padding(.vertical, 13)

            HStack(spacing: 0) {
                if let isInternal {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) { isInternal.wrappedValue.toggle() }
                    } label: {
                        Image(systemName: internalOn ? "lock" : "lock.open")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(internalOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                            .frame(width: 32, height: 40)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(internalOn ? "Internal note" : "Reply to customer")
                    .accessibilityHint("Switches between a reply and an internal note")
                }

                // Not .disabled: the system would dim it; an empty message
                // simply doesn't send.
                Button {
                    if canSend { send() }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.tint, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Send")
            }
            .padding(.leading, internalOn ? 6 : 0)
            .background(Color.accentColor.opacity(internalOn ? 0.16 : 0), in: .capsule)
            .padding(4)
        }
        // White like the cards. It floats over the conversation with no bar
        // behind it, so a hairline and a soft shadow keep it apart from a
        // white message card scrolling underneath.
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.separator, lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.08), radius: 10, y: 3)
    }
}

extension View {
    /// Pins a composer to the bottom of a detail panel: native bottom bar
    /// without its edge fade (the field floats over the content), kept
    /// above the iPad's floating tab bar where it reaches into the panel.
    func composerBar<Composer: View>(isShown: Bool, @ViewBuilder composer: () -> Composer) -> some View {
        modifier(ComposerBar(isShown: isShown, composer: composer()))
    }
}

private struct ComposerBar<Composer: View>: ViewModifier {
    let isShown: Bool
    let composer: Composer
    @Environment(\.floatingTabBarInset) private var tabBarInset

    func body(content: Content) -> some View {
        content
            .safeAreaBar(edge: .bottom) {
                if isShown {
                    composer
                        .padding(.horizontal)
                        .padding(.top, 8)
                        .padding(.bottom, 8 + tabBarInset)
                }
            }
            .scrollEdgeEffectHidden(true, for: .bottom)
    }
}

#Preview {
    @Previewable @State var text = ""
    @Previewable @State var isInternal = true
    VStack(spacing: 20) {
        MessageComposer(text: $text, isInternal: $isInternal) {}
        MessageComposer(text: .constant("Thanks, we're on it."), isInternal: .constant(false)) {}
        MessageComposer(text: $text) {}
    }
    .padding()
}
