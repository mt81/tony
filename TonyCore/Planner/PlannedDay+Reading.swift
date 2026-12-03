import Foundation

/// How full a day is.
public enum DayKind: Sendable, Hashable {
    case off
    case lighter
    case free
    case light
    case steady
    case full

    public init(mode: DayMode?, plannedTaskCount: Int) {
        switch (mode, plannedTaskCount) {
        case (.skip, _): self = .off
        case (.lighter, _): self = .lighter
        case (nil, 0): self = .free
        case (nil, 1...2): self = .light
        case (nil, 3...4): self = .steady
        default: self = .full
        }
    }
}

extension DayPlan {
    /// How soon before an item starts that the moment to do it is now.
    static let nowLeadTime: TimeInterval = 15 * 60

    /// The first item not over yet, when it starts within a quarter of an hour.
    public func nowItem(at now: Date) -> Item? {
        guard let item = items.first(where: { $0.interval.end > now }), item.interval.start <= now.addingTimeInterval(Self.nowLeadTime) else {
            return nil
        }
        return item
    }
}

extension DayContext {
    /// The meeting blocks that are not over yet.
    public func busyBlocks(after now: Date) -> [Block] {
        blocks.filter { $0.availability == .busy && $0.interval.end > now }
    }
}

extension PlannedDay {
    /// Today's tasks, each once, in plan order.
    public var plannedTasks: [TonyTask] {
        var seen: Set<UUID> = []
        return plan.items.compactMap { item in
            seen.insert(item.taskID).inserted ? tasks.first { $0.id == item.taskID } : nil
        }
    }

    public var kind: DayKind {
        DayKind(mode: mode, plannedTaskCount: plannedTasks.count)
    }

    /// The busy events that start on the day, in start order.
    public func events(on day: Date, calendar: Calendar) -> [CalendarEvent] {
        events.filter { calendar.isDate($0.interval.start, inSameDayAs: day) }
    }

    /// The tasks that are overdue on the day, split into those planned today and the others.
    public func overdueTasks(on day: Date, calendar: Calendar) -> (planned: [TonyTask], others: [TonyTask]) {
        let planned = plannedTasks
        let plannedIDs = Set(planned.map(\.id))
        let overdue = { (task: TonyTask) in task.isOverdue(completions: completions, on: day, calendar: calendar) }
        return (planned.filter(overdue), tasks.filter { !plannedIDs.contains($0.id) && overdue($0) })
    }

    /// The tasks that left today for its energy and are on a later day, with that day.
    public var tasksMovedForEnergy: [(task: TonyTask, day: Date)] {
        let today = Set(plan.items.map(\.taskID))
        return plan.movedForEnergy.compactMap { taskID in
            guard
                !today.contains(taskID),
                let task = tasks.first(where: { $0.id == taskID }),
                let day = week.days.dropFirst().first(where: { $0.plan.items.contains { $0.taskID == taskID } })
            else { return nil }
            return (task, day.date)
        }
    }
}
