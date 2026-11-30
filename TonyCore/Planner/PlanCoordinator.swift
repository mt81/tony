import Foundation

/// A day as it was planned, with everything a screen needs to show it.
public struct PlannedDay: Sendable, Hashable {
    public var plannedAt: Date
    public var context: DayContext
    /// Today's plan, the first day of the week's; empty while yesterday's tasks wait for an answer.
    public var plan: DayPlan
    public var week: WeekPlan
    public var tasks: [TonyTask]
    public var completions: [Completion]
    /// Today's busy events, for the timeline.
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

/// The one place that plans the day. The plan is made once a day, when yesterday's tasks have been answered, and saved;
/// after that it changes only through the user's answers, a calendar change or a changed task list.
public actor PlanCoordinator {
    /// What changes the saved plan.
    private enum Change {
        /// Yesterday's list was answered: today can be planned.
        case answered
        case recorded(PlanAction, DayPlan.Item)
        case calendarChanged
        /// Tasks or the routine changed: the later days are planned again.
        case tasksChanged
        /// Today is planned again from now.
        case replanToday
        /// The user added a task to today.
        case added(UUID)
        /// The user said a task added to today is already done.
        case doneNow(UUID)
        /// A day mode turned on, or nil for Undo.
        case mode(DayMode?)
        /// The nap task added for the rest, or the rest closed when nil.
        case rest(DayPlan.Rest, nap: TonyTask?)
        case moved(DayPlan.Item, to: Date)
        case movedEarlier(DayPlan.Item)
        case movedLater(DayPlan.Item)
    }

    private let repository: any Repository
    private let calendarSource: any CalendarSource
    private let weatherSource: any WeatherSource
    private let calendar: Calendar
    private let now: @Sendable () -> Date
    /// Nil when the shipped values cannot be read: then nothing is planned.
    private let configuration: PlannerConfiguration?

    /// Today and the next 6 days.
    static let dayCount = 7

    /// The latest plan; nil until the first one is ready.
    public private(set) var current: PlannedDay?

    private var changes: [Change] = []
    private var needsUpdate = false
    private var updating: Task<Void, Never>?
    private var listening: Task<Void, Never>?
    private var subscribers: [UUID: AsyncStream<PlannedDay>.Continuation] = [:]

    public init(
        repository: any Repository,
        calendarSource: any CalendarSource,
        weatherSource: any WeatherSource,
        calendar: Calendar,
        configuration: PlannerConfiguration? = try? .bundled(),
        now: @escaping @Sendable () -> Date
    ) {
        self.repository = repository
        self.calendarSource = calendarSource
        self.weatherSource = weatherSource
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
        await update(.recorded(action, item))
    }

    /// Puts an existing task in today's plan, even over budget, and takes it off the later days.
    public func addToToday(_ taskID: UUID) async {
        await update(.added(taskID))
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
        await update(.doneNow(taskID))
    }

    /// Answers yesterday's list: the ticked tasks count as done, the others give their charge back. Then today is planned.
    public func answerYesterday(done taskIDs: Set<UUID>) async throws {
        if let saved = try await repository.savedPlan() {
            let completions = try await repository.completions()
            for completion in Planner.completions(forTicked: taskIDs, in: saved, completions: completions) {
                try await repository.save(completion)
            }
        }
        await update(.answered)
    }

    /// Turns a day mode on, in place of the one on, and plans today again; nil undoes it: the plan from before comes back,
    /// without what was done since and with what was added since.
    public func setMode(_ mode: DayMode?) async {
        await update(.mode(mode))
    }

    /// The rest question's Add: a nap of the rest's length joins today as a task, at the rest's time.
    public func acceptRest(_ rest: DayPlan.Rest, named name: String) async throws {
        let nap = TonyTask(
            id: UUID(),
            name: name,
            icon: "bed.double",
            kind: .rest,
            rank: 0,
            steps: [Step(id: UUID(), name: name, mode: .active, duration: rest.interval.duration)],
            createdAt: now()
        )
        try await repository.save(nap)
        await update(.rest(rest, nap: nap))
    }

    /// The rest question's ✕: the rest is not proposed again today.
    public func dismissRest(_ rest: DayPlan.Rest) async {
        await update(.rest(rest, nap: nil))
    }

    /// Moves the step to start at `start`, or at the first free minute after it that is not past or on a meeting.
    /// The later steps of its task shift by as much, keeping their order and gaps.
    public func move(_ item: DayPlan.Item, to start: Date) async {
        await update(.moved(item, to: start))
    }

    /// Moves the step to the nearest free slot that ends before it starts.
    public func moveEarlier(_ item: DayPlan.Item) async {
        await update(.movedEarlier(item))
    }

    /// Moves the step to the nearest free slot that starts after it ends.
    public func moveLater(_ item: DayPlan.Item) async {
        await update(.movedLater(item))
    }

    /// Makes a new plan from now, for today and the next days, with no day mode. For the Debug tab.
    public func replanToday() async {
        await update(.replanToday)
    }

    /// Call when tasks or the routine change: the days after today are planned again.
    public func tasksChanged() async {
        await update(.tasksChanged)
    }

    /// Moves today's tasks that a new event clashes with.
    public func calendarChanged() async {
        await update(.calendarChanged)
    }

    /// Returns once a plan that includes the caller's change is published.
    /// Requests that arrive while a plan is being made share one more pass, however many they are.
    private func update(_ change: Change? = nil) async {
        if let change {
            changes.append(change)
        }
        needsUpdate = true
        if updating == nil {
            updating = Task {
                while needsUpdate {
                    needsUpdate = false
                    let pending = changes
                    changes = []
                    await updateOnce(applying: pending)
                }
                updating = nil
            }
        }
        await updating?.value
    }

    /// Keeps the previous plan when the tasks cannot be read.
    private func updateOnce(applying pending: [Change]) async {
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
        let saved = try? await repository.savedPlan()
        let warmUpStart = calendar.date(byAdding: .day, value: -configuration.energy.warmUpDays, to: today) ?? today
        let horizonEnd = calendar.date(byAdding: .day, value: Self.dayCount, to: today) ?? today
        let events = (try? await calendarSource.events(in: DateInterval(start: warmUpStart, end: horizonEnd))) ?? []
        let busyIntervals = events.busyIntervals(in: DateInterval(start: warmUpStart, end: horizonEnd))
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
            busyIntervals: busyIntervals,
            tasks: tasks,
            completions: completions,
            from: today,
            dayCount: Self.dayCount,
            calendar: calendar,
            configuration: configuration.energy
        )
        func planWeek() -> WeekPlan {
            Planner.planWeek(tasks: tasks, completions: completions, days: days, now: now, energy: energy, calendar: calendar, configuration: configuration)
        }

        var week: WeekPlan
        var unchecked: [TonyTask] = []
        var isChanged = false
        var mode: DayMode?
        var beforeMode: WeekPlan?
        if let saved, calendar.isDate(saved.day, inSameDayAs: today), !saved.week.days.isEmpty {
            week = saved.week
            mode = saved.mode
            beforeMode = saved.beforeMode
            /// Moves the step as it is in the plan now, to the start the slot gives it.
            func move(_ item: DayPlan.Item, to slot: (DayPlan.Item) -> Date?) {
                guard let current = week.days[0].plan.items.first(where: { $0.stepID == item.stepID }), let start = slot(current) else { return }
                week.days[0].plan = Planner.move(current, to: start, in: week.days[0].plan, tasks: tasks, context: days[0], now: now, energy: energy, calendar: calendar, configuration: configuration)
            }
            for change in pending {
                isChanged = true
                switch change {
                case .answered:
                    break
                case .replanToday:
                    week = planWeek()
                    mode = nil
                    beforeMode = nil
                case .tasksChanged:
                    // A deadline is never dropped: a task due by today that the week does not hold yet joins today.
                    let inWeek = Set(week.days.flatMap { $0.plan.items.map(\.taskID) })
                    let dueByToday = tasks.filter { task in
                        !inWeek.contains(task.id) && task.mustHappenBy.map { calendar.startOfDay(for: $0) <= today } == true
                    }
                    if !dueByToday.isEmpty {
                        week.days[0].plan = Planner.placeAgain(Set(dueByToday.map(\.id)), in: week.days[0].plan, tasks: tasks, completions: completions, context: days[0], now: now, energy: energy, calendar: calendar, configuration: configuration)
                    }
                case .calendarChanged:
                    let clashing = Planner.clashingTaskIDs(in: week.days[0].plan, context: days[0], tasks: tasks)
                    if !clashing.isEmpty {
                        week.days[0].plan = Planner.placeAgain(clashing, in: week.days[0].plan, tasks: tasks, completions: completions, context: days[0], now: now, energy: energy, calendar: calendar, configuration: configuration)
                    }
                case .added(let taskID):
                    week = Planner.addToToday(taskID, in: week, tasks: tasks, completions: completions, context: days[0], now: now, energy: energy, calendar: calendar, configuration: configuration)
                case .doneNow(let taskID):
                    week.days[0].plan = Planner.removeDone(task: taskID, from: week.days[0].plan)
                case .recorded(.done, let item):
                    week.days[0].plan = Planner.removeDone(item, from: week.days[0].plan)
                case .recorded(.later, let item):
                    week.days[0].plan = Planner.placeAgain([item.taskID], in: week.days[0].plan, tasks: tasks, completions: completions, context: days[0], now: now, energy: energy, calendar: calendar, configuration: configuration)
                case .recorded(.notToday, let item):
                    week = Planner.slideToTomorrow([item.taskID], in: week, tasks: tasks, completions: completions, days: days, energy: energy, calendar: calendar, configuration: configuration)
                case .mode(let newMode):
                    // Another mode starts from the plan from before the first, as Undo would leave it.
                    if let before = beforeMode {
                        week = Planner.undoMode(before: before, current: week, tasks: tasks, completions: completions, context: days[0], now: now, energy: energy, calendar: calendar, configuration: configuration)
                    }
                    if let newMode {
                        beforeMode = beforeMode ?? week
                        week = Planner.apply(newMode, to: week, tasks: tasks, completions: completions, days: days, energy: energy, calendar: calendar, configuration: configuration)
                    } else {
                        beforeMode = nil
                    }
                    mode = newMode
                case .rest(let rest, let nap):
                    var plan = week.days[0].plan
                    plan.rests.removeAll { $0 == rest }
                    if let nap, let step = nap.steps.first {
                        plan.items.append(DayPlan.Item(taskID: nap.id, stepID: step.id, interval: rest.interval, latestStart: rest.interval.start, reason: .earliestFit))
                    }
                    week.days[0].plan = Planner.charged(plan, tasks: tasks, day: days[0].interval, energy: energy, calendar: calendar, configuration: configuration)
                case .moved(let item, let start):
                    move(item) { _ in start }
                case .movedEarlier(let item):
                    move(item) { Planner.earlierSlot(for: $0, in: week.days[0].plan, tasks: tasks, context: days[0], now: now) }
                case .movedLater(let item):
                    move(item) { Planner.laterSlot(for: $0, in: week.days[0].plan, tasks: tasks, context: days[0], now: now) }
                }
            }
            // The next days are a forecast: planned again every time, from today as it is now.
            let later = Planner.planLaterDays(of: week, tasks: tasks, completions: completions, days: days, energy: energy, calendar: calendar, configuration: configuration)
            if later != week {
                week = later
                isChanged = true
            }
        } else {
            unchecked = Planner.unchecked(in: saved, yesterday: yesterday, tasks: tasks, completions: completions, calendar: calendar)
            if unchecked.isEmpty || pending.contains(where: { if case .answered = $0 { true } else { false } }) {
                unchecked = []
                week = planWeek()
                isChanged = true
            } else {
                week = WeekPlan(days: [])
            }
        }
        if isChanged {
            try? await repository.save(SavedPlan(day: today, madeAt: now, week: week, mode: mode, beforeMode: beforeMode))
        }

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
            plan: week.days.first?.plan ?? DayPlan(items: []),
            week: week,
            tasks: tasks,
            completions: completions,
            events: events.busyEvents(in: days[0].interval),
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

    private func removeSubscriber(_ id: UUID) {
        subscribers[id] = nil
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
        let energy = Planner.energyContext(routine: routine, busyIntervals: busyIntervals, tasks: tasks, completions: completions, from: today, dayCount: Self.dayCount, calendar: calendar, configuration: configuration.energy)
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
