import Foundation
import TonyCore
import TonyUIModels

extension TaskEditor {
    static func more(_ state: State, locale: Locale, edit: @escaping Edit) -> MoreDataModel {
        let effort = state.task.effort
        // The physical effort, then what stands out: a mental effort, a feeling.
        var summary = [text(effort.physical, locale: locale)]
        if effort.mental != .none {
            summary.append(text(effort.mental, locale: locale))
        }
        if effort.feeling != .neutral {
            summary.append(text(effort.feeling, locale: locale))
        }

        return MoreDataModel(
            disclosure: DisclosureDataModel(
                title: localized("More", locale),
                value: summary.joined(separator: " · "),
                isExpanded: state.isMoreExpanded,
                accessibilityIdentifier: "more",
                toggle: TonyUIModels.Action(id: "moreExpandedChanged") { edit(.moreExpandedChanged($0)) }
            ),
            details: state.isMoreExpanded ? details(state, locale: locale, edit: edit) : nil
        )
    }

    private static func details(_ state: State, locale: Locale, edit: @escaping Edit) -> MoreDetailsDataModel {
        let effort = state.task.effort

        return MoreDetailsDataModel(
            countedFrom: countedFrom(state, locale: locale, edit: edit),
            physical: effortMenu(
                title: localized("Physical effort", locale),
                options: Effort.Physical.allCases.map { .init(id: $0.rawValue, title: text($0, locale: locale), isNone: $0 == .none) },
                selected: effort.physical.rawValue,
                identifier: "physicalEffort"
            ) { id in Effort.Physical(rawValue: id).map { edit(.physicalEffortChanged($0)) } },
            mental: effortMenu(
                title: localized("Mental effort", locale),
                options: Effort.Mental.allCases.map { .init(id: $0.rawValue, title: text($0, locale: locale), isNone: $0 == .none) },
                selected: effort.mental.rawValue,
                identifier: "mentalEffort"
            ) { id in Effort.Mental(rawValue: id).map { edit(.mentalEffortChanged($0)) } },
            feeling: effortMenu(
                title: localized("Feeling", locale),
                options: Effort.Feeling.allCases.map { .init(id: $0.rawValue, title: text($0, locale: locale)) },
                selected: effort.feeling.rawValue,
                identifier: "feeling"
            ) { id in Effort.Feeling(rawValue: id).map { edit(.feelingChanged($0)) } },
            footer: state.effortWasRead ? localized("Tony read these from what you wrote. Change them if they’re off.", locale) : nil
        )
    }

    private static func countedFrom(_ state: State, locale: Locale, edit: @escaping Edit) -> CountedFromDataModel? {
        guard case .interval(_, let anchor) = state.task.cadence else { return nil }
        let start: Date? = if case .schedule(let start) = anchor { start } else { nil }

        return CountedFromDataModel(
            menu: MenuRowDataModel(
                PickerDataModel(
                    title: localized("Counted from", locale),
                    options: [.init(id: "lastTime", title: localized("Last time done", locale)), .init(id: "fixed", title: localized("Fixed schedule", locale))],
                    selectedID: start == nil ? "lastTime" : "fixed",
                    onSelect: TonyUIModels.Action(id: "countedFromChanged") { id in edit(.countedFromChanged(isFixed: id == "fixed")) }
                ),
                accessibilityIdentifier: "countedFrom"
            ),
            start: start.map { start in
                DatePickerDataModel(
                    title: localized("Starts", locale),
                    date: start,
                    onChange: TonyUIModels.Action(id: "scheduleStartChanged") { edit(.scheduleStartChanged($0)) }
                )
            }
        )
    }

    private static func effortMenu(
        title: String,
        options: [PickerDataModel.Option],
        selected: String,
        identifier: String,
        select: @escaping @MainActor (String) -> Void
    ) -> MenuRowDataModel {
        MenuRowDataModel(
            PickerDataModel(title: title, options: options, selectedID: selected, onSelect: TonyUIModels.Action(id: identifier, executionClosure: select)),
            accessibilityIdentifier: identifier
        )
    }

    private static func text(_ physical: Effort.Physical, locale: Locale) -> String {
        switch physical {
        case .none: localized("None (effort)", locale)
        case .light: localized("Light (effort)", locale)
        case .moderate: localized("Moderate", locale)
        case .hard: localized("Hard", locale)
        }
    }

    private static func text(_ mental: Effort.Mental, locale: Locale) -> String {
        switch mental {
        case .none: localized("None (effort)", locale)
        case .light: localized("Light (effort)", locale)
        case .focused: localized("Focused", locale)
        case .demanding: localized("Demanding", locale)
        }
    }

    private static func text(_ feeling: Effort.Feeling, locale: Locale) -> String {
        switch feeling {
        case .neutral: localized("Neutral", locale)
        case .tedious: localized("Tedious", locale)
        case .stressful: localized("Stressful", locale)
        case .enjoyable: localized("Enjoyable", locale)
        }
    }
}
