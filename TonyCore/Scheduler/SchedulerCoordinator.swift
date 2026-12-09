import Foundation
import TonyLog

/// The one place that schedules. Every run reads the tasks, the scheduler list, the task log and the day modes, runs
/// `Scheduler.schedule`, keeps the list when it changed and publishes the days. An action edits the list or the log, then runs again.
public actor SchedulerCoordinator {
    /// The least days a run reads first, today and the days after it; a run that needs more reads another week at a time.
    static let firstDayCount = 7
    static let extraDayCount = 7

    let sources: PlanSources
    let now: @Sendable () -> Date
    /// Nil when the shipped values cannot be read: then nothing is scheduled.
    private let configuration: SchedulerConfiguration?

    var repository: any Repository { sources.repository }
    var calendar: Calendar { sources.calendar }

    /// The latest schedule; nil until the first one is ready.
    public private(set) var current: PlannedDay?
    /// What the latest schedule was made from.
    private(set) var latestInputs: PlanInputs?

    /// Moves on twice around each change an action makes to what is kept, so a run that read it half-changed is dropped.
    private var version = 0
    private var needsUpdate = false
    /// Set when a day mode is turned off: the next run places every movable task from then on again.
    private var replanFrom: Date?
    private var updating: Task<Void, Never>?
    private var listening: Task<Void, Never>?
    private var subscribers: [UUID: AsyncStream<PlannedDay>.Continuation] = [:]

    public init(
        repository: any Repository,
        calendarSource: any CalendarSource,
        weatherSource: any WeatherSource,
        healthSource: any HealthSource,
        calendar: Calendar,
        configuration: SchedulerConfiguration? = try? .bundled(),
        now: @escaping @Sendable () -> Date
    ) {
        sources = PlanSources(
            repository: repository,
            calendarSource: calendarSource,
            weatherSource: weatherSource,
            healthSource: healthSource,
            calendar: calendar
        )
        self.configuration = configuration
        self.now = now
    }

    /// Shows the schedule and starts following calendar changes.
    public func start() async {
        if listening == nil {
            let calendarChanges = sources.calendarSource.changes()
            listening = Task { [weak self] in
                for await _ in calendarChanges {
                    await self?.calendarChanged()
                }
            }
        }
        await update()
    }

    /// The latest schedule right away, if there is one, then every new one.
    public func plans() -> AsyncStream<PlannedDay> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: PlannedDay.self, bufferingPolicy: .bufferingNewest(1))
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeSubscriber(id) }
        }
        if let current {
            continuation.yield(current)
        }
        return stream
    }

    /// Call when the app comes back, and when the day changes.
    public func refresh() async {
        await update()
    }

    /// Runs the scheduler again. For the Debug tab.
    public func replan() async {
        await update()
    }

    /// Call when tasks or the routine change.
    public func tasksChanged() async {
        await update()
    }

    /// Moves the future tasks that a new event overlaps.
    public func calendarChanged() async {
        await update()
    }

    /// Turns today's day mode on, in place of the one on; nil takes it off, and the tasks are placed again from now.
    public func setMode(_ mode: DayMode?) async {
        await changing {
            try? await repository.save(mode, on: calendar.startOfDay(for: now()))
            if mode == nil {
                replanFrom = now()
            }
        }
        await update()
    }

    /// Runs `change` as one change of what is kept; a run that overlaps it is dropped.
    func changing(_ change: () async throws -> Void) async rethrows {
        version += 1
        defer { version += 1 }
        try await change()
    }

    /// Returns once a run made after the call is published. Calls that arrive while a run is going share one more
    /// pass, however many they are, so two runs never go at once.
    func update() async {
        needsUpdate = true
        if updating == nil {
            updating = Task {
                while needsUpdate {
                    needsUpdate = false
                    await updateOnce()
                }
                updating = nil
            }
        }
        await updating?.value
    }

    /// Keeps the previous schedule when the tasks cannot be read.
    private func updateOnce() async {
        let seen = version
        let readAt = now()
        let firstDayCount = await firstDayCount(at: readAt)
        guard let configuration, var inputs = await PlanInputs.read(from: sources, configuration: configuration, now: readAt, dayCount: firstDayCount) else {
            Logger.shared.log(.error, [.plan], "schedule not made: the configuration, tasks, list or log cannot be read")
            return
        }
        var output = Scheduler.schedule(inputs.schedulerInput(list: inputs.list, replanFrom: replanFrom))
        while output.needsMoreDays {
            let dayCount = inputs.days.count + Self.extraDayCount
            Logger.shared.log(.info, [.plan], "\(inputs.days.count) days read are not enough for \(output.needsMoreDaysFor.joined(separator: ", ")): reading \(dayCount)")
            inputs = await inputs.extended(to: dayCount, from: sources)
            output = Scheduler.schedule(inputs.schedulerInput(list: inputs.list, replanFrom: replanFrom))
        }
        let list = output.list
        // An action that came in meanwhile is scheduled in the next pass.
        guard version == seen else { return }
        replanFrom = nil
        if Set(list) != Set(inputs.list) {
            try? await repository.save(list)
        }
        let planned = inputs.plannedDay(list: list)
        current = planned
        latestInputs = inputs
        logPlan(planned, nights: inputs.nights, calendar: sources.calendar)
        for subscriber in subscribers.values {
            subscriber.yield(planned)
        }
    }

    /// A week at least, and through the day of the last movable task, so a meeting added over it is seen. Tasks that can't
    /// move, such as one at a set time months ahead, don't widen the read.
    private func firstDayCount(at readAt: Date) async -> Int {
        let list = (try? await repository.schedulerTasks()) ?? []
        let today = calendar.startOfDay(for: readAt)
        guard
            let last = TaskSets(heads: list).tasks.last(where: { $0.isMovable(at: readAt) }),
            let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: last.scheduledAt)).day
        else { return Self.firstDayCount }
        return max(Self.firstDayCount, days + 1)
    }

    private func removeSubscriber(_ id: UUID) {
        subscribers[id] = nil
    }
}
