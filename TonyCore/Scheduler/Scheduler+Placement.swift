import Foundation

extension Scheduler {
    /// How much a set may bend to find a place.
    enum Strictness: Sendable {
        /// Its requirements and the day's budget hold.
        case strict
        /// Its requirements hold, the budget may not.
        case overBudget
        /// Neither holds.
        case anywhere
        /// Neither holds, and the tasks already on the day do not count.
        case overTasks

        var ignoresRequirements: Bool { self == .anywhere || self == .overTasks }
    }

    /// Where on a day a set's first task may start.
    enum Seek {
        /// As early as it fits from the date on.
        case earliest(from: Date)
        /// As late as it fits from `from` up to `by`.
        case latest(from: Date, by: Date)
    }

    /// A set placed on the first day from `notBefore` to day `last` (the last day searched when nil) where all of it fits.
    static func placeOnFirstDay(
        _ tasks: [SchedulerTask],
        notBefore: Date,
        through last: Int? = nil,
        strictness: Strictness,
        board: inout Board
    ) -> [SchedulerTask]? {
        guard let first = board.input.days.firstIndex(where: { $0.interval.end > notBefore }) else { return nil }
        let last = min(last ?? .max, board.input.days.count - 1)
        guard first <= last else { return nil }
        for index in first...last {
            if let placed = place(tasks, on: index, seek: .earliest(from: notBefore), strictness: strictness, board: &board) {
                return placed
            }
        }
        return nil
    }

    /// A set placed as late as it fits from `notBefore` up to starting at `latest`, on the latest day that holds it.
    static func placeOnLastDay(_ tasks: [SchedulerTask], notBefore: Date, startingBy latest: Date, board: inout Board) -> [SchedulerTask]? {
        let days = board.input.days
        guard
            let first = days.firstIndex(where: { $0.interval.end > notBefore }),
            let last = days.lastIndex(where: { $0.interval.start <= latest }),
            first <= last
        else { return nil }
        for index in (first...last).reversed() {
            if let placed = place(tasks, on: index, seek: .latest(from: notBefore, by: latest), strictness: .strict, board: &board) {
                return placed
            }
        }
        return nil
    }

    /// A set placed on one day, in order, each task at the first free time after the one before it and its wait,
    /// lasting as long as the charge at its start makes it. Nil when they do not all fit.
    static func place(
        _ tasks: [SchedulerTask],
        on index: Int,
        seek: Seek,
        strictness: Strictness,
        board: inout Board
    ) -> [SchedulerTask]? {
        let day = board.input.days[index]
        let allowsDay = tasks.allSatisfy { $0.requirements.allows(day.interval.start, calendar: board.input.calendar) }
        guard allowsDay || strictness.ignoresRequirements else { return nil }

        let energy = board.energy(on: index)
        let excluded = Set(tasks.map(\.id))
        let forecast = board.forecast(on: index, excluding: excluded)
        let room = DayRoom(
            context: day.remaining(from: energy.from),
            free: ending(by: tasks.compactMap(\.end).min(), in: strictness == .overTasks ? [day.interval] : board.free(on: index, excluding: excluded)),
            stretch: Stretch(
                forecast: forecast,
                configuration: board.input.configuration.energy,
                baseDurations: board.baseDurations(of: tasks)
            )
        )
        let ignoring = strictness.ignoresRequirements
        let laidOut: [SchedulerTask]?
        switch seek {
        case .earliest(let from):
            laidOut = room.layOut(tasks, notBefore: max(from, energy.from), ignoringRequirements: ignoring)
        case .latest(let from, let by):
            let start = max(from, energy.from)
            laidOut = start <= by ? room.layOutLatest(tasks, startingIn: start...by, ignoringRequirements: ignoring) : nil
        }
        guard let placed = laidOut else { return nil }
        guard strictness == .strict else { return placed }
        let others = board.activities(on: index, excluding: excluded)
        return energy.isWithinBudget(with: others + placed.map(Scheduler.activity(of:)), changing: forecast) ? placed : nil
    }

    /// The free time up to the end time, so a set never ends after it.
    private static func ending(by end: Date?, in free: [DateInterval]) -> [DateInterval] {
        guard let end else { return free }
        return free.filter { $0.start < end }.map { DateInterval(start: $0.start, end: min($0.end, end)) }
    }

    /// Why a task sits where it does on the day.
    static func reason(for task: SchedulerTask, in context: DayContext?) -> DayPlan.Reason {
        if task.requirements.windows == [.evening] {
            return .needsEvening
        }
        guard let context else { return .earliestFit }
        let busyBlocks = context.blocks.filter { $0.availability == .busy }
        if busyBlocks.contains(where: { $0.interval.end == task.scheduledAt }) {
            return .afterBlock
        }
        let containingBlock = context.blocks.first { $0.interval.start <= task.scheduledAt && task.scheduledAt < $0.interval.end }
        if let containingBlock, busyBlocks.contains(where: { $0.interval.start == containingBlock.interval.end }) {
            return .beforeBlock
        }
        return .earliestFit
    }

    static func stretched(_ duration: TimeInterval, atCharge charge: Double?, _ configuration: EnergyConfiguration) -> TimeInterval {
        (EnergyModel.duration(of: duration, atCharge: charge ?? 100, configuration) / 60).rounded() * 60
    }

    /// The tasks one after the other from `start`, each after the one before it and its wait, whatever else is there.
    static func stacked(_ tasks: [SchedulerTask], from start: Date, placement: SchedulerTask.Placement = .scheduler) -> [SchedulerTask] {
        var cursor = start
        return tasks.map { task in
            let placed = task.with(scheduledAt: cursor, placement: placement)
            cursor = placed.interval.end.addingTimeInterval(task.minimumGapToNextStep)
            return placed
        }
    }
}

/// How a day's charge slows a task.
struct Stretch {
    let forecast: EnergyForecast
    let configuration: EnergyConfiguration
    /// What each subtask lasts before the charge stretches it, by subtask.
    let baseDurations: [UUID: TimeInterval]
}

/// Where a set can go on one day: the free time of its blocks, less what is already on it.
struct DayRoom {
    /// The day from the time it can start on.
    let context: DayContext
    /// The time no other task takes, in order.
    let free: [DateInterval]
    /// Nil keeps each task as long as it is.
    let stretch: Stretch?

    /// The tasks in order, each at the first free time after the one before it and its wait; nil when one does not fit.
    func layOut(_ tasks: [SchedulerTask], notBefore: Date, ignoringRequirements: Bool = false) -> [SchedulerTask]? {
        var placed: [SchedulerTask] = []
        var cursor = notBefore
        for task in tasks {
            let after = cursor
            // The slots come in order, so the first that holds the task is the earliest.
            let interval = slots(for: ignoringRequirements ? Requirements() : task.requirements)
                .lazy
                .filter { $0.end > after }
                .compactMap { slot -> DateInterval? in
                    let start = max(slot.start, after)
                    let interval = DateInterval(start: start, duration: duration(of: task, startingAt: start))
                    return interval.end <= slot.end ? interval : nil
                }
                .first
            guard let interval else { return nil }
            placed.append(task.with(scheduledAt: interval.start, duration: interval.duration, placement: .scheduler))
            cursor = interval.end.addingTimeInterval(task.minimumGapToNextStep)
        }
        return placed
    }

    /// The tasks laid out from the latest start in `starts` where all of them fit; nil when none does.
    func layOutLatest(_ tasks: [SchedulerTask], startingIn starts: ClosedRange<Date>, ignoringRequirements: Bool) -> [SchedulerTask]? {
        guard let first = tasks.first else { return [] }
        let latestStarts = slots(for: ignoringRequirements ? Requirements() : first.requirements).compactMap { slot -> Date? in
            let roughStart = min(starts.upperBound, slot.end.addingTimeInterval(-first.duration))
            let start = min(starts.upperBound, slot.end.addingTimeInterval(-duration(of: first, startingAt: roughStart)))
            return start >= max(slot.start, starts.lowerBound) ? start : nil
        }
        for start in latestStarts.sorted(by: >) {
            if let placed = layOut(tasks, notBefore: start, ignoringRequirements: ignoringRequirements), placed[0].scheduledAt == start {
                return placed
            }
        }
        return nil
    }

    private func duration(of task: SchedulerTask, startingAt start: Date) -> TimeInterval {
        guard let stretch else { return task.duration }
        return Scheduler.stretched(stretch.baseDurations[task.subtaskID] ?? task.duration, atCharge: stretch.forecast.charge(at: start), stretch.configuration)
    }

    /// The free time of the blocks that meet the requirements, in order.
    private func slots(for requirements: Requirements) -> [DateInterval] {
        context.blocks
            .filter { Scheduler.fits(requirements, in: $0, conditions: context.conditions) }
            .flatMap { block in free.compactMap { $0.intersection(with: block.interval) }.filter { $0.duration > 0 } }
    }
}

extension DayRoom {
    /// The day with the occupied time taken out.
    init(context: DayContext, occupied: [DateInterval], stretch: Stretch?) {
        self.init(context: context, free: context.interval.subtracting(occupied), stretch: stretch)
    }
}

extension Board {
    /// What each task's subtask lasts before the charge stretches it, by subtask.
    func baseDurations(of tasks: [SchedulerTask]) -> [UUID: TimeInterval] {
        Dictionary(tasks.map { ($0.subtaskID, baseDuration(of: $0)) }) { first, _ in first }
    }
}

extension DayContext {
    /// The same day with everything before `now` cut off.
    func remaining(from now: Date) -> DayContext {
        var remaining = self
        remaining.blocks = blocks.compactMap { block in
            guard block.interval.end > now else { return nil }
            var block = block
            block.interval = DateInterval(start: max(block.interval.start, now), end: block.interval.end)
            return block
        }
        return remaining
    }
}

extension DateInterval {
    /// The parts of this interval that none of the others cover, in order.
    func subtracting(_ others: [DateInterval]) -> [DateInterval] {
        var parts: [DateInterval] = []
        var cursor = start
        for other in others.sorted(by: { $0.start < $1.start }) where other.end > cursor && other.start < end {
            if other.start > cursor {
                parts.append(DateInterval(start: cursor, end: other.start))
            }
            cursor = max(cursor, other.end)
        }
        if cursor < end {
            parts.append(DateInterval(start: cursor, end: end))
        }
        return parts
    }

    /// Whether the date is from the start of the interval up to, not including, its end.
    func holds(_ date: Date) -> Bool {
        start <= date && date < end
    }

    /// Whether the two share some time; touching ends do not count.
    func overlaps(_ other: DateInterval) -> Bool {
        start < other.end && other.start < end
    }
}
