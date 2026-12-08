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

    /// The first item not over yet.
    public func nextItem(at now: Date) -> Item? {
        items.first { $0.interval.end > now }
    }

    /// The next item, when it starts within a quarter of an hour.
    public func nowItem(at now: Date) -> Item? {
        guard let item = nextItem(at: now), item.interval.start <= now.addingTimeInterval(Self.nowLeadTime) else {
            return nil
        }
        return item
    }

    /// Started before now and is not the one to do now.
    public func hasPassed(_ item: Item, at now: Date) -> Bool {
        item.interval.start < now && item.id != nowItem(at: now)?.id
    }

    /// A later step of a task waits while an earlier one is still planned.
    public func isWaiting(_ item: Item, in task: TonyTask) -> Bool {
        let stepIndex = task.steps.firstIndex { $0.id == item.stepID } ?? 0
        return items.contains { other in
            other.taskID == task.id && (task.steps.firstIndex { $0.id == other.stepID } ?? stepIndex) < stepIndex
        }
    }

    /// When the last planned step of the task ends.
    public func end(ofTask taskID: UUID) -> Date? {
        items.filter { $0.taskID == taskID }.map(\.interval.end).max()
    }

    /// Where a task dragged among entries starts: right after the entry above its new place, or now at the top.
    /// `ends` holds when each entry ends, nil for one nothing can follow.
    public static func startOfMovedEntry(ends: [Date?], from source: Int, to destination: Int, now: Date) -> Date? {
        guard ends.indices.contains(source), destination <= ends.count else { return nil }
        let place = destination > source ? destination - 1 : destination
        guard place > 0 else { return now }
        var others = ends
        others.remove(at: source)
        return others[place - 1]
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

    /// The steps done on the day, as they were checked.
    public func stepsDone(on day: Date, calendar: Calendar) -> [Completion] {
        completions.filter { $0.outcome == .done && $0.stepID != nil && calendar.isDate($0.date, inSameDayAs: day) }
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
