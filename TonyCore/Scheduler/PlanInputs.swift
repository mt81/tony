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

/// What one run reads once, whatever the number of days: the tasks, the list, the log, Health and the weather.
private struct Reading {
    let now: Date
    let calendar: Calendar
    let routine: Routine
    let tasks: [TonyTask]
    let list: [SchedulerTask]
    let log: [SchedulerTask]
    let modes: [Date: DayMode]
    let nights: [Night]
    let workoutDays: [WorkoutDay]
    let weather: WeatherCondition?
    let configuration: SchedulerConfiguration
}

/// Everything read for one run: the tasks, the scheduler list, the log, the calendar, Health and the weather, laid out as days.
struct PlanInputs {
    let now: Date
    let today: Date
    let horizonEnd: Date
    let calendar: Calendar
    let routine: Routine
    let tasks: [TonyTask]
    let list: [SchedulerTask]
    let log: [SchedulerTask]
    let modes: [Date: DayMode]
    let events: [CalendarEvent]
    let nights: [Night]
    let configuration: SchedulerConfiguration
    /// Today first, then the days after it.
    let days: [DayContext]
    let energy: EnergyContext
    private let reading: Reading

    /// Today and the `dayCount - 1` days after it. Nil when the tasks, the list or the log cannot be read.
    static func read(from sources: PlanSources, configuration: SchedulerConfiguration, now: Date, dayCount: Int) async -> PlanInputs? {
        let calendar = sources.calendar
        let today = calendar.startOfDay(for: now)
        guard
            let tasks = try? await sources.repository.tasks(),
            let list = try? await sources.repository.schedulerTasks(),
            let log = try? await sources.repository.taskLog()
        else {
            return nil
        }
        let routine = (try? await sources.repository.routine()) ?? .standard
        let warmUpStart = calendar.date(byAdding: .day, value: -configuration.energy.warmUpDays, to: today) ?? today
        let horizonEnd = calendar.date(byAdding: .day, value: dayCount, to: today) ?? today
        let events = (try? await sources.calendarSource.events(in: DateInterval(start: warmUpStart, end: horizonEnd))) ?? []
        await sources.keepHealth(from: warmUpStart, to: now, configuration: configuration.energy)
        let reading = Reading(
            now: now,
            calendar: calendar,
            routine: routine,
            tasks: tasks,
            list: list,
            log: log,
            modes: (try? await sources.repository.dayModes()) ?? [:],
            nights: (try? await sources.repository.nights()) ?? [],
            workoutDays: (try? await sources.repository.workoutDays()) ?? [],
            weather: await todaysWeather(for: routine, tasks: tasks, now: now, from: sources),
            configuration: configuration
        )
        return PlanInputs(reading, events: events, dayCount: dayCount)
    }

    /// The same inputs over `dayCount` days, more than now: only the calendar is read again.
    func extended(to dayCount: Int, from sources: PlanSources) async -> PlanInputs {
        let end = calendar.date(byAdding: .day, value: dayCount, to: today) ?? today
        let more = (try? await sources.calendarSource.events(in: DateInterval(start: horizonEnd, end: end))) ?? []
        return PlanInputs(reading, events: events + more, dayCount: dayCount)
    }

    private init(_ reading: Reading, events: [CalendarEvent], dayCount: Int) {
        let calendar = reading.calendar
        let configuration = reading.configuration
        let today = calendar.startOfDay(for: reading.now)
        let warmUpStart = calendar.date(byAdding: .day, value: -configuration.energy.warmUpDays, to: today) ?? today
        let horizonEnd = calendar.date(byAdding: .day, value: dayCount, to: today) ?? today
        let busyIntervals = events.busyIntervals(in: DateInterval(start: warmUpStart, end: horizonEnd))
        self.reading = reading
        now = reading.now
        self.today = today
        self.horizonEnd = horizonEnd
        self.calendar = calendar
        routine = reading.routine
        tasks = reading.tasks
        list = reading.list
        log = reading.log
        modes = reading.modes
        self.events = events
        nights = reading.nights
        self.configuration = configuration
        days = (0..<dayCount).map { offset in
            DayContext(
                routine: reading.routine,
                busyIntervals: busyIntervals,
                conditions: DayConditions(weather: offset == 0 ? reading.weather : nil),
                day: calendar.date(byAdding: .day, value: offset, to: today) ?? today,
                calendar: calendar
            )
        }
        energy = Scheduler.energyContext(
            routine: reading.routine,
            nights: reading.nights,
            workoutDays: reading.workoutDays,
            busyIntervals: busyIntervals,
            log: reading.log,
            from: today,
            dayCount: dayCount,
            calendar: calendar,
            configuration: configuration.energy
        )
    }

    /// Only today's weather is known, and only read when a task needs it.
    private static func todaysWeather(for routine: Routine, tasks: [TonyTask], now: Date, from sources: PlanSources) async -> WeatherCondition? {
        guard let place = routine.place, tasks.contains(where: \.needsWeather) else { return nil }
        return await sources.weatherSource.condition(on: now, at: place)
    }

    func schedulerInput(list: [SchedulerTask], replanFrom: Date? = nil) -> SchedulerInput {
        SchedulerInput(
            tasks: tasks,
            list: list,
            log: log,
            days: days,
            modes: modes,
            now: now,
            replanFrom: replanFrom,
            energy: energy,
            calendar: calendar,
            configuration: configuration
        )
    }

    /// The scheduler list laid out as the days a screen shows.
    func plannedDay(list: [SchedulerTask]) -> PlannedDay {
        let output = Scheduler.days(of: list, input: schedulerInput(list: list))
        let week = (0..<7).compactMap { offset -> WeekPlan.Day? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            return output.days.first { $0.date == day } ?? WeekPlan.Day(date: day, plan: DayPlan(items: []))
        }
        return PlannedDay(
            plannedAt: now,
            context: days[0],
            routine: routine,
            contexts: days,
            plan: week.first?.plan ?? DayPlan(items: []),
            week: WeekPlan(days: week),
            days: output.days,
            tasks: tasks,
            scheduled: TaskSets(heads: list).tasks,
            log: log,
            events: events.busyEvents(in: DateInterval(start: today, end: horizonEnd)),
            mode: modes[today],
            forecast: output.forecast
        )
    }
}

extension TonyTask {
    /// Whether the task, or one of its steps, can happen only in some weather: only then is the weather read.
    fileprivate var needsWeather: Bool {
        !requirements.neededWeather.isEmpty || steps.contains { !$0.requirements.neededWeather.isEmpty }
    }
}
