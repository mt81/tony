import Foundation
import TonyLog

extension Subject {
    public static let plan = Subject(rawValue: "plan")
}

extension PlanCoordinator {
    func logPlan(_ planned: PlannedDay, nights: [Night], calendar: Calendar) {
        let log = Logger.shared
        let mode = planned.mode?.rawValue ?? "none"
        log.log(
            .info,
            [.plan],
            "plan made: \(planned.tasks.count) tasks, \(planned.plan.items.count) items today, \(planned.unchecked.count) unchecked, mode \(mode)"
        )
        let time = Self.timeStyle(in: calendar)
        let names = Dictionary(planned.tasks.map { ($0.id, $0.name) }) { first, _ in first }
        for task in planned.tasks {
            guard let check = planned.checks[task.id] else { continue }
            log.log(.debug, [.plan], "check \(task.name): \(describe(check, time: time))")
        }
        for item in planned.plan.items {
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

    private func describe(_ check: TaskCheck, time: Date.FormatStyle) -> String {
        func percent(_ value: Double?) -> String { value.map { "\(Int($0.rounded()))%" } ?? "–" }
        switch check {
        case .planned(let date): return "planned at \(date.formatted(time))"
        case .doneToday: return "done today"
        case .refusedToday: return "refused today"
        case .notDue: return "not due"
        case .noBlock: return "no block fits a step"
        case .noRoom: return "no free time"
        case .fits(let start, let lowest, let atBedtime):
            return "fits at \(start.formatted(time)), lowest \(percent(lowest)), bedtime \(percent(atBedtime)), not planned"
        case .overBudget(let start, let lowest, let atBedtime):
            return "over budget at \(start.formatted(time)), lowest \(percent(lowest)), bedtime \(percent(atBedtime))"
        }
    }
}
