//
//  Popup contents for picking a day and a duration — custom, no system
//  date picker.
//

import SwiftUI
import TrackrKit

/// Month grid with quick picks. `day` is the server's "yyyy-MM-dd".
struct CalendarPopup: View {
    let day: String?
    let select: (String?) -> Void

    @State private var month: Date = .now
    @State private var direction: Edge = .trailing
    private let calendar = Calendar.current

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                quick("Heute", offset: 0)
                quick("Morgen", offset: 1)
                quick("+1 Woche", offset: 7)
            }

            HStack {
                Text(Format.monthTitle(month))
                    .font(.geist(15, .semibold))
                    .contentTransition(.numericText())
                Spacer()
                stepButton("chevron.left", by: -1)
                stepButton("chevron.right", by: 1)
            }
            .padding(.top, 4)

            let symbols = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
            HStack(spacing: 0) {
                ForEach(symbols, id: \.self) { s in
                    Text(s).font(.geist(11.5, .medium)).foregroundStyle(Palette.tertiary).frame(maxWidth: .infinity)
                }
            }

            grid
                .id(monthKey)
                .transition(.asymmetric(
                    insertion: .move(edge: direction).combined(with: .opacity),
                    removal: .move(edge: direction == .trailing ? .leading : .trailing).combined(with: .opacity)
                ))
                .clipped()

            if day != nil {
                Button {
                    select(nil)
                } label: {
                    Text("Datum entfernen")
                        .font(.geist(14, .medium))
                        .foregroundStyle(Palette.danger)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(Palette.dangerSoft.opacity(0.6), in: .rect(cornerRadius: 11))
                }
                .buttonStyle(.pressSoft)
            }
        }
        .padding(14)
        .onAppear { month = Day.date(from: day) ?? .now }
    }

    private var monthKey: String {
        let c = calendar.dateComponents([.year, .month], from: month)
        return "\(c.year ?? 0)-\(c.month ?? 0)"
    }

    private var grid: some View {
        let days = monthDays()
        let selected = day
        let today = Day.string(from: .now)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
            ForEach(Array(days.enumerated()), id: \.offset) { _, date in
                if let date {
                    let key = Day.string(from: date)
                    let isSelected = key == selected
                    Button {
                        select(key)
                    } label: {
                        Text("\(calendar.component(.day, from: date))")
                            .font(.geist(14, isSelected || key == today ? .semibold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? Palette.surface : Palette.ink)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background {
                                if isSelected {
                                    Circle().fill(Palette.ink)
                                } else if key == today {
                                    Circle().fill(Palette.lime)
                                }
                            }
                    }
                    .buttonStyle(.press)
                } else {
                    Color.clear.frame(minHeight: 34)
                }
            }
        }
    }

    /// Leading blanks (weeks start Monday), then every day of the month.
    private func monthDays() -> [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let count = calendar.range(of: .day, in: .month, for: month)?.count
        else { return [] }
        let weekday = calendar.component(.weekday, from: interval.start) // 1 = Sunday
        let blanks = (weekday + 5) % 7
        return Array(repeating: nil, count: blanks)
            + (0 ..< count).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
    }

    private func quick(_ title: String, offset: Int) -> some View {
        Button {
            select(Day.string(from: calendar.date(byAdding: .day, value: offset, to: .now) ?? .now))
        } label: {
            Text(title)
                .font(.geist(13, .medium))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(Palette.fill, in: .capsule)
        }
        .buttonStyle(.press)
    }

    private func stepButton(_ icon: String, by months: Int) -> some View {
        Button {
            direction = months > 0 ? .trailing : .leading
            animate(Motion.snappy) {
                month = calendar.date(byAdding: .month, value: months, to: month) ?? month
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: 30, height: 30)
                .background(Palette.fill, in: .circle)
        }
        .buttonStyle(.press)
    }
}

/// Duration quick picks plus a ±15 min stepper. Minutes; nil = none.
struct DurationPopup: View {
    var title = "Schätzung"
    let minutes: Int?
    var allowsClear = true
    let select: (Int?) -> Void

    @State private var value = 60
    private let presets = [15, 30, 60, 120, 240, 360, 480, 960]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PopupHeader(title: title).padding(.horizontal, -10)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(presets, id: \.self) { preset in
                    Button {
                        select(preset)
                    } label: {
                        Text(Format.duration(minutes: preset))
                            .font(.geist(13.5, .medium))
                            .foregroundStyle(minutes == preset ? Palette.surface : Palette.ink)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(minutes == preset ? Palette.ink : Palette.fill, in: .capsule)
                    }
                    .buttonStyle(.press)
                }
            }

            HStack(spacing: 8) {
                step("minus", -15)
                Text(Format.duration(minutes: value))
                    .font(.geist(17, .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(value)))
                    .frame(maxWidth: .infinity)
                step("plus", 15)
                Button {
                    select(value)
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Palette.limeInk)
                        .frame(width: 36, height: 36)
                        .background(Palette.lime, in: .circle)
                }
                .buttonStyle(.press)
            }

            if minutes != nil, allowsClear {
                Button {
                    select(nil)
                } label: {
                    Text("Entfernen")
                        .font(.geist(14, .medium))
                        .foregroundStyle(Palette.danger)
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.pressSoft)
            }
        }
        .padding(14)
        .onAppear { value = minutes ?? 60 }
    }

    private func step(_ icon: String, _ delta: Int) -> some View {
        Button {
            animate(Motion.snappy) { value = max(15, value + delta) }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Palette.ink)
                .frame(width: 36, height: 36)
                .background(Palette.fill, in: .circle)
        }
        .buttonStyle(.press)
        .buttonRepeatBehavior(.enabled)
    }
}

/// Tags: the current ones (tap to remove), suggestions, and a field.
struct TagsPopup: View {
    let tags: [String]
    let suggestions: [String]
    let change: ([String]) -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "number").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.tertiary)
                TextField("Tag hinzufügen…", text: $text)
                    .font(.geist(14.5))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(add)
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(Palette.fill, in: .capsule)

            if !tags.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(tags, id: \.self) { tag in
                        Button {
                            animate { change(tags.filter { $0 != tag }) }
                        } label: {
                            Pill(text: tag, tint: Tint(background: Palette.ink, dot: nil, text: Palette.surface), trailingIcon: "xmark")
                        }
                        .buttonStyle(.press)
                        .transition(.scale.combined(with: .opacity))
                    }
                }
            }

            let open = suggestions.filter { !tags.contains($0) && (text.isEmpty || $0.localizedCaseInsensitiveContains(text)) }
            if !open.isEmpty {
                PopupHeader(title: "Vorschläge").padding(.horizontal, -10)
                FlowLayout(spacing: 6) {
                    ForEach(open.prefix(14), id: \.self) { tag in
                        Button {
                            animate { change(tags + [tag]) }
                        } label: {
                            Pill(text: tag)
                        }
                        .buttonStyle(.press)
                    }
                }
            }
        }
        .padding(14)
        .onAppear { focused = suggestions.isEmpty }
    }

    private func add() {
        let tag = text.trimmingCharacters(in: .whitespaces).lowercased()
        text = ""
        guard !tag.isEmpty, !tags.contains(tag) else { return }
        animate { change(tags + [tag]) }
    }
}

/// Wrapping row layout for chips.
nonisolated struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height } + CGFloat(max(0, rows.count - 1)) * (lineSpacing ?? spacing)
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + (lineSpacing ?? spacing)
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}
