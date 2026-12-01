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

                VStack(spacing: TonySpacing.inset) {
                    ForEach(AgendaSamples.today.indices, id: \.self) { index in
                        AgendaItem(AgendaSamples.today[index])
                    }
                }
                .agendaCard(date: AgendaDateDataModel(weekday: "WED", day: "11", accessibilityLabel: "Wednesday 11 November"), isToday: true, isFirst: true, isLast: true)

                AreasChart(title: "How things are")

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

                Stat(StatDataModel(value: "12", label: "tasks done"))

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
        .background(TonyColor.surface)
    }

    private var chips: some View {
        ForEach(ChipDataModel.Style.allCases, id: \.self) { style in
            Chip(ChipDataModel(title: "Label", style: style))
        }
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
