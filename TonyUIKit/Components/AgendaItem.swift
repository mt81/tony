import SwiftUI
import TonyUIModels

/// One row of a day in the agenda: a task with its checkbox, a meeting with its colour bar, something done, a question,
/// the now line, or a later day with nothing on it. In a list, swiping a task left shows its other actions.
public struct AgendaItem: View {
    private let model: AgendaItemDataModel
    @ScaledMetric(relativeTo: .body) private var titleHeight = TonyTextStyle.labelLarge.lineHeight
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(_ model: AgendaItemDataModel) {
        self.model = model
    }

    public var body: some View {
        switch model {
        case .task(let item):
            task(item)
        case .event(let event):
            row(title: event.title, meta: event.time) {
                bar(event.colour.map { Color(red: $0.red, green: $0.green, blue: $0.blue) } ?? TonyColor.line)
            }
            .accessibilityElement(children: .combine)
        case .done(let item):
            HStack(spacing: TonySpacing.medium) {
                CheckMarker(isChecked: true, diameter: TonySize.agendaCheckbox)
                    .frame(width: TonySize.marker)
                Text(item.title)
                    .tonyText(.labelLarge)
                    .foregroundStyle(TonyColor.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.accessibilityLabel)
        case .question(let question):
            AgendaQuestion(question)
        case .now(let text):
            NowLine()
                .accessibilityElement()
                .accessibilityLabel(text)
        case .charge(let time, let value):
            Text(verbatim: "\(time) · \(value)")
                .tonyText(.caption)
                .foregroundStyle(TonyColor.accentText)
                .padding(.leading, TonySize.marker + TonySpacing.medium)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .nothingPlanned(let title, let detail):
            row(title: title, meta: detail) { bar(TonyColor.line) }
                .accessibilityElement(children: .combine)
        }
    }

    private func task(_ item: AgendaItemDataModel.TaskItem) -> some View {
        let meta = [item.time, item.reason].compactMap(\.self).joined(separator: " · ")
        // The waiting and neglected moods set the text in a box of its own, closer to the checkbox.
        let isBoxed = item.state == .waiting || item.state == .neglected
        return HStack(alignment: .top, spacing: isBoxed ? TonySpacing.xSmall : TonySpacing.medium) {
            checkbox(item)
                .frame(width: TonySize.marker, height: titleHeight)
                // Level with the title inside its box.
                .padding(.top, item.state == .neglected ? TonySpacing.small : item.state == .waiting ? TonySpacing.xSmall : 0)
            VStack(alignment: .leading, spacing: TonySpacing.titleGap) {
                Text(item.title)
                    .tonyText(.labelLarge)
                    .foregroundStyle(TonyColor.ink)
                Text(meta)
                    .tonyText(.caption)
                    .foregroundStyle(metaColour(item.state))
                    .lineLimit(metaLineLimit)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, isBoxed ? TonySpacing.small : 0)
            .padding(.vertical, item.state == .neglected ? TonySpacing.small : item.state == .waiting ? TonySpacing.xSmall : 0)
            .background(item.state == .neglected ? TonyColor.warningSoft : .clear, in: .rect(cornerRadius: TonyRadius.card))
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(ifPresent: item.accessibilityIdentifier)
            .accessibilityActions {
                ForEach([item.moveEarlier, item.moveLater].compactMap(\.self), id: \.title) { move in
                    Button(move.title) { move.action.execute() }
                }
            }
        }
        .padding(.vertical, item.state == .waiting ? TonySpacing.small : 0)
        .opacity(item.state == .waiting ? TonyOpacity.waiting : 1)
        .overlay(alignment: .topLeading) {
            if item.state == .now {
                NowLine()
                    .offset(y: titleHeight - TonySize.nowDot / 2)
                    .accessibilityHidden(true)
            }
        }
        .swipeActions(edge: .trailing) {
            ForEach(item.actions, id: \.title, content: ButtonView.init)
        }
    }

    @ViewBuilder
    private func checkbox(_ item: AgendaItemDataModel.TaskItem) -> some View {
        let ring = Circle()
            .strokeBorder(Self.colour(item.colour), lineWidth: TonySize.agendaCheckboxBorder)
            .background(item.state == .now ? TonyColor.surfaceRaised : .clear, in: .circle)
            .frame(width: TonySize.agendaCheckbox, height: TonySize.agendaCheckbox)
        if let check = item.check {
            Button {
                check.action.execute()
            } label: {
                ring.contentShape(.rect.inset(by: (TonySize.agendaCheckbox - TonySize.touchTarget) / 2))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(check.title)
            .accessibilityIdentifier(ifPresent: check.accessibilityIdentifier)
        } else {
            ring.accessibilityHidden(true)
        }
    }

    /// A row with a colour bar: a meeting, or a day with nothing planned.
    private func row(title: String, meta: String, @ViewBuilder marker: () -> some View) -> some View {
        HStack(spacing: TonySpacing.medium) {
            marker()
                .frame(width: TonySize.marker)
            VStack(alignment: .leading, spacing: TonySpacing.titleGap) {
                Text(title).tonyText(.labelLarge).foregroundStyle(TonyColor.ink)
                Text(meta).tonyText(.caption).foregroundStyle(TonyColor.muted).lineLimit(metaLineLimit)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func bar(_ colour: Color) -> some View {
        RoundedRectangle(cornerRadius: TonyRadius.bar)
            .fill(colour)
            .frame(width: TonySize.eventBarWidth, height: TonySize.eventBarHeight)
            .accessibilityHidden(true)
    }

    /// One line, as in Figma; at the accessibility sizes it wraps, so nothing is cut.
    private var metaLineLimit: Int? {
        dynamicTypeSize.isAccessibilitySize ? nil : 1
    }

    private func metaColour(_ state: AgendaItemDataModel.TaskItem.State) -> Color {
        switch state {
        case .now: TonyColor.accentText
        case .neglected: TonyColor.warning
        case .planned, .waiting: TonyColor.muted
        }
    }

    static func colour(_ colour: AreaColour) -> Color {
        switch colour {
        case .yellow: TonyColor.areaYellow
        case .green: TonyColor.areaGreen
        case .blue: TonyColor.areaBlue
        case .orange: TonyColor.areaOrange
        case .teal: TonyColor.areaTeal
        case .indigo: TonyColor.areaIndigo
        }
    }
}

/// The red line across the agenda at the current time, starting just left of the checkboxes.
struct NowLine: View {
    var body: some View {
        HStack(spacing: 0) {
            Circle()
                .fill(TonyColor.nowLine)
                .frame(width: TonySize.nowDot, height: TonySize.nowDot)
            Rectangle()
                .fill(TonyColor.nowLine)
                .frame(height: TonySize.nowLine)
        }
        .padding(.leading, -(TonySpacing.inset - TonySpacing.textGap))
    }
}

/// A question Tony asks in the agenda: its text, then the button that answers it and Dismiss.
struct AgendaQuestion: View {
    private let model: AgendaItemDataModel.Question

    init(_ model: AgendaItemDataModel.Question) {
        self.model = model
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TonySpacing.small) {
            Text(model.text)
                .tonyText(.body)
                .foregroundStyle(TonyColor.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: TonySpacing.medium) {
                CompactButton(model.answer, style: .primary)
                CompactButton(model.dismiss, style: .secondary)
            }
        }
        .padding(EdgeInsets(top: TonySpacing.tight, leading: TonySpacing.panelInset, bottom: TonySpacing.inset, trailing: TonySpacing.small))
    }
}

/// A small pill button: black, or text only.
public struct CompactButton: View {
    public enum Style {
        case primary
        case secondary
    }

    private let model: ButtonDataModel
    private let style: Style
    @ScaledMetric(relativeTo: .body) private var height = TonySize.compactButton

    public init(_ model: ButtonDataModel, style: Style) {
        self.model = model
        self.style = style
    }

    public var body: some View {
        Button {
            model.action.execute()
        } label: {
            Text(model.title)
                .tonyText(.labelLarge)
                .foregroundStyle(style == .primary ? TonyColor.onCta : TonyColor.ink)
                .padding(.horizontal, style == .primary ? TonySpacing.page : TonySpacing.xSmall)
                .frame(minHeight: height)
                .background(style == .primary ? TonyColor.cta : .clear, in: .capsule)
                .frame(minHeight: TonySize.touchTarget)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(ifPresent: model.accessibilityIdentifier)
    }
}

/// Sample rows of the Figma "Agenda" components, for the previews and the component gallery.
@MainActor
enum AgendaSamples {
    static let check = ButtonDataModel(title: "Mark as done", action: Action(id: "preview") { _ in })

    static let today: [AgendaItemDataModel] = [
        .done(.init(title: "Sync with the Paris team", accessibilityLabel: "7:15, Sync with the Paris team, over")),
        .done(.init(title: "Empty the dishwasher", accessibilityLabel: "7:40, Empty the dishwasher, done")),
        .task(.init(title: "Start a load of laundry", time: "8:30", reason: "before your meetings", colour: .blue, state: .now, check: check)),
        .event(.init(title: "Daily scrum", time: "10:00 – 10:15", colour: CalendarColour(red: 0.11, green: 0.68, blue: 0.97))),
        .event(.init(title: "Weekly sync", time: "10:15 – 10:45", colour: CalendarColour(red: 0.69, green: 0.32, blue: 0.87))),
        .task(.init(title: "Move laundry to the dryer", time: "11:15", reason: "washed yesterday, still in the washer", colour: .blue, state: .waiting, check: check)),
        .charge(time: "12:00", value: "62%"),
        .question(
            .init(
                text: "A 20 min nap before the plants? Tony thinks they'll feel easier after.",
                answer: ButtonDataModel(title: "Add", action: Action(id: "preview") { _ in }),
                dismiss: ButtonDataModel(title: "Dismiss", action: Action(id: "preview") { _ in })
            )
        ),
        .task(.init(title: "Water the plants", time: "3:30", reason: "5 days since last time", colour: .green, state: .neglected, check: check)),
        .task(.init(title: "Gym", time: "Evening", reason: "2 of 4 this week, your call", colour: .orange, check: check)),
        .now(text: "Now"),
    ]
}

#if DEBUG
#Preview("Agenda items") {
    VStack(spacing: TonySpacing.inset) {
        ForEach(AgendaSamples.today.indices, id: \.self) { index in
            AgendaItem(AgendaSamples.today[index])
        }
        AgendaItem(.nothingPlanned(title: "Nothing planned", detail: "Rest day"))
    }
    .padding(TonySpacing.inset)
    .background(TonyColor.surfaceRaised)
    .tonyPreview()
}

#Preview("Agenda items, largest text") {
    VStack(spacing: TonySpacing.inset) {
        ForEach(AgendaSamples.today.indices, id: \.self) { index in
            AgendaItem(AgendaSamples.today[index])
        }
    }
    .padding(TonySpacing.inset)
    .background(TonyColor.surfaceRaised)
    .tonyPreview()
    .dynamicTypeSize(.accessibility5)
}
#endif
