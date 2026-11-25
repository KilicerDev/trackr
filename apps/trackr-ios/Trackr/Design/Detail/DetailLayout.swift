//
//  Building blocks for an item's detail panel (task, ticket, …): a plain
//  header, pill menus for the main properties, bold section titles over
//  white cards. The panel itself keeps the inspector's material (iPad) or
//  the sheet's grey (iPhone, set by InspectorStack).
//

import SwiftUI
import TrackrKit

/// Scrolling column of detail sections.
struct DetailScroll<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                content()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
    }
}

/// Kind line (e.g. "Bug", "Technical Issue") over the large title.
struct DetailHeader<Kind: View>: View {
    let title: String
    @ViewBuilder let kind: () -> Kind

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            kind()
            Text(title)
                .font(.title2.weight(.bold))
                .textSelection(.enabled)
        }
    }
}

/// Icon + label in the kind's color, for DetailHeader.
struct KindLabel: View {
    let text: String
    let systemImage: String
    let color: Color
    var showsChevron = false

    var body: some View {
        HStack(spacing: 4) {
            Label(text, systemImage: systemImage)
            if showsChevron {
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(color)
    }
}

/// Bold title with an optional trailing note (a count, "2 of 3"), then
/// the content — usually a DetailCard.
struct DetailSection<Content: View>: View {
    let title: LocalizedStringKey
    var trailing: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                if let trailing {
                    Text(trailing).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            content()
        }
    }
}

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

/// Capsule menu for a main property (status, priority): its marker, the
/// current value and a chevron; the menu lists all values.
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
            HStack(spacing: 6) {
                marker(current)
                Text(label(current)).font(.subheadline.weight(.medium))
                if isEnabled {
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color(.secondarySystemGroupedBackground), in: .capsule)
        }
        // A Menu tints its label with the accent; the pill reads as plain text.
        .tint(.primary)
        .disabled(!isEnabled)
    }
}

/// Avatars plus the names, e.g. for assignees.
struct PeopleLine: View {
    let users: [API.DisplayUser?]

    var body: some View {
        HStack(spacing: 8) {
            AvatarStack(users: users, size: 22)
            Text(users.map { $0?.name ?? "Unknown" }.joined(separator: ", "))
        }
    }
}
