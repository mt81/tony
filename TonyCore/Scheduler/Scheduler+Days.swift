import Foundation

extension Scheduler {
    /// The list laid out by day, every day from the earliest undone task's to the last one's, today included, each item
    /// with its reason and the charge it starts with; the log's tasks join the day they were done as done items;
    /// and today's charge minute by minute.
    static func days(of list: [SchedulerTask], input: SchedulerInput) -> (days: [WeekPlan.Day], forecast: EnergyForecast?) {
        var board = Board(input, heads: list)
        let calendar = input.calendar
        let tasks = board.sets.tasks
        let overlapping = overlappingIDs(of: tasks)
        let meetings = input.days.flatMap { $0.blocks.filter { $0.availability == .busy }.map(\.interval) }
        let byDay = Dictionary(grouping: tasks) { calendar.startOfDay(for: $0.scheduledAt) }
        var forecasts: [Int: EnergyForecast] = [:]
        func forecast(on index: Int) -> EnergyForecast {
            if let known = forecasts[index] { return known }
            let made = board.energy(on: index).forecast(adding: board.activities(on: index))
            forecasts[index] = made
            return made
        }

        var days: [WeekPlan.Day] = []
        let today = calendar.startOfDay(for: input.now)
        let doneByDay = Dictionary(grouping: input.log.filter { $0.completedAt != nil }) { calendar.startOfDay(for: $0.completedAt ?? today) }
        var day = min(tasks.first.map { calendar.startOfDay(for: $0.scheduledAt) } ?? today, today)
        let lastDay = max(tasks.last.map { calendar.startOfDay(for: $0.scheduledAt) } ?? today, today)
        while day <= lastDay {
            let index = board.dayIndex(of: day)
            let undone = (byDay[day] ?? []).map { task in
                DayPlan.Item(
                    schedulerTaskID: task.id,
                    taskID: task.taskID,
                    stepID: task.subtaskID,
                    interval: task.interval,
                    reason: reason(for: task, in: index.map { input.days[$0] }),
                    charge: index.flatMap { forecast(on: $0).charge(at: task.scheduledAt) },
                    overlaps: overlapping.contains(task.id) || meetings.contains { $0.overlaps(task.interval) }
                )
            }
            let done = (doneByDay[day] ?? []).map { entry in
                DayPlan.Item(
                    schedulerTaskID: entry.id,
                    taskID: entry.taskID,
                    stepID: entry.subtaskID,
                    interval: entry.interval,
                    reason: .earliestFit,
                    completedAt: entry.completedAt
                )
            }
            let items = (undone + done).sorted { $0.sortTime < $1.sortTime }
            days.append(WeekPlan.Day(date: day, plan: DayPlan(items: items)))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return (days, input.days.isEmpty ? nil : forecast(on: 0))
    }
}

extension Scheduler {
    /// The tasks whose time overlaps another task's; `tasks` are by start.
    private static func overlappingIDs(of tasks: [SchedulerTask]) -> Set<UUID> {
        var ids: Set<UUID> = []
        for (index, task) in tasks.enumerated() {
            for other in tasks[(index + 1)...] {
                guard other.scheduledAt < task.interval.end else { break }
                if task.interval.overlaps(other.interval) {
                    ids.insert(task.id)
                    ids.insert(other.id)
                }
            }
        }
        return ids
    }
}

private extension DayPlan.Item {
    var sortTime: Date { completedAt ?? interval.start }
}
