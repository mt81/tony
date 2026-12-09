import Foundation
import TonyCore
import TonyUIModels

extension TaskEditor {
    typealias Edit = @MainActor (Action) -> Void

    static func occurrence(_ state: State, context: PresentationContext, edit: @escaping Edit) -> OccurrenceDataModel {
        let locale = context.locale
        let choices: [(Occurrence, String)] = [
            (.once, localized("Once", locale)),
            (.everyDay, Cadence.Interval(count: 1, unit: .day).text(locale: locale)),
            (.weekdays, localized("Weekdays", locale)),
            (.everyWeek, Cadence.Interval(count: 1, unit: .week).text(locale: locale)),
            (.everyTwoWeeks, Cadence.Interval(count: 2, unit: .week).text(locale: locale)),
            (.everyMonth, Cadence.Interval(count: 1, unit: .month).text(locale: locale)),
            (.everyYear, Cadence.Interval(count: 1, unit: .year).text(locale: locale)),
            (.custom, localized("Custom", locale))
        ]
        let picker = PickerDataModel(
            title: localized("Occurrence", locale),
            options: choices.map { .init(id: $0.0.rawValue, title: $0.1, isNone: $0.0 == .once) },
            selectedID: state.occurrence.rawValue,
            onSelect: TonyUIModels.Action(id: "occurrenceChanged") { id in Occurrence(rawValue: id).map { edit(.occurrenceChanged($0)) } }
        )

        return OccurrenceDataModel(
            menu: MenuRowDataModel(picker, value: occurrenceValue(state, locale: locale), accessibilityIdentifier: "occurrence"),
            custom: state.occurrence == .custom ? custom(state, locale: locale, edit: edit) : nil
        )
    }

    /// The custom frequency is the interval's unit and count; its days are the Days row's.
    private static func custom(_ state: State, locale: Locale, edit: @escaping Edit) -> CustomRepeatDataModel {
        let units: [(Cadence.Interval.Unit, String)] = [
            (.day, localized("Daily", locale)),
            (.week, localized("Weekly", locale)),
            (.month, localized("Monthly", locale)),
            (.year, localized("Yearly", locale))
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

    private static func occurrenceValue(_ state: State, locale: Locale) -> String {
        switch state.task.schedule {
        case .onceBetween, .onceAt: localized("Once", locale)
        case .repeating(let cadence): state.occurrence == .weekdays ? localized("Weekdays", locale) : cadence.interval.text(locale: locale)
        }
    }

    static func deadline(_ state: State, locale: Locale, edit: @escaping Edit) -> DeadlineDataModel {
        let kinds: [(DeadlineKind, String)] = [
            (.none, localized("None", locale)),
            (.exactlyAt, localized("Exactly at", locale)),
            (.anytimeBefore, localized("Anytime before", locale))
        ]
        return DeadlineDataModel(
            kind: PickerDataModel(
                title: localized("Deadline", locale),
                options: kinds.map { .init(id: $0.0.rawValue, title: $0.1) },
                selectedID: state.deadlineKind.rawValue,
                onSelect: TonyUIModels.Action(id: "deadlineKindChanged") { id in DeadlineKind(rawValue: id).map { edit(.deadlineKindChanged($0)) } }
            ),
            date: state.deadlineKind == .none
                ? nil
                : DatePickerDataModel(
                    title: localized("Date and time", locale),
                    date: state.deadline,
                    includesTime: true,
                    onChange: TonyUIModels.Action(id: "deadlineChanged") { edit(.deadlineChanged($0)) }
                )
        )
    }
}
