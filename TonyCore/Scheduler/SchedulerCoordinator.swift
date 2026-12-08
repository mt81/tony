import Foundation
import TonyLog

/// A day as it was planned, with everything a screen needs to show it.
public struct PlannedDay: Sendable, Hashable {
    public var plannedAt: Date
    public var context: DayContext
    public var routine: Routine
    /// Each planned day's context, today first.
    public var contexts: [DayContext] = []
    /// Today's plan, the first day of the week's; only a draft, with yesterday's unchecked tasks not done, while they wait for an answer.
    public var plan: DayPlan
    public var week: WeekPlan
    public var tasks: [TonyTask]
    public var completions: [Completion]
    /// The busy events of the planned days, for the agenda.
    public var events: [CalendarEvent]
    /// Yesterday's tasks that were not checked off. While there are some, today is not planned.
    public var unchecked: [TonyTask]
    /// The day mode the user turned on; nil when none is.
    public var mode: DayMode? = nil
    /// Today's charge minute by minute, with today's plan.
    public var forecast: EnergyForecast? = nil
}

/// The one place that plans. It keeps what the user decided about today and the next days; every action edits that, then
/// the whole week is planned again from it, the tasks, the completions and the calendar, with `Scheduler.plan`.
public actor SchedulerCoordinator {
    let sources: PlanSources
    let now: @Sendable () -> Date
    /// Nil when the shipped values cannot be read: then nothing is planned.
    private let configuration: SchedulerConfiguration?

    /// Today and the next 6 days.
    static let dayCount = 7

    var repository: any Repository { sources.repository }
    var calendar: Calendar { sources.calendar }

    /// The latest plan; nil until the first one is ready.
    public private(set) var current: PlannedDay?

    /// What the user decided about the last day planned and the days after it; read from the repository once.
    private var decisions: SavedPlan?
    private var hasReadDecisions = false
    /// The day that is planned afresh without waiting for yesterday's answer: answered, or replanned from the Debug tab.
    private var plansAfreshOn: Date?
    private var needsUpdate = false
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

    /// Shows the day and starts following calendar changes.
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

    /// The latest plan right away, if there is one, then every new plan.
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

    /// Call when the app comes back, and when the day changes: a new day gets its plan, or yesterday's list.
    public func refresh() async {
        await update()
    }

    /// Records the user's answer to a planned item and changes only what it touches:
    /// done takes the step off the plan, later places the task again after the current block, not today moves it to a later day.
    public func record(_ action: PlanAction, on item: DayPlan.Item) async throws {
        guard let task = current?.tasks.first(where: { $0.id == item.taskID }) else { return }
        for completion in Scheduler.completions(for: action, on: item, of: task, at: now()) {
            try await repository.save(completion)
        }
        await update()
    }

    /// Takes back a step checked as done: its done goes, with the task's done recorded with it, and the step is planned again.
    public func uncheck(_ completion: Completion) async throws {
        let all = (try? await repository.completions()) ?? []
        let taskDone = all.filter { $0.taskID == completion.taskID && $0.stepID == nil && $0.outcome == .done && $0.date == completion.date }
        try await repository.deleteCompletions(ids: Set([completion.id] + taskDone.map(\.id)))
        await update()
    }

    /// Puts an existing task in today's plan, even over budget.
    public func addToToday(_ taskID: UUID) async {
        await editDecisions { today in
            if !today.added.contains(taskID) {
                today.added.append(taskID)
            }
        }
    }

    /// Counts the task done now, every step not done yet, and takes it off today's plan.
    public func markDone(_ taskID: UUID) async throws {
        guard let task = try await repository.tasks().first(where: { $0.id == taskID }) else { return }
        let date = now()
        let doneStepIDs = Set(
            try await repository.completions()
                .filter { $0.taskID == taskID && $0.outcome == .done && calendar.isDate($0.date, inSameDayAs: date) }
                .compactMap(\.stepID)
        )
        for step in task.steps where !doneStepIDs.contains(step.id) {
            try await repository.save(Completion(id: UUID(), taskID: taskID, stepID: step.id, date: date, outcome: .done))
        }
        try await repository.save(Completion(id: UUID(), taskID: taskID, date: date, outcome: .done))
        await update()
    }

    /// Answers yesterday's list: the ticked tasks count as done, the others give their charge back. Then today is planned.
    public func answerYesterday(done taskIDs: Set<UUID>) async throws {
        await readDecisions()
        if let yesterday = decisions {
            let completions = try await repository.completions()
            for completion in Scheduler.completions(forTicked: taskIDs, in: yesterday, completions: completions) {
                try await repository.save(completion)
            }
        }
        plansAfreshOn = calendar.startOfDay(for: now())
        await update()
    }

    /// Turns a day mode on, in place of the one on; nil undoes it.
    public func setMode(_ mode: DayMode?) async {
        await editDecisions { $0.mode = mode }
    }

    /// The rest question's Add: a nap of the rest's length joins today as a task, at the rest's time.
    public func acceptRest(_ rest: DayPlan.Rest, named name: String) async throws {
        let nap = TonyTask(
            id: UUID(),
            name: name,
            icon: "bed.double",
            schedule: .rest,
            rank: 0,
            steps: [Subtask(id: UUID(), name: name, duration: rest.interval.duration)],
            createdAt: now()
        )
        try await repository.save(nap)
        guard let step = nap.steps.first else { return }
        await editDecisions { $0.pinned.append(DayPlan.Item(taskID: nap.id, stepID: step.id, interval: rest.interval, reason: .earliestFit)) }
    }

    /// The rest question's ✕: the rest is not proposed again today.
    public func dismissRest(_ rest: DayPlan.Rest) async {
        await editDecisions { $0.dismissedRests.append(rest.beforeStepID) }
    }

    /// Makes a new plan from now, for today and the next days, with no day mode. For the Debug tab.
    public func replanToday() async {
        await readDecisions()
        decisions = nil
        plansAfreshOn = calendar.startOfDay(for: now())
        await update()
    }

    /// Call when tasks or the routine change: the days after today are planned again.
    public func tasksChanged() async {
        await update()
    }

    /// Moves today's tasks that a new event clashes with.
    public func calendarChanged() async {
        await update()
    }

    /// Edits what the user decided, when today is planned, then plans again.
    func editDecisions(_ change: (inout SavedPlan) -> Void) async {
        await readDecisions()
        if var today = decisions, calendar.isDate(today.day, inSameDayAs: now()) {
            change(&today)
            decisions = today
            try? await repository.save(today)
        }
        await update()
    }

    private func readDecisions() async {
        guard !hasReadDecisions else { return }
        hasReadDecisions = true
        decisions = try? await repository.savedPlan()
    }

    /// Returns once a plan made after the call is published. Calls that arrive while a plan is being made share one more
    /// pass, however many they are, so two plans are never made at once.
    private func update() async {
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

    /// Plans the week again from scratch. Keeps the previous plan when the tasks cannot be read.
    private func updateOnce() async {
        await readDecisions()
        let saved = decisions
        guard let configuration, let inputs = await PlanInputs.read(from: sources, configuration: configuration, now: now()) else {
            Logger.shared.log(.error, [.plan], "plan not made: the configuration, tasks or completions cannot be read")
            return
        }
        // Today is planned from what the user decided about it; a new day waits for yesterday's answer first.
        let decided = PlanDecisions(saved: saved, inputs: inputs)
        let unchecked = inputs.unchecked(saved: saved, decisions: decided, plansAfreshOn: plansAfreshOn)
        let result = Scheduler.plan(inputs.planInput(decided))
        let kept = keptDecisions(after: result, decided: decided, waiting: !unchecked.isEmpty, inputs: inputs)
        // An action that came in meanwhile is planned in the next pass.
        guard decisions == saved else { return }
        await keep(kept, replacing: saved)
        let planned = inputs.plannedDay(week: result.week, unchecked: unchecked, mode: kept?.mode)
        current = planned
        logPlan(planned, checks: inputs.checks(of: planned.plan), nights: inputs.nights, calendar: sources.calendar)
        for subscriber in subscribers.values {
            subscriber.yield(planned)
        }
    }

    /// What is kept of today after planning. While yesterday's list waits, the week is planned with its tasks not done,
    /// but nothing is decided about today yet.
    private func keptDecisions(
        after result: (week: WeekPlan, pinned: [DayPlan.Item]),
        decided: PlanDecisions,
        waiting: Bool,
        inputs: PlanInputs
    ) -> SavedPlan? {
        guard !waiting else { return decided.today }
        var kept = decided.today
            ?? SavedPlan(
                day: inputs.today,
                madeAt: inputs.now,
                pinned: [],
                movedForEnergy: result.week.days.first?.plan.movedForEnergy ?? [],
                laterDays: decided.laterDays.filter { $0.day > inputs.today }
            )
        kept.pinned = result.pinned
        return kept
    }

    private func keep(_ kept: SavedPlan?, replacing saved: SavedPlan?) async {
        guard let kept, kept != saved else { return }
        decisions = kept
        try? await repository.save(kept)
    }

    private func removeSubscriber(_ id: UUID) {
        subscribers[id] = nil
    }
}
