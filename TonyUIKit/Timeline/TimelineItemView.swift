import SwiftUI
import TonyUIModels

/// One row of a timeline section: a task with its ring in its area's colour, or a calendar event with its colour bar.
struct TimelineItemView: View {
    private let model: TimelineItemDataModel

    init(_ model: TimelineItemDataModel) {
        self.model = model
    }

    var body: some View {
        switch model {
        case .task(let task):
            row(title: task.title, detail: task.detail) {
                Circle()
                    .strokeBorder(Color(task.colour), lineWidth: TonySize.agendaCheckboxBorder)
                    .frame(width: TonySize.agendaCheckbox, height: TonySize.agendaCheckbox)
            }
        case .event(let event):
            row(title: event.title, detail: event.time) {
                RoundedRectangle(cornerRadius: TonyRadius.bar)
                    .fill(Color(event.colour))
                    .frame(width: TonySize.eventBarWidth, height: TonySize.eventBarHeight)
            }
        }
    }

    private func row(title: String, detail: String?, @ViewBuilder marker: () -> some View) -> some View {
        HStack(spacing: TonySpacing.medium) {
            marker()
                .frame(width: TonySize.marker)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: TonySpacing.titleGap) {
                Text(title)
                    .tonyText(.labelLarge)
                    .foregroundStyle(TonyColor.ink)
                if let detail {
                    Text(detail)
                        .tonyText(.caption)
                        .foregroundStyle(TonyColor.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Timeline items") {
    VStack(spacing: TonySpacing.inset) {
        ForEach(TimelineSamples.today.items) { item in
            TimelineItemView(item)
        }
    }
    .padding(TonySpacing.inset)
    .background(TonyColor.surfaceRaised)
    .tonyPreview()
}
#endif
