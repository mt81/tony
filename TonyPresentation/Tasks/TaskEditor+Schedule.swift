import Foundation
import TonyCore
import TonyUIModels

extension TaskEditor {
    typealias Edit = @MainActor (Action) -> Void

    static func type(_ state: State, locale: Locale, edit: @escaping Edit) -> MenuRowDataModel {
        let types: [(TaskType, String)] = [
            (.task, localized("Task", locale)),
            (.goal, localized("Goal", locale)),
        ]
        return MenuRowDataModel(
            PickerDataModel(
                title: localized("Type", locale),
                options: types.map { .init(id: $0.0.rawValue, title: $0.1) },
                selectedID: state.type.rawValue,
                onSelect: TonyUIModels.Action(id: "typeChanged") { id in TaskType(rawValue: id).map { edit(.typeChanged($0)) } }
            ),
            accessibilityIdentifier: "type"
        )
    }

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
            (.custom, localized("Custom", locale)),
        ]
        let picker = PickerDataModel(
            title: localized("Repeats", locale),
            options: choices.map { .init(id: $0.0.rawValue, title: $0.1, isNone: $0.0 == .never) },
            selectedID: state.repeats.rawValue,
            onSelect: TonyUIModels.Action(id: "repeatsChanged") { id in Repeats(rawValue: id).map { edit(.repeatsChanged($0)) } }
        )

        return RepeatsDataModel(
            menu: MenuRowDataModel(picker, value: repeatsValue(state, locale: locale), accessibilityIdentifier: "repeats"),
            custom: state.repeats == .custom ? custom(state, locale: locale, edit: edit) : nil
        )
    }

    /// A goal's Target and Frequency. The target goes up to the days the goal allows in a week.
    static func goal(_ goal: Goal, state: State, locale: Locale, edit: @escaping Edit) -> GoalDataModel {
        let frequencies: [(Goal.Period, String)] = [
            (.day, localized("Daily", locale)),
            (.week, localized("Weekly", locale)),
        ]
        return GoalDataModel(
            target: StepperDataModel(
                title: localized("Target", locale),
                valueText: goal.target.formatted(.number.locale(locale)),
                value: goal.target,
                range: 1...Goal.maximumTarget(for: goal.period, allowedDayCount: state.task.requirements.allowedDayCount),
                onChange: TonyUIModels.Action(id: "targetChanged") { edit(.targetChanged($0)) }
            ),
            frequency: MenuRowDataModel(
                PickerDataModel(
                    title: localized("Frequency", locale),
                    options: frequencies.map { .init(id: $0.0.rawValue, title: $0.1) },
                    selectedID: goal.period.rawValue,
                    onSelect: TonyUIModels.Action(id: "periodChanged") { id in Goal.Period(rawValue: id).map { edit(.periodChanged($0)) } }
                ),
                accessibilityIdentifier: "goalFrequency"
            )
        )
    }

    /// The custom frequency is the interval's unit and count; its days are the Days row's.
    private static func custom(_ state: State, locale: Locale, edit: @escaping Edit) -> CustomRepeatDataModel {
        let units: [(Cadence.Interval.Unit, String)] = [
            (.day, localized("Daily", locale)),
            (.week, localized("Weekly", locale)),
            (.month, localized("Monthly", locale)),
            (.year, localized("Yearly", locale)),
        ]
        let interval = state.task.cadence?.interval

        return CustomRepeatDataModel(
            frequency: MenuRowDataModel(
                PickerDataModel(
                    title: localized("Frequency", locale),
                    options: units.map { .init(id: $0.0.rawValue, title: $0.1) },
                    selectedID: (interval?.unit ?? .week).rawValue,
                    onSelect: TonyUIModels.Action(id: "customUnitChanged") { id in Cadence.Interval.Unit(rawValue: id).map { edit(.customUnitChanged($0)) } }
                )
            ),
            count: interval.map { interval in
                StepperDataModel(
                    title: interval.text(locale: locale),
                    value: interval.count,
                    range: 1...interval.unit.maximumCount,
                    onChange: TonyUIModels.Action(id: "intervalCountChanged") { edit(.intervalCountChanged($0)) }
                )
            }
        )
    }

    private static func repeatsValue(_ state: State, locale: Locale) -> String {
        switch state.task.schedule {
        case .once, .rest, .goal: localized("Never", locale)
        case .repeating(let cadence): state.repeats == .weekdays ? localized("Weekdays", locale) : cadence.interval.text(locale: locale)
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
