import Foundation

/// The sources a plan is read from, with the calendar its days are counted in.
struct PlanSources {
    let repository: any Repository
    let calendarSource: any CalendarSource
    let weatherSource: any WeatherSource
    let healthSource: any HealthSource
    let calendar: Calendar

    /// Keeps the night and the workouts of each day from `start` to `end` that Health has, and drops the night of a day
    /// it has none for. When Health cannot be read, as while the iPhone is locked, or is unavailable, the ones kept before stay.
    func keepHealth(from start: Date, to end: Date, configuration: EnergyConfiguration) async {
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
}

/// What the user decided about today and the days after it, as far as it still counts.
struct PlanDecisions {
    /// Nil while today is not planned yet.
    let today: SavedPlan?
    /// What the user did to the days from today on; to today's only while today is not planned yet.
    let laterDays: [SavedPlan.LaterDay]

    init(saved: SavedPlan?, inputs: PlanInputs) {
        today = saved.flatMap { inputs.calendar.isDate($0.day, inSameDayAs: inputs.today) ? $0 : nil }
        laterDays = (saved?.laterDays ?? []).filter { $0.day >= inputs.today }
    }
}

/// Everything read for one plan: the tasks, the completions, the calendar, Health and the weather, laid out as days.
struct PlanInputs {
    let now: Date
    let today: Date
    let yesterday: Date
    let horizonEnd: Date
    let calendar: Calendar
    let configuration: SchedulerConfiguration
    let routine: Routine
    let tasks: [TonyTask]
    let completions: [Completion]
    let events: [CalendarEvent]
    let nights: [Night]
    /// Today first, then the days after it.
    let days: [DayContext]
    let energy: EnergyContext

    /// Nil when the tasks or the completions cannot be read.
    static func read(from sources: PlanSources, configuration: SchedulerConfiguration, now: Date) async -> PlanInputs? {
        let calendar = sources.calendar
        let today = calendar.startOfDay(for: now)
        guard
            let tasks = try? await sources.repository.tasks(),
            let completions = try? await sources.repository.completions(),
            let yesterday = calendar.date(byAdding: .day, value: -1, to: today)
        else {
            return nil
        }
        let routine = (try? await sources.repository.routine()) ?? .standard
        let warmUpStart = calendar.date(byAdding: .day, value: -configuration.energy.warmUpDays, to: today) ?? today
        let horizonEnd = calendar.date(byAdding: .day, value: SchedulerCoordinator.dayCount, to: today) ?? today
        let span = DateInterval(start: warmUpStart, end: horizonEnd)
        let events = (try? await sources.calendarSource.events(in: span)) ?? []
        let busyIntervals = events.busyIntervals(in: span)
        await sources.keepHealth(from: warmUpStart, to: now, configuration: configuration.energy)
        let nights = (try? await sources.repository.nights()) ?? []
        let workoutDays = (try? await sources.repository.workoutDays()) ?? []
        let weather = await todaysWeather(for: routine, tasks: tasks, now: now, from: sources)
        let days = (0..<SchedulerCoordinator.dayCount).map { offset in
            DayContext(
                routine: routine,
                busyIntervals: busyIntervals,
                conditions: DayConditions(weather: offset == 0 ? weather : nil),
                day: calendar.date(byAdding: .day, value: offset, to: today) ?? today,
                calendar: calendar
            )
        }
        let energy = Scheduler.energyContext(
            routine: routine,
            nights: nights,
            workoutDays: workoutDays,
            busyIntervals: busyIntervals,
            tasks: tasks,
            completions: completions,
            from: today,
            dayCount: SchedulerCoordinator.dayCount,
            calendar: calendar,
            configuration: configuration.energy
        )
        return PlanInputs(
            now: now,
            today: today,
            yesterday: yesterday,
            horizonEnd: horizonEnd,
            calendar: calendar,
            configuration: configuration,
            routine: routine,
            tasks: tasks,
            completions: completions,
            events: events,
            nights: nights,
            days: days,
            energy: energy
        )
    }

    /// Only today's weather is known, and only read when a task needs it.
    private static func todaysWeather(for routine: Routine, tasks: [TonyTask], now: Date, from sources: PlanSources) async -> WeatherCondition? {
        guard let place = routine.place, tasks.contains(where: \.needsWeather) else { return nil }
        return await sources.weatherSource.condition(on: now, at: place)
    }

    func planInput(_ decisions: PlanDecisions) -> PlanInput {
        PlanInput(
            tasks: tasks,
            completions: completions,
            days: days,
            now: now,
            energy: energy,
            calendar: calendar,
            configuration: configuration,
            today: decisions.today,
            laterDays: decisions.laterDays
        )
    }

    /// Yesterday's tasks not checked off, while today is not decided and not planned afresh.
    func unchecked(saved: SavedPlan?, decisions: PlanDecisions, plansAfreshOn: Date?) -> [TonyTask] {
        guard decisions.today == nil, plansAfreshOn != today else { return [] }
        return Scheduler.unchecked(in: saved, yesterday: yesterday, tasks: tasks, completions: completions, calendar: calendar)
    }

    /// Today's charge minute by minute, with the plan's steps.
    func forecast(of plan: DayPlan) -> EnergyForecast {
        let day = days[0].interval
        return EnergyModel.forecast(
            from: energy.morning,
            at: day.start,
            until: day.end,
            inputs: EnergyInputs(
                sleep: energy.sleep.filter { $0.interval.end > day.start && $0.interval.start < day.end },
                activities: energy.activities.filter { $0.interval.end > day.start && $0.interval.start < day.end }
                    + plan.items.compactMap { Scheduler.activity(of: $0, in: tasks) }
            ),
            calendar: calendar,
            configuration: configuration.energy
        )
    }

    func checks(of plan: DayPlan) -> [(task: TonyTask, check: TaskCheck)] {
        Scheduler.check(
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
    }

    func plannedDay(week: WeekPlan, unchecked: [TonyTask], mode: DayMode?) -> PlannedDay {
        let plan = week.days.first?.plan
        return PlannedDay(
            plannedAt: now,
            context: days[0],
            routine: routine,
            contexts: days,
            plan: plan ?? DayPlan(items: []),
            week: week,
            tasks: tasks,
            completions: completions,
            events: events.busyEvents(in: DateInterval(start: today, end: horizonEnd)),
            unchecked: unchecked,
            mode: mode,
            forecast: plan.map(forecast(of:))
        )
    }
}

extension TonyTask {
    /// Whether the task, or one of its steps, can happen only in some weather: only then is the weather read.
    fileprivate var needsWeather: Bool {
        !requirements.neededWeather.isEmpty || steps.contains { !$0.requirements.neededWeather.isEmpty }
    }
}
