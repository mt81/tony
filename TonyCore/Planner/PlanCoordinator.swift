import Foundation

/// A day as it was planned, with everything a screen needs to show it.
public struct PlannedDay: Sendable, Hashable {
    public var plannedAt: Date
    public var context: DayContext
    /// Each planned day's context, today first.
    public var contexts: [DayContext] = []
    /// Today's plan, the first day of the week's; empty while yesterday's tasks wait for an answer.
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
    /// Today's charge minute by minute, with today's plan; nil while yesterday's tasks wait for an answer.
    public var forecast: EnergyForecast? = nil
    /// For the Debug tools: each task against today's plan, by task, and the budget it was checked against, in %.
    public var checks: [UUID: TaskCheck] = [:]
    public var minimumCharge: Double = 0
    public var minimumBedtimeCharge: Double = 0
}

extension Routine {
    /// Used until the user has entered their own: up at 7:00, work at home 9:00 to 17:00 on weekdays, bed at 23:00.
    public static let standard = Routine(
        homeDays: [.monday, .tuesday, .wednesday, .thursday, .friday],
        officeDays: [],
        workStart: DateComponents(hour: 9, minute: 0),
        workEnd: DateComponents(hour: 17, minute: 0),
        wakeTime: DateComponents(hour: 7, minute: 0),
        bedtime: DateComponents(hour: 23, minute: 0)
    )
}

/// The one place that plans. It keeps what the user decided about today and the next days; every action edits that, then
/// the whole week is planned again from it, the tasks, the completions and the calendar, with `Planner.plan`.
public actor PlanCoordinator {
    private let repository: any Repository
    private let calendarSource: any CalendarSource
    private let weatherSource: any WeatherSource
    private let healthSource: any HealthSource
    private let calendar: Calendar
    private let now: @Sendable () -> Date
    /// Nil when the shipped values cannot be read: then nothing is planned.
    private let configuration: PlannerConfiguration?

    /// Today and the next 6 days.
    static let dayCount = 7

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
        configuration: PlannerConfiguration? = try? .bundled(),
        now: @escaping @Sendable () -> Date
    ) {
        self.repository = repository
        self.calendarSource = calendarSource
        self.weatherSource = weatherSource
        self.healthSource = healthSource
        self.calendar = calendar
        self.configuration = configuration
        self.now = now
    }

    /// Shows the day and starts following calendar changes.
    public func start() async {
        if listening == nil {
            let calendarChanges = calendarSource.changes()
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
        for completion in Planner.completions(for: action, on: item, of: task, at: now()) {
            try await repository.save(completion)
        }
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
            for completion in Planner.completions(forTicked: taskIDs, in: yesterday, completions: completions) {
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
            kind: .rest,
            rank: 0,
            steps: [Step(id: UUID(), name: name, duration: rest.interval.duration)],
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

    /// Moves the step, on today or a later day, to start at `start`, on that day, or at the first free minute after it
    /// that is not past or on a meeting. The later steps of its task shift by as much, keeping their order and gaps.
    public func move(_ item: DayPlan.Item, to start: Date) async {
        await moveStep(item) { _, _, _ in start }
    }

    /// Moves the step to the nearest free slot of its day that ends before it starts.
    public func moveEarlier(_ item: DayPlan.Item) async {
        await moveStep(item) { item, plan, context in Planner.earlierSlot(for: item, in: plan, context: context, now: self.now()) }
    }

    /// Moves the step to the nearest free slot of its day that starts after it ends.
    public func moveLater(_ item: DayPlan.Item) async {
        await moveStep(item) { item, plan, context in Planner.laterSlot(for: item, in: plan, context: context, now: self.now()) }
    }

    /// Puts each step where the other one is, day and time, with the later steps of each task.
    public func swap(_ item: DayPlan.Item, with other: DayPlan.Item) async {
        guard let shown = current, let first = shown.shownItem(item), let second = shown.shownItem(other), first.taskID != second.taskID else { return }
        let moves = [
            shown.moving(first, shift: second.interval.start.timeIntervalSince(first.interval.start)),
            shown.moving(second, shift: first.interval.start.timeIntervalSince(second.interval.start)),
        ]
        await editDecisions { decisions in
            for (from, steps) in moves {
                decisions.move(steps, from: shown.week.days[from].date, now: self.now(), calendar: self.calendar)
            }
        }
    }

    /// Not that day: takes the task off the later day the item is on, to its next good day. A task with a deadline stays.
    public func notThatDay(_ item: DayPlan.Item) async {
        guard
            let task = current?.tasks.first(where: { $0.id == item.taskID }), task.mustHappenBy == nil,
            !calendar.isDate(item.interval.start, inSameDayAs: now())
        else { return }
        await editDecisions { decisions in
            decisions.editLaterDay(item.interval.start, at: self.now(), calendar: self.calendar) { day in
                day.pinned.removeAll { $0.taskID == task.id }
                day.refused.append(task.id)
            }
        }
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
    private func editDecisions(_ change: (inout SavedPlan) -> Void) async {
        await readDecisions()
        if var today = decisions, calendar.isDate(today.day, inSameDayAs: now()) {
            change(&today)
            decisions = today
            try? await repository.save(today)
        }
        await update()
    }

    /// Moves the step as it shows now to the start the slot gives it, from its day's plan and context, onto the day of that
    /// start; the step and the later steps of its task are pinned there.
    private func moveStep(_ item: DayPlan.Item, to slot: @escaping (DayPlan.Item, DayPlan, DayContext) -> Date?) async {
        guard
            let shown = current,
            let shownItem = shown.shownItem(item),
            let from = shown.week.days.firstIndex(where: { $0.plan.items.contains(shownItem) }),
            shown.contexts.indices.contains(from),
            let start = slot(shownItem, shown.week.days[from].plan, shown.contexts[from]),
            let to = shown.week.days.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: start) })
        else { return }
        let steps = shown.moving(shownItem, shift: 0).steps
        let stepIDs = Set(steps.map(\.stepID))
        // The day's plan holds the moving steps, so they shift together and only the others are in the way.
        let plan = DayPlan(items: shown.week.days[to].plan.items.filter { $0.taskID != shownItem.taskID } + steps)
        let moved = Planner.move(shownItem, to: start, in: plan, tasks: shown.tasks, context: shown.contexts[to], now: now()).items
        await editDecisions { decisions in
            decisions.move(moved.filter { stepIDs.contains($0.stepID) }, from: shown.week.days[from].date, now: self.now(), calendar: self.calendar)
        }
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
        let decided = decisions
        let now = now()
        let today = calendar.startOfDay(for: now)
        guard
            let configuration,
            let tasks = try? await repository.tasks(),
            let completions = try? await repository.completions(),
            let yesterday = calendar.date(byAdding: .day, value: -1, to: today)
        else {
            return
        }
        let routine = (try? await repository.routine()) ?? .standard
        let warmUpStart = calendar.date(byAdding: .day, value: -configuration.energy.warmUpDays, to: today) ?? today
        let horizonEnd = calendar.date(byAdding: .day, value: Self.dayCount, to: today) ?? today
        let events = (try? await calendarSource.events(in: DateInterval(start: warmUpStart, end: horizonEnd))) ?? []
        let busyIntervals = events.busyIntervals(in: DateInterval(start: warmUpStart, end: horizonEnd))
        await keepHealth(from: warmUpStart, to: now, configuration: configuration.energy)
        let nights = (try? await repository.nights()) ?? []
        let workoutDays = (try? await repository.workoutDays()) ?? []
        let weather: WeatherCondition? =
            if let place = routine.place, tasks.contains(where: \.needsWeather) {
                await weatherSource.condition(on: now, at: place)
            } else {
                nil
            }

        // Only today's weather is known.
        let days = (0..<Self.dayCount).map { offset in
            DayContext(
                routine: routine,
                busyIntervals: busyIntervals,
                conditions: DayConditions(weather: offset == 0 ? weather : nil),
                day: calendar.date(byAdding: .day, value: offset, to: today) ?? today,
                calendar: calendar
            )
        }
        let energy = Planner.energyContext(
            routine: routine,
            nights: nights,
            workoutDays: workoutDays,
            busyIntervals: busyIntervals,
            tasks: tasks,
            completions: completions,
            from: today,
            dayCount: Self.dayCount,
            calendar: calendar,
            configuration: configuration.energy
        )
        // Today is planned from what the user decided about it; a new day waits for yesterday's answer first.
        let decidedToday = decided.flatMap { calendar.isDate($0.day, inSameDayAs: today) ? $0 : nil }
        let unchecked = decidedToday == nil && plansAfreshOn != today
            ? Planner.unchecked(in: decided, yesterday: yesterday, tasks: tasks, completions: completions, calendar: calendar)
            : []
        // What the user did to the days from today on; to today's only while today is not planned yet.
        let laterDays = (decided?.laterDays ?? []).filter { $0.day >= today }
        var week = WeekPlan(days: [])
        var kept = decidedToday
        if unchecked.isEmpty {
            let result = Planner.plan(
                PlanInput(
                    tasks: tasks,
                    completions: completions,
                    days: days,
                    now: now,
                    energy: energy,
                    calendar: calendar,
                    configuration: configuration,
                    today: decidedToday,
                    laterDays: laterDays
                )
            )
            week = result.week
            kept = decidedToday
                ?? SavedPlan(
                    day: today,
                    madeAt: now,
                    pinned: [],
                    movedForEnergy: week.days.first?.plan.movedForEnergy ?? [],
                    laterDays: laterDays.filter { $0.day > today }
                )
            kept?.pinned = result.pinned
        }
        // An action that came in meanwhile is planned in the next pass.
        guard decisions == decided else { return }
        if let kept, kept != decided {
            decisions = kept
            try? await repository.save(kept)
        }
        let mode = kept?.mode

        let todayPlan = week.days.first?.plan
        let todayForecast = todayPlan.map { plan in
            let day = days[0].interval
            return EnergyModel.forecast(
                from: energy.morning,
                at: day.start,
                until: day.end,
                inputs: EnergyInputs(
                    sleep: energy.sleep.filter { $0.interval.end > day.start && $0.interval.start < day.end },
                    activities: energy.activities.filter { $0.interval.end > day.start && $0.interval.start < day.end }
                        + plan.items.compactMap { Planner.activity(of: $0, in: tasks) }
                ),
                calendar: calendar,
                configuration: configuration.energy
            )
        }

        let checks = todayPlan.map { plan in
            Planner.check(
                tasks: tasks,
                completions: completions,
                plan: plan,
                context: days[0],
                from: min(max(now, days[0].interval.start), days[0].interval.end),
                start: energy.morning,
                energy: energy,
                calendar: calendar,
                configuration: configuration
            )
        } ?? []

        let planned = PlannedDay(
            plannedAt: now,
            context: days[0],
            contexts: days,
            plan: week.days.first?.plan ?? DayPlan(items: []),
            week: week,
            tasks: tasks,
            completions: completions,
            events: events.busyEvents(in: DateInterval(start: today, end: horizonEnd)),
            unchecked: unchecked,
            mode: mode,
            forecast: todayForecast,
            checks: Dictionary(checks.map { ($0.task.id, $0.check) }, uniquingKeysWith: { first, _ in first }),
            minimumCharge: configuration.energy.minimumChargePercent,
            minimumBedtimeCharge: configuration.energy.minimumBedtimeChargePercent
        )
        current = planned
        for subscriber in subscribers.values {
            subscriber.yield(planned)
        }
    }

    /// Keeps the night and the workouts of each day from `start` to `end` that Health has, and drops the night of a day
    /// it has none for. When Health cannot be read, as while the iPhone is locked, or is unavailable, the ones kept before stay.
    private func keepHealth(from start: Date, to end: Date, configuration: EnergyConfiguration) async {
        // A night that ends on the first day starts the evening before.
        guard
            let readStart = calendar.date(byAdding: .day, value: -1, to: start),
            case .samples(let samples)? = try? await healthSource.reading(in: DateInterval(start: readStart, end: max(end, readStart)))
        else {
            return
        }
        var day = start
        while day <= end, let nextDay = calendar.date(byAdding: .day, value: 1, to: day) {
            if let night = Night.ending(on: day, from: samples, calendar: calendar, configuration: configuration) {
                try? await repository.save(night)
            } else {
                try? await repository.deleteNight(on: day)
            }
            try? await repository.save(WorkoutDay.on(day, from: samples, calendar: calendar, configuration: configuration))
            day = nextDay
        }
    }

    private func removeSubscriber(_ id: UUID) {
        subscribers[id] = nil
    }
}

extension PlannedDay {
    /// The step as it shows now: on the day of the item's start, else on the first day that has it.
    func shownItem(_ item: DayPlan.Item) -> DayPlan.Item? {
        let items = week.days.flatMap(\.plan.items).filter { $0.stepID == item.stepID }
        return items.first { $0.interval.start == item.interval.start } ?? items.first
    }

    /// The step and the later steps of its task on the step's day, shifted by `shift`, with that day's index.
    func moving(_ item: DayPlan.Item, shift: TimeInterval) -> (from: Int, steps: [DayPlan.Item]) {
        let from = week.days.firstIndex { $0.plan.items.contains(item) } ?? 0
        let later = Set((tasks.first { $0.id == item.taskID }?.steps ?? []).drop { $0.id != item.stepID }.map(\.id))
        let steps = week.days[from].plan.items.filter { $0.taskID == item.taskID && later.contains($0.stepID) }.map { step in
            var step = step
            step.interval = DateInterval(start: step.interval.start.addingTimeInterval(shift), duration: step.interval.duration)
            return step
        }
        return (from, steps)
    }
}

extension TonyTask {
    /// Whether the task, or one of its steps, can happen only in some weather: only then is the weather read.
    fileprivate var needsWeather: Bool {
        !requirements.neededWeather.isEmpty || steps.contains { !$0.requirements.neededWeather.isEmpty }
    }
}

extension PlanCoordinator {
    /// For the Debug tab: why each task is or is not on each of the 7 days, with the same inputs the planner reads.
    /// English, not translated.
    public func planCheck() async -> [String] {
        let now = now()
        let calendar = self.calendar
        let today = calendar.startOfDay(for: now)
        guard
            let configuration,
            let tasks = try? await repository.tasks(),
            let completions = try? await repository.completions()
        else {
            return ["Tasks or completions can't be read."]
        }
        let routine = (try? await repository.routine()) ?? .standard
        let warmUpStart = calendar.date(byAdding: .day, value: -configuration.energy.warmUpDays, to: today) ?? today
        let horizonEnd = calendar.date(byAdding: .day, value: Self.dayCount, to: today) ?? today
        let events = (try? await calendarSource.events(in: DateInterval(start: warmUpStart, end: horizonEnd))) ?? []
        let busyIntervals = events.busyIntervals(in: DateInterval(start: warmUpStart, end: horizonEnd))
        let days = (0..<Self.dayCount).map { offset in
            DayContext(routine: routine, busyIntervals: busyIntervals, conditions: DayConditions(), day: calendar.date(byAdding: .day, value: offset, to: today) ?? today, calendar: calendar)
        }
        let nights = (try? await repository.nights()) ?? []
        let workoutDays = (try? await repository.workoutDays()) ?? []
        let energy = Planner.energyContext(
            routine: routine,
            nights: nights,
            workoutDays: workoutDays,
            busyIntervals: busyIntervals,
            tasks: tasks,
            completions: completions,
            from: today,
            dayCount: Self.dayCount,
            calendar: calendar,
            configuration: configuration.energy
        )
        let week = current?.week.days ?? []
        let floor = configuration.energy.minimumChargePercent
        let bedtimeMinimum = configuration.energy.minimumBedtimeChargePercent
        var time = Date.FormatStyle(date: .omitted, time: .shortened).locale(Locale(identifier: "en_GB"))
        time.timeZone = calendar.timeZone
        var weekday = Date.FormatStyle().weekday(.wide).day().locale(Locale(identifier: "en_GB"))
        weekday.timeZone = calendar.timeZone
        func percent(_ charge: Double?) -> String {
            charge.map { "\(Int($0.rounded()))%" } ?? "–"
        }

        var lines = [
            "Now \(now.formatted(weekday)) \(now.formatted(time)). Minimum charge \(Int(floor))%, at bedtime \(Int(bedtimeMinimum))%.",
            "Routine: work \(routine.workStart.hour ?? 0)–\(routine.workEnd.hour ?? 0), up \(routine.wakeTime.hour ?? 0), bed \(routine.bedtime.hour ?? 0). Morning charge \(percent(100 * energy.morning.reservoir / energy.morning.capacity)) of reservoir.",
        ]
        lines.append("")
        for period in routine.sleepPeriods(in: DateInterval(start: warmUpStart, end: today.addingTimeInterval(1)), calendar: calendar)
        where period.interval.end >= warmUpStart {
            let ending = "Night to \(period.interval.end.formatted(weekday))"
            guard let night = nights.first(where: { calendar.isDate($0.day, inSameDayAs: period.interval.end) }) else {
                lines.append("\(ending): routine \(period.interval.start.formatted(time))–\(period.interval.end.formatted(time)).")
                continue
            }
            let source = night.source == .sleepTracker ? "sleep tracker" : "sleep schedule"
            let awakenings = night.awakenings == 1 ? "1 awakening" : "\(night.awakenings) awakenings"
            let heartRate = night.averageHeartRate.map { ", heart rate \(Int($0.rounded()))" } ?? ""
            lines.append("\(ending): \(source) \(night.interval.start.formatted(time))–\(night.interval.end.formatted(time)), \(awakenings)\(heartRate).")
        }

        var start = energy.morning
        for (index, context) in days.enumerated() {
            let day = context.interval
            let from = index == 0 ? min(max(now, day.start), day.end) : day.start
            let sleep = energy.sleep.filter { $0.interval.end > day.start && $0.interval.start < day.end }
            let bedtime = sleep.map(\.interval.start).filter { $0 > from && $0 < day.end }.min() ?? day.end
            let planned = index < week.count ? week[index].plan.items : []
            let fixedLoad = energy.activities.filter { $0.interval.end > day.start && $0.interval.start < day.end }
            func forecast(_ items: [DayPlan.Item]) -> EnergyForecast {
                EnergyModel.forecast(
                    from: start,
                    at: day.start,
                    until: day.end,
                    inputs: EnergyInputs(sleep: sleep, activities: fixedLoad + items.compactMap { Planner.activity(of: $0, in: tasks) }),
                    calendar: calendar,
                    configuration: configuration.energy
                )
            }
            let withPlan = forecast(planned)
            let busyMinutes = context.blocks.filter { $0.availability == .busy }.reduce(0) { $0 + $1.interval.duration } / 60
            let atHour = { (hour: Int) in percent(withPlan.charge(at: calendar.date(byAdding: .hour, value: hour, to: day.start) ?? day.start)) }
            lines.append("")
            lines.append("\(day.start.formatted(weekday)): \(Int(busyMinutes)) min of meetings, bed \(bedtime.formatted(time)).")
            lines.append("With its plan: 7:00 \(atHour(7)), 12:00 \(atHour(12)), 17:00 \(atHour(17)), bedtime \(percent(withPlan.charge(at: bedtime.addingTimeInterval(-60)))), lowest \(percent(withPlan.lowestCharge(in: DateInterval(start: from, end: max(from, bedtime))))).")
            let checks = Planner.check(
                tasks: tasks,
                completions: completions,
                plan: DayPlan(items: planned),
                context: context,
                from: from,
                start: start,
                energy: energy,
                calendar: calendar,
                configuration: configuration
            )
            for (task, check) in checks {
                let line: String
                switch check {
                case .planned(let date): line = "planned \(date.formatted(time))."
                case .doneToday: line = "done today."
                case .refusedToday: line = "refused today (Not today)."
                case .notDue: line = "not due."
                case .noBlock: line = "a step fits no block (place, window or weather)."
                case .noRoom: line = "no room in the day's free time."
                case .fits(let at, let lowest, let atBedtime): line = "would go \(at.formatted(time)); lowest \(percent(lowest)), bedtime \(percent(atBedtime)) → fits."
                case .overBudget(let at, let lowest, let atBedtime): line = "would go \(at.formatted(time)); lowest \(percent(lowest)), bedtime \(percent(atBedtime)) → over budget."
                }
                lines.append("• \(task.name): \(line)")
            }
            start = withPlan.end
        }
        return lines
    }
}
