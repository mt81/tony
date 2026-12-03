import Foundation
import TonyCore
import TonyUIModels

extension TaskEditor {
    static func location(_ requirements: Requirements, locale: Locale, edit: @escaping Edit) -> MenuRowDataModel {
        let anywhere = "anywhere"
        let options: [PickerDataModel.Option] = [
            .init(id: anywhere, title: localized("Anywhere", locale), isNone: true),
            .init(id: Location.home.rawValue, title: localized("At home", locale)),
            .init(id: Location.office.rawValue, title: localized("At the office", locale)),
        ]
        let selectedID = requirements.location.map(\.rawValue).flatMap { id in options.contains { $0.id == id } ? id : nil } ?? anywhere

        return MenuRowDataModel(
            PickerDataModel(
                title: localized("Where", locale),
                options: options,
                selectedID: selectedID,
                onSelect: TonyUIModels.Action(id: "locationChanged") { id in edit(.locationChanged(Location(rawValue: id))) }
            ),
            accessibilityIdentifier: "where"
        )
    }

    /// Seven circles in the calendar's week order; all on means any day.
    static func days(_ requirements: Requirements, context: PresentationContext, edit: @escaping Edit) -> DaysDataModel {
        let locale = context.locale
        return DaysDataModel(
            title: localized("Days", locale),
            chips: context.calendar.orderedWeekdays(locale: locale).map { day in
                let name = day.name.capitalized(with: locale)
                return LabelToggleDataModel(
                    id: day.weekday.rawValue,
                    label: String(name.prefix(1)),
                    title: name,
                    isOn: requirements.weekdays.isEmpty || requirements.weekdays.contains(day.weekday),
                    onChange: TonyUIModels.Action(id: "dayToggled", parameters: day.weekday) { weekday, isOn in edit(.dayToggled(weekday, isOn: isOn)) }
                )
            }
        )
    }

    static func timeOfDay(_ requirements: Requirements, locale: Locale, edit: @escaping Edit) -> MultiMenuRowDataModel {
        let windows: [(Window, String)] = [
            (.morning, localized("Morning", locale)),
            (.workday, localized("Work hours", locale)),
            (.evening, localized("Evening", locale)),
        ]
        let anyTime = localized("Any time", locale)
        let chosen = windows.filter { requirements.windows.contains($0.0) }.map(\.1)

        return MultiMenuRowDataModel(
            title: localized("Time of day", locale),
            value: chosen.isEmpty ? anyTime : sentence(chosen, .and, locale: locale),
            accessibilityIdentifier: "timeOfDay",
            none: ToggleDataModel(
                id: "any",
                title: anyTime,
                isOn: chosen.isEmpty,
                onChange: TonyUIModels.Action(id: "windowToggled", parameters: Window?.none) { window, isOn in edit(.windowToggled(window, isOn: isOn)) }
            ),
            items: windows.map { window, title in
                ToggleDataModel(
                    id: window.rawValue,
                    title: title,
                    isOn: requirements.windows.contains(window),
                    onChange: TonyUIModels.Action(id: "windowToggled", parameters: Optional(window)) { window, isOn in edit(.windowToggled(window, isOn: isOn)) }
                )
            }
        )
    }

    static func weather(_ state: State, locale: Locale, edit: @escaping Edit) -> WeatherDataModel {
        let requirements = state.task.requirements
        let needed = WeatherCondition.allCases.filter(requirements.neededWeather.contains)
        let value = needed.isEmpty ? localized("Any weather", locale) : sentence(needed.map { weatherName($0, locale: locale) }, .or, locale: locale)

        return WeatherDataModel(
            toggle: ToggleDataModel(
                id: "weather",
                title: localized("Weather", locale),
                value: value,
                isOn: state.picksWeather,
                accessibilityIdentifier: "weather",
                onChange: TonyUIModels.Action(id: "weatherSwitched") { edit(.weatherSwitched($0)) }
            ),
            conditions: state.picksWeather
                ? WeatherCondition.allCases.map { condition in
                    IconToggleDataModel(
                        id: condition.rawValue,
                        systemImage: weatherSymbol(condition),
                        title: weatherName(condition, locale: locale),
                        isOn: requirements.neededWeather.contains(condition),
                        accessibilityIdentifier: "weather-\(condition.rawValue)",
                        onChange: TonyUIModels.Action(id: "weatherToggled", parameters: condition) { condition, isOn in edit(.weatherToggled(condition, isOn: isOn)) }
                    )
                }
                : [],
            footer: state.picksWeather ? localized("Tony plans it only on days with this weather. When there’s no forecast, any day works.", locale) : nil
        )
    }

    /// "Rain or snow": only the first name keeps its capital.
    private static func sentence(_ names: [String], _ type: ListFormatStyle<StringStyle, [String]>.ListType, locale: Locale) -> String {
        names.enumerated().map { $0.offset == 0 ? $0.element : $0.element.lowercased(with: locale) }.formatted(.list(type: type).locale(locale))
    }

    private static func weatherSymbol(_ condition: WeatherCondition) -> String {
        switch condition {
        case .clear: "sun.max"
        case .fair: "sun.haze"
        case .partlyCloudy: "cloud.sun"
        case .cloudy: "cloud"
        case .fog: "cloud.fog"
        case .rain: "cloud.rain"
        case .sleet: "cloud.sleet"
        case .snow: "cloud.snow"
        case .thunder: "cloud.bolt"
        }
    }

    private static func weatherName(_ condition: WeatherCondition, locale: Locale) -> String {
        switch condition {
        case .clear: localized("Clear", locale)
        case .fair: localized("Fair", locale)
        case .partlyCloudy: localized("Partly cloudy", locale)
        case .cloudy: localized("Cloudy", locale)
        case .fog: localized("Fog", locale)
        case .rain: localized("Rain", locale)
        case .sleet: localized("Sleet", locale)
        case .snow: localized("Snow", locale)
        case .thunder: localized("Thunder", locale)
        }
    }
}
