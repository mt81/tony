import SwiftUI
import TonyUIModels

/// One entry of the Today timeline: something done or over, now, a task, or meetings. A rail on the left joins the entries;
/// what is done or over is dimmed, with a checkmark. A task's ring marks it done; its other actions are in its context menu.
public struct TimelineItem: View {
    private let model: TimelineItemDataModel
    @ScaledMetric(relativeTo: .body) private var railWidth = TonySize.iconCircle
    @ScaledMetric(relativeTo: .caption) private var markerOffset = TonySize.markerOffset

    public init(_ model: TimelineItemDataModel) {
        self.model = model
    }

    public var body: some View {
        HStack(alignment: .top, spacing: TonySpacing.medium) {
            rail
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, isLast ? 0 : TonySpacing.timeline)
        }
    }

    private var rail: some View {
        VStack(spacing: 0) {
            if hasLineAbove {
                line(TonyColor.ring)
                    .frame(height: markerOffset)
            }
            marker
            if !isLast {
                line(TonyColor.ring)
                    .frame(maxHeight: .infinity)
            }
        }
        .frame(width: railWidth)
    }

    private func line(_ colour: Color) -> some View {
        Rectangle()
            .fill(colour)
            .frame(width: TonySize.rail)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var marker: some View {
        switch model {
        case .past:
            CheckMarker(isChecked: true)
                .opacity(TonyOpacity.done)
        case .now:
            ring(TonyColor.accentText)
                .frame(height: TonySize.nowMarkerHeight)
                .accessibilityHidden(true)
        case .task(let item, _):
            checkButton(item)
                .frame(height: item.now == nil ? nil : TonySize.nowMarkerHeight)
        case .day:
            ring(TonyColor.ring)
                .padding(.top, TonySpacing.textGap)
                .accessibilityHidden(true)
        case .question:
            EmptyView()
        case .meetings:
            Circle()
                .fill(TonyColor.ink)
                .frame(width: TonySize.meetingsDot, height: TonySize.meetingsDot)
                .frame(height: TonySize.meetingsMarkerHeight)
                .accessibilityHidden(true)
        }
    }

    private func ring(_ colour: Color) -> some View {
        Circle()
            .strokeBorder(colour, lineWidth: TonySize.border)
            .frame(width: TonySize.marker, height: TonySize.marker)
    }

    private func checkButton(_ item: TimelineItemDataModel.TaskItem) -> some View {
        Button {
            item.check.action.execute()
        } label: {
            ring(item.now != nil ? TonyColor.accentText : item.isNeglected ? TonyColor.warning : TonyColor.ring)
                .contentShape(.rect.inset(by: (TonySize.marker - TonySize.touchTarget) / 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.check.title)
        .accessibilityIdentifier(ifPresent: item.check.accessibilityIdentifier)
    }

    @ViewBuilder private var content: some View {
        switch model {
        case .past(let item):
            VStack(alignment: .leading, spacing: TonySpacing.textGap) {
                Text(item.time).tonyText(.labelSmall)
                Text(item.title).tonyText(.labelLarge)
            }
            .foregroundStyle(TonyColor.ink)
            .opacity(TonyOpacity.done)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.accessibilityLabel)
        case .now(let text):
            Text(text)
                .tonyText(.label)
                .foregroundStyle(TonyColor.accentText)
                .padding(.top, TonySpacing.tight)
        case .task(let item, _):
            VStack(alignment: .leading, spacing: TonySpacing.textGap) {
                if let now = item.now {
                    Text(now).tonyText(.label).foregroundStyle(TonyColor.accentText)
                } else if let time = item.time {
                    Text(time).tonyText(.labelSmall).foregroundStyle(TonyColor.ink)
                }
                Text(verbatim: "\(item.icon) \(item.title)").tonyText(.labelLarge).foregroundStyle(TonyColor.ink)
                Text(item.reason).tonyText(.bodySmall).foregroundStyle(item.isNeglected ? TonyColor.warning : TonyColor.ink)
            }
            .padding(.top, item.now == nil ? 0 : TonySpacing.tight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(ifPresent: item.accessibilityIdentifier)
            .contextMenu {
                ForEach(item.actions.indices, id: \.self) { index in
                    let action = item.actions[index]
                    Button(action.title) { action.action.execute() }
                        .disabled(!action.isEnabled)
                        .accessibilityIdentifier(ifPresent: action.accessibilityIdentifier)
                }
            }
        case .question:
            EmptyView()
        case .day(let time, let title, _):
            VStack(alignment: .leading, spacing: TonySpacing.textGap) {
                Text(time).tonyText(.labelSmall)
                Text(title).tonyText(.labelLarge)
            }
            .foregroundStyle(TonyColor.ink)
            .accessibilityElement(children: .combine)
        case .meetings(let time, let title, let detail):
            VStack(alignment: .leading, spacing: TonySpacing.hairline) {
                Text(time).tonyText(.labelSmall)
                Text(title).tonyText(.label)
                Text(detail).tonyText(.caption)
            }
            .foregroundStyle(TonyColor.ink)
            .opacity(TonyOpacity.meetings)
            .accessibilityElement(children: .combine)
        }
    }

    /// Tasks and what is past start with a stretch of rail, so their marker lines up with their name; the task to do now does not.
    private var hasLineAbove: Bool {
        switch model {
        case .task(let item, _): item.now == nil
        case .past: true
        default: false
        }
    }

    private var isLast: Bool {
        switch model {
        case .task(_, let isLast), .day(_, _, let isLast): isLast
        default: false
        }
    }
}

#if DEBUG
#Preview("Timeline items") {
    let check = ButtonDataModel(title: "Mark as done", action: Action(id: "preview") { _ in })
    let items: [TimelineItemDataModel] = [
        .past(.init(time: "7:15", title: "Sync with the Paris team", accessibilityLabel: "7:15, Sync with the Paris team, over")),
        .past(.init(time: "7:40", title: "Empty the dishwasher", accessibilityLabel: "7:40, Empty the dishwasher, done")),
        .task(
            .init(
                icon: "🧺",
                time: "8:30",
                title: "Start a load of laundry",
                reason: "Before your 10:00 meetings. It runs on its own.",
                actions: ["Later", "Not today"].map { ButtonDataModel(title: $0, action: Action(id: "preview") { _ in }) },
                check: check,
                now: "8:30 · a good moment to start"
            ),
            isLast: false
        ),
        .meetings(time: "10:00", title: "Daily scrum · Weekly sync · 1 more", detail: "until 11:00"),
        .meetings(time: "13:00", title: "Planning review", detail: "1 hr"),
        .task(.init(icon: "🪴", time: "3:30", title: "Water the plants", reason: "5 days since last time", check: check, isNeglected: true), isLast: false),
        .task(.init(icon: "🏋️", time: "18:00", title: "Gym", reason: "Kept for the evening.", check: check), isLast: true),
    ]
    return ScrollView {
        VStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { index in
                TimelineItem(items[index])
            }
        }
    }
    .tonyPreview()
}

#Preview("Timeline, next days") {
    VStack(spacing: 0) {
        TimelineItem(.day(time: "Thursday", title: "Meal prep · Gym", isLast: false))
        TimelineItem(.day(time: "Friday", title: "Bed sheets", isLast: false))
        TimelineItem(.day(time: "Sunday", title: "Nothing planned", isLast: true))
    }
    .tonyPreview()
}

#Preview("Timeline, nothing soon") {
    let check = ButtonDataModel(title: "Mark as done", action: Action(id: "preview") { _ in })
    VStack(spacing: 0) {
        TimelineItem(.now(text: "Now"))
        TimelineItem(.task(.init(icon: "🏋️", time: "18:00", title: "Gym", reason: "Kept for the evening.", check: check), isLast: true))
    }
    .tonyPreview()
}
#endif
