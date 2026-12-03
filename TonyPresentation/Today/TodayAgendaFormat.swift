import Foundation
import TonyCore
import TonyUIModels

extension PresentationContext {
    func agendaDate(_ date: Date) -> AgendaDateDataModel {
        let style = Date.FormatStyle(timeZone: calendar.timeZone).locale(locale)
        return AgendaDateDataModel(
            weekday: date.formatted(style.weekday(.abbreviated)).uppercased(with: locale),
            day: date.formatted(style.day()),
            accessibilityLabel: date.formatted(dayStyle)
        )
    }

    /// When an event starts and ends: 10:00 – 10:15.
    func times(of event: CalendarEvent) -> String {
        "\(event.interval.start.formatted(timeStyle)) – \(event.interval.end.formatted(timeStyle))"
    }

    /// Debug builds: a forecast charge, in %.
    func percent(_ charge: Double) -> String {
        (charge / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }
}

extension TonyTask {
    /// A task keeps an area colour by its place in the list.
    func areaColour(among tasks: [TonyTask]) -> AreaColour {
        let colours = AreaColour.allCases
        return colours[position(among: tasks) % colours.count]
    }
}

extension CalendarColour {
    init(_ colour: CalendarEvent.Colour) {
        self.init(red: colour.red, green: colour.green, blue: colour.blue)
    }
}

extension TodayStore {
    /// The two buttons that move a task's step earlier or later in the day.
    func moveButtons(for item: DayPlan.Item, locale: Locale) -> (earlier: ButtonDataModel, later: ButtonDataModel) {
        (
            ButtonDataModel(
                title: localized("Move earlier", locale),
                action: Action(id: "move_earlier", parameters: item) { item, _ in self.perform { await $0.moveEarlier(item) } }
            ),
            ButtonDataModel(
                title: localized("Move later", locale),
                action: Action(id: "move_later", parameters: item) { item, _ in self.perform { await $0.moveLater(item) } }
            )
        )
    }
}
