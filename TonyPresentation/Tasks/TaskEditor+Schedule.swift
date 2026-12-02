import Foundation
import TonyCore
import TonyUIModels

extension TaskEditor {
    typealias Edit = @MainActor (Action) -> Void

    static func repeats(_ state: State, context: PresentationContext, edit: @escaping Edit) -> RepeatsDataModel {
        let locale = context.locale
        let choices: [(Repeats, String)] = [
            (.never, localized("Never", locale)),
            (.everyDay, Cadence.Interval(count: 1, unit: .day).text(locale: locale)),
            (.weekdays, localized("Weekdays", locale)),
            (.everyWeek, Cadence.Interval(count: 1, unit: .week).text(locale: locale)),
            (.everyTwoWeeks, Cadence.Interval(count: 2, unit: .week).text(locale: locale)),
            (.everyMonth, Cadence.Interval(count: 1, unit: .month).text(locale: locale)),
            (.everyYear, Cadence.Interval(count: 1, unit: .year).text(locale: locale)),
            (.timesAWeek, localized("Times a week", locale)),
            (.custom, localized("Custom", locale)),
        ]
        let picker = PickerDataModel(
            title: localized("Repeats", locale),
            options: choices.map { .init(id: $0.0.rawValue, title: $0.1, isNone: $0.0 == .never) },
            selectedID: state.repeats.rawValue,
            onSelect: TonyUIModels.Action(id: "repeatsChanged") { id in Repeats(rawValue: id).map { edit(.repeatsChanged($0)) } }
        )

        return RepeatsDataModel(
            menu: MenuRowDataModel(picker, value: repeatsValue(state, context: context), accessibilityIdentifier: "repeats"),
            target: state.repeats == .timesAWeek
                ? StepperDataModel(
                    title: localized("Target", locale),
                    valueText: localized("\(state.timesPerWeek) a week", locale),
                    value: state.timesPerWeek,
                    range: 1...7,
                    onChange: TonyUIModels.Action(id: "timesPerWeekChanged") { edit(.timesPerWeekChanged($0)) }
                )
                : nil,
            custom: state.repeats == .custom ? custom(state, context: context, edit: edit) : nil
        )
    }

    /// The custom frequency is the interval's unit, or weekly on fixed weekdays.
    private static func custom(_ state: State, context: PresentationContext, edit: @escaping Edit) -> CustomRepeatDataModel {
        let locale = context.locale
        let units: [(Cadence.Interval.Unit, String)] = [
            (.day, localized("Daily", locale)),
            (.week, localized("Weekly", locale)),
            (.month, localized("Monthly", locale)),
            (.year, localized("Yearly", locale)),
        ]
        let selectedWeekdays = state.task.requirements.weekdays
        let unit = selectedWeekdays.isEmpty ? state.task.cadence?.interval.unit ?? .week : .week
        let weekdays: [LabelToggleDataModel] =
            unit == .week
            ? context.calendar.orderedWeekdays(locale: locale).map { day in
                let name = day.name.capitalized(with: locale)
                return LabelToggleDataModel(
                    id: day.weekday.rawValue,
                    label: String(name.prefix(1)),
                    title: name,
                    isOn: selectedWeekdays.contains(day.weekday),
                    onChange: TonyUIModels.Action(id: "weekdayToggled", parameters: day.weekday) { weekday, isOn in edit(.weekdayToggled(weekday, isOn: isOn)) }
                )
            }
            : []

        return CustomRepeatDataModel(
            frequency: MenuRowDataModel(
                PickerDataModel(
                    title: localized("Frequency", locale),
                    options: units.map { .init(id: $0.0.rawValue, title: $0.1) },
                    selectedID: unit.rawValue,
                    onSelect: TonyUIModels.Action(id: "customUnitChanged") { id in Cadence.Interval.Unit(rawValue: id).map { edit(.customUnitChanged($0)) } }
                )
            ),
            count: selectedWeekdays.isEmpty ? (state.task.cadence?.interval).map { interval in
                StepperDataModel(
                    title: interval.text(locale: locale),
                    value: interval.count,
                    range: 1...interval.unit.maximumCount,
                    onChange: TonyUIModels.Action(id: "intervalCountChanged") { edit(.intervalCountChanged($0)) }
                )
            } : nil,
            weekdays: weekdays
        )
    }

    private static func repeatsValue(_ state: State, context: PresentationContext) -> String {
        let locale = context.locale
        let weekdays = state.task.requirements.weekdays
        switch state.task.schedule {
        case .once, .rest:
            return localized("Never", locale)
        case .repeating where !weekdays.isEmpty && weekdays == TaskEditor.workweek:
            return localized("Weekdays", locale)
        case .repeating where !weekdays.isEmpty:
            let names = context.calendar.orderedWeekdays(locale: locale).filter { weekdays.contains($0.weekday) }.map(\.name)
            return localized("Every \(names.formatted(.list(type: .and).locale(locale)))", locale)
        case .repeating(let cadence):
            return cadence.interval.text(locale: locale)
        case .goal(let goal):
            return localized("\(goal.target) times a week", locale)
        }
    }

    static func deadline(_ state: State, locale: Locale, edit: @escaping Edit) -> DeadlineDataModel {
        DeadlineDataModel(
            toggle: ToggleDataModel(
                id: "deadline",
                title: localized("Deadline", locale),
                value: state.hasDeadline ? state.deadline.formatted(.dateTime.day().month(.abbreviated).locale(locale)) : nil,
                isOn: state.hasDeadline,
                accessibilityIdentifier: "deadline",
                onChange: TonyUIModels.Action(id: "deadlineToggled") { edit(.deadlineToggled($0)) }
            ),
            date: state.hasDeadline
                ? DatePickerDataModel(title: localized("Date", locale), date: state.deadline, onChange: TonyUIModels.Action(id: "deadlineChanged") { edit(.deadlineChanged($0)) })
                : nil
        )
    }
}
