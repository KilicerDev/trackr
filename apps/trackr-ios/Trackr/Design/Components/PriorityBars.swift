import SwiftUI
import TrackrKit

/// Web parity: four rising bars, `priority.bars` of them lit.
struct PriorityBars: View {
    let priority: TaskPriority

    var body: some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            ForEach(1 ... 4, id: \.self) { bar in
                RoundedRectangle(cornerRadius: 1)
                    .fill(bar <= priority.bars ? priority.color : Color.secondary.opacity(0.25))
                    .frame(width: 3, height: 3 + CGFloat(bar) * 2.5)
            }
        }
        .frame(height: 13, alignment: .bottom)
        .accessibilityElement()
        .accessibilityLabel("Priority \(priority.label)")
    }
}

#Preview {
    HStack(spacing: 16) {
        ForEach(TaskPriority.allCases) { PriorityBars(priority: $0) }
    }
    .padding()
}
