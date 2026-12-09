import Foundation

/// One subtask of one occurrence of a task, at the time the scheduler gave it. The subtasks of an occurrence form a set,
/// linked in order by `next`. Undone ones are kept in the scheduler list, one set at most per task; done ones move to the
/// task log. It holds a copy of its subtask, so the log stays true when the task is edited later.
public final class SchedulerTask: Codable, Sendable, Identifiable {
    /// When it may happen.
    public enum Timing: Codable, Sendable, Hashable {
        /// Any time from `notBefore` and by `by`; nil leaves that side open.
        case flexible(notBefore: Date?, by: Date?)
        /// At exactly this time, whatever else is there.
        case exactlyAt(Date)
    }

    /// Who put it at its time.
    public enum Placement: String, Codable, Sendable, Hashable {
        case scheduler
        /// The user put it at its time, by adding it or moving it; nothing automatic moves it again.
        case user
        /// The scheduler had no time outside meetings on its day, so it put it over one; it never starts a replan.
        case overMeeting
    }

    public let id: UUID
    public let taskID: UUID
    public let subtaskID: UUID
    /// Shared by the subtasks of one occurrence.
    public let setID: UUID
    public let name: String
    public let icon: String
    /// As long as it was placed: its subtask's duration, stretched for the charge at its start.
    public let duration: TimeInterval
    /// The wait before the next subtask of its set.
    public let minimumGapToNextStep: TimeInterval
    /// Its task's requirements, narrowed by its subtask's.
    public let requirements: Requirements
    public let effort: Effort
    public let timing: Timing
    public let scheduledAt: Date
    /// Nil until it is done.
    public let completedAt: Date?
    public let placement: Placement
    public let next: SchedulerTask?

    public init(
        id: UUID,
        taskID: UUID,
        subtaskID: UUID,
        setID: UUID,
        name: String,
        icon: String,
        duration: TimeInterval,
        minimumGapToNextStep: TimeInterval,
        requirements: Requirements,
        effort: Effort,
        timing: Timing,
        scheduledAt: Date,
        completedAt: Date? = nil,
        placement: Placement = .scheduler,
        next: SchedulerTask? = nil
    ) {
        self.id = id
        self.taskID = taskID
        self.subtaskID = subtaskID
        self.setID = setID
        self.name = name
        self.icon = icon
        self.duration = duration
        self.minimumGapToNextStep = minimumGapToNextStep
        self.requirements = requirements
        self.effort = effort
        self.timing = timing
        self.scheduledAt = scheduledAt
        self.completedAt = completedAt
        self.placement = placement
        self.next = next
    }
}

extension SchedulerTask: Hashable {
    public static func == (lhs: SchedulerTask, rhs: SchedulerTask) -> Bool {
        lhs.id == rhs.id
            && lhs.taskID == rhs.taskID
            && lhs.subtaskID == rhs.subtaskID
            && lhs.setID == rhs.setID
            && lhs.name == rhs.name
            && lhs.icon == rhs.icon
            && lhs.duration == rhs.duration
            && lhs.minimumGapToNextStep == rhs.minimumGapToNextStep
            && lhs.requirements == rhs.requirements
            && lhs.effort == rhs.effort
            && lhs.timing == rhs.timing
            && lhs.scheduledAt == rhs.scheduledAt
            && lhs.completedAt == rhs.completedAt
            && lhs.placement == rhs.placement
            && lhs.next == rhs.next
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(scheduledAt)
        hasher.combine(completedAt)
    }
}

extension SchedulerTask {
    /// When it is planned to happen.
    public var interval: DateInterval {
        DateInterval(start: scheduledAt, duration: duration)
    }

    /// This task and the ones after it, in order.
    public var chain: [SchedulerTask] {
        var tasks: [SchedulerTask] = []
        var current: SchedulerTask? = self
        while let task = current {
            tasks.append(task)
            current = task.next
        }
        return tasks
    }

    /// The same task with the values given.
    public func with(
        scheduledAt: Date? = nil,
        duration: TimeInterval? = nil,
        completedAt: Date?? = nil,
        placement: Placement? = nil,
        next: SchedulerTask?? = nil
    ) -> SchedulerTask {
        SchedulerTask(
            id: id,
            taskID: taskID,
            subtaskID: subtaskID,
            setID: setID,
            name: name,
            icon: icon,
            duration: duration ?? self.duration,
            minimumGapToNextStep: minimumGapToNextStep,
            requirements: requirements,
            effort: effort,
            timing: timing,
            scheduledAt: scheduledAt ?? self.scheduledAt,
            completedAt: completedAt ?? self.completedAt,
            placement: placement ?? self.placement,
            next: next ?? self.next
        )
    }

    /// The tasks linked in the order given, each pointing to the one after it; nil when there are none.
    public static func linked(_ tasks: [SchedulerTask]) -> SchedulerTask? {
        tasks.reversed().reduce(nil) { next, task in task.with(next: .some(next)) }
    }
}
