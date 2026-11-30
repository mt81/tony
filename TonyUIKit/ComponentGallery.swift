import SwiftUI
import TonyUIModels

/// Every component with the sample content of the Figma "Components" frame, to compare the two side by side.
/// Debug builds only: its text is sample data, not translated.
public struct ComponentGallery: View {
    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TonySpacing.section) {
                Text(verbatim: "Components")
                    .tonyText(.display)
                    .foregroundStyle(TonyColor.ink)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: TonySpacing.medium) { chips }
                    VStack(alignment: .leading, spacing: TonySpacing.medium) { chips }
                }

                TonyImage().frame(height: TonySize.touchTarget)

                VStack(spacing: 0) {
                    ForEach(timeline.indices, id: \.self) { index in
                        TimelineItem(timeline[index])
                    }
                }

                TaskRow(Self.row(icon: "🧺", title: "Laundry", subtitle: "Every week · wash, dry, fold", status: ChipDataModel(title: "Today")))
                TaskRow(
                    Self.row(
                        icon: "🥀",
                        title: "Water the plants",
                        subtitle: "Every 5 days after last time",
                        status: ChipDataModel(title: "Due", style: .warning),
                        isNeglected: true
                    )
                )

                HStack(alignment: .top, spacing: TonySpacing.medium) {
                    Tile(TileDataModel(icon: "🛏️", title: "Bed sheets", detail: "16 days since last time", colour: .yellow, isNeglected: true))
                    Stat(StatDataModel(value: "12", label: "tasks done"))
                }

                AreaRow(AreaRowDataModel(name: "Home", progress: 0.6, status: "Good"))

                CalendarCard(
                    CalendarCardDataModel(
                        title: "Calendar",
                        text: "Tony doesn't see your calendar yet, so he can't plan around your meetings.",
                        allow: ButtonDataModel(title: "Plan around my events", action: Action(id: "preview") { _ in })
                    )
                )

                YesterdayCard(
                    YesterdayCardDataModel(
                        title: "Yesterday",
                        text: "Tick what got done.",
                        items: [
                            ToggleDataModel(id: "plants", title: "Water the plants", isOn: true, onChange: Action(id: "preview") { _ in }),
                            ToggleDataModel(id: "laundry", title: "Fold the laundry", isOn: false, onChange: Action(id: "preview") { _ in }),
                        ],
                        plan: ButtonDataModel(title: "Plan today", action: Action(id: "preview") { _ in })
                    )
                )

                IllustrationView(.tony)
                    .frame(maxWidth: .infinity)

                FloatingButton(ButtonDataModel(title: "Add a task", systemImage: "plus", action: Action(id: "preview") { _ in }))

                MenuButton(
                    MenuDataModel(
                        title: "Day options",
                        systemImage: "ellipsis",
                        items: [
                            .init(button: ButtonDataModel(title: "Skip today", systemImage: "pause", action: Action(id: "preview") { _ in })),
                            .init(button: ButtonDataModel(title: "Keep today lighter", systemImage: "circle.lefthalf.filled", action: Action(id: "preview") { _ in }), isChecked: true),
                        ]
                    )
                )

                NoticeLine(NoticeLineDataModel(text: "Keep today lighter is on.", undo: ButtonDataModel(title: "Undo", action: Action(id: "preview") { _ in })))

                VStack(alignment: .leading, spacing: TonySpacing.small) {
                    ForEach(TonyTextStyle.allCases, id: \.self) { style in
                        Text(verbatim: String(describing: style)).tonyText(style)
                    }
                }
                .foregroundStyle(TonyColor.ink)
            }
            .padding(TonySpacing.page)
        }
        .background(TonyColor.canvas)
    }

    private var chips: some View {
        ForEach(ChipDataModel.Style.allCases, id: \.self) { style in
            Chip(ChipDataModel(title: "Label", style: style))
        }
    }

    private var timeline: [TimelineItemDataModel] {
        let check = ButtonDataModel(title: "Mark as done", action: Action(id: "preview") { _ in })
        return [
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
            .task(.init(icon: "🧺", time: "11:15", title: "Move laundry to the dryer", reason: "Right after your last morning meeting", check: check), isLast: false),
            .question(
                .init(
                    text: "A 20 min nap before the plants? Tony thinks it will feel easier after.",
                    answer: ButtonDataModel(title: "Add", action: Action(id: "preview") { _ in }),
                    close: ButtonDataModel(title: "Close", systemImage: "xmark", action: Action(id: "preview") { _ in })
                )
            ),
            .task(.init(icon: "🏋️", time: "Evening", title: "Gym", reason: "2 of 4 this week, or tomorrow. Your call.", check: check), isLast: true),
        ]
    }

    static func row(icon: String, title: String, subtitle: String, status: ChipDataModel, isNeglected: Bool = false) -> TaskRowDataModel {
        TaskRowDataModel(
            id: UUID(),
            icon: icon,
            title: title,
            subtitle: subtitle,
            status: status,
            isNeglected: isNeglected,
            accessibilityIdentifier: title,
            open: Action(id: "preview") { _ in },
            done: ButtonDataModel(title: "Done", systemImage: "checkmark", action: Action(id: "preview") { _ in }),
            delete: ButtonDataModel(title: "Delete", role: .destructive, action: Action(id: "preview") { _ in })
        )
    }
}

#if DEBUG
#Preview("Component gallery") {
    ComponentGallery()
}
#endif
