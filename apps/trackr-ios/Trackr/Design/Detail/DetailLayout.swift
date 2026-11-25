//
//  Building blocks for an item's detail panel (task, ticket) — the "calm"
//  layout: a white panel, no cards. Kicker ("KEY · Kind"), title, property
//  pills, a property list (grey label column, value next to it), a hairline,
//  then the sections (description, conversation/comments).
//
//  DetailCard / DetailRow are the card style used by the task form.
//

import SwiftUI
import TrackrKit

/// Scrolling column of the panel.
struct DetailScroll<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                content()
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
    }
}

/// "SIWEB-9 · Technical Issue" above the title: key in mono, then the kind
/// (a menu when editable). Neutral grey.
struct DetailKicker<Kind: View>: View {
    let key: String
    @ViewBuilder let kind: () -> Kind

    var body: some View {
        HStack(spacing: 6) {
            Text(key).font(.mono(.footnote))
            Text("·")
            kind()
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .tint(.secondary)
    }
}

/// Section heading: bold title, optional trailing note (a count).
struct DetailSectionHeader: View {
    let title: LocalizedStringKey
    var trailing: String?

    var body: some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            if let trailing {
                Text(trailing).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

/// "Label   value" row of the property list: a fixed grey label column,
/// the value starting right after it.
struct PropertyRow<Value: View>: View {
    let label: LocalizedStringKey
    /// `.center` for values that are controls, not text (tag chips, date
    /// pickers): they have no text baseline to line the label up with.
    var alignment: VerticalAlignment = .firstTextBaseline
    @ViewBuilder let value: () -> Value

    static var labelWidth: CGFloat { 96 }

    var body: some View {
        HStack(alignment: alignment, spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: Self.labelWidth, alignment: .leading)
            value()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 9)
    }
}

/// Capsule menu for a main property (status, priority): its marker, the
/// current value and a chevron. Light grey on the white panel.
struct MenuPill<Value: Identifiable & Equatable, Marker: View>: View {
    let options: [Value]
    let current: Value
    let label: (Value) -> String
    var isEnabled = true
    @ViewBuilder let marker: (Value) -> Marker
    let select: (Value) -> Void

    var body: some View {
        Menu {
            ForEach(options) { option in
                Button { select(option) } label: {
                    if option == current {
                        Label(label(option), systemImage: "checkmark")
                    } else {
                        Text(label(option))
                    }
                }
            }
        } label: {
            HStack(spacing: 7) {
                marker(current)
                Text(label(current)).font(.subheadline.weight(.medium))
                if isEnabled {
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color(.systemGray6), in: .capsule)
        }
        // A Menu tints its label with the accent; the pill is plain text.
        .tint(.primary)
        .disabled(!isEnabled)
    }
}

/// Avatars plus the names, e.g. for assignees.
struct PeopleLine: View {
    let users: [API.DisplayUser?]

    var body: some View {
        HStack(spacing: 8) {
            AvatarStack(users: users, size: 24)
            Text(users.map { $0?.name ?? "Unknown" }.joined(separator: ", "))
                .lineLimit(1)
        }
    }
}

// MARK: - Card style (task form)

/// White rounded card; rows inside are separated with `DetailDivider`.
struct DetailCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
    }
}

struct DetailDivider: View {
    var body: some View { Divider() }
}

/// "Label ……… value" row inside a DetailCard.
struct DetailRow<Value: View>: View {
    let label: LocalizedStringKey
    @ViewBuilder let value: () -> Value

    var body: some View {
        HStack(spacing: 12) {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            value()
                .lineLimit(1)
        }
        .padding(.vertical, 13)
    }
}
