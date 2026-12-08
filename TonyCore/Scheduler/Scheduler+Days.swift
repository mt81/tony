import Foundation

extension Scheduler {
    /// The undone tasks of the list laid out by day, every day from the earliest task's to the last one's, each item with
    /// its reason and the charge it starts with; and today's charge minute by minute.
    static func days(of list: [SchedulerTask], input: SchedulerInput) -> (days: [WeekPlan.Day], forecast: EnergyForecast?) {
        var board = Board(input, heads: list)
        let calendar = input.calendar
        let tasks = board.sets.tasks
        let byDay = Dictionary(grouping: tasks) { calendar.startOfDay(for: $0.scheduledAt) }
        var forecasts: [Int: EnergyForecast] = [:]
        func forecast(on index: Int) -> EnergyForecast {
            if let known = forecasts[index] { return known }
            let made = board.energy(on: index).forecast(adding: board.activities(on: index))
            forecasts[index] = made
            return made
        }

        var days: [WeekPlan.Day] = []
        var day = tasks.first.map { calendar.startOfDay(for: $0.scheduledAt) } ?? .distantFuture
        let lastDay = tasks.last.map { calendar.startOfDay(for: $0.scheduledAt) } ?? .distantPast
        while day <= lastDay {
            let index = board.dayIndex(of: day)
            let items = (byDay[day] ?? []).map { task in
                DayPlan.Item(
                    schedulerTaskID: task.id,
                    taskID: task.taskID,
                    stepID: task.subtaskID,
                    interval: task.interval,
                    reason: reason(for: task, in: index.map { input.days[$0] }),
                    charge: index.flatMap { forecast(on: $0).charge(at: task.scheduledAt) }
                )
            }
            days.append(WeekPlan.Day(date: day, plan: DayPlan(items: items)))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return (days, input.days.isEmpty ? nil : forecast(on: 0))
    }
}
