import Foundation
import TonyLog

extension Subject {
    public static let plan = Subject(rawValue: "plan")
}

extension SchedulerCoordinator {
    func logPlan(_ planned: PlannedDay, nights: [Night], calendar: Calendar) {
        let log = Logger.shared
        let mode = planned.mode?.rawValue ?? "none"
        log.log(
            .info,
            [.plan],
            "schedule made: \(planned.tasks.count) tasks, \(planned.scheduled.count) scheduled, \(planned.plan.undone.count) today, mode \(mode)"
        )
        let time = Self.timeStyle(in: calendar)
        let names = Dictionary(planned.tasks.map { ($0.id, $0.name) }) { first, _ in first }
        for item in planned.plan.undone {
            let name = names[item.taskID] ?? "unknown task"
            log.log(.debug, [.plan], "item \(item.interval.start.formatted(time)) \(name): \(item.reason.rawValue)")
        }
        for night in nights {
            log.log(.debug, [.plan], describe(night, time: time))
        }
    }

    private static func timeStyle(in calendar: Calendar) -> Date.FormatStyle {
        var style = Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Locale(identifier: "en_GB"))
        style.timeZone = calendar.timeZone
        return style
    }

    private func describe(_ night: Night, time: Date.FormatStyle) -> String {
        let heartRate = night.averageHeartRate.map { ", heart rate \(Int($0.rounded()))" } ?? ""
        return "night to \(night.day.formatted(time)): \(night.source.rawValue) \(night.interval.start.formatted(time))–\(night.interval.end.formatted(time)), \(night.awakenings) awakenings\(heartRate)"
    }
}
