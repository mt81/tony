import Foundation
import Testing
@testable import TonyCore

/// One run of the scheduler: the tasks, what is already kept, and the days from today. It starts on Saturday 7 November 2026
/// at 7:00, a free day at home, with the fixture routine.
struct SchedulerScene {
    var tasks: [TonyTask]
    var list: [SchedulerTask] = []
    var log: [SchedulerTask] = []
    var modes: [Date: DayMode] = [:]
    var routine = Fixtures.routine()
    var busyIntervals: [DateInterval] = []
    var weather: WeatherCondition?
    var now: Date
    var replanFrom: Date?
    var dayCount = 14
    var configuration: SchedulerConfiguration

    init(_ tasks: [TonyTask], day: Int = 7, hour: Int = 7, minute: Int = 0) throws {
        self.tasks = tasks
        now = try Fixtures.november(day, hour: hour, minute: minute)
        configuration = try Fixtures.configuration()
    }

    /// Every day of the scene is free of weekday work: nothing but the weekend rules decides what fits.
    mutating func takeWeekOff() {
        routine.homeDays = []
        routine.officeDays = []
    }

    func input() throws -> SchedulerInput {
        let today = Fixtures.calendar.startOfDay(for: now)
        let days = try (0..<dayCount).map { offset in
            let day = try #require(Fixtures.calendar.date(byAdding: .day, value: offset, to: today))
            return DayContext(
                routine: routine,
                busyIntervals: busyIntervals,
                conditions: DayConditions(weather: offset == 0 ? weather : nil),
                day: day,
                calendar: Fixtures.calendar
            )
        }
        let energy = Scheduler.energyContext(
            routine: routine,
            nights: [],
            workoutDays: [],
            busyIntervals: busyIntervals,
            log: log,
            from: today,
            dayCount: dayCount,
            calendar: Fixtures.calendar,
            configuration: configuration.energy
        )
        return SchedulerInput(
            tasks: tasks,
            list: list,
            log: log,
            days: days,
            modes: modes,
            now: now,
            replanFrom: replanFrom,
            energy: energy,
            calendar: Fixtures.calendar,
            configuration: configuration
        )
    }

    /// The scheduler list after the run: the first task of each set.
    func schedule() throws -> [SchedulerTask] {
        try output().list
    }

    func output() throws -> SchedulerOutput {
        Scheduler.schedule(try input())
    }
}

extension [SchedulerTask] {
    /// The tasks of the sets, each set in order.
    var flattened: [SchedulerTask] {
        flatMap(\.chain)
    }

    /// The set of the task, in order; empty when it has none.
    func set(of taskID: UUID) -> [SchedulerTask] {
        first { $0.taskID == taskID }?.chain ?? []
    }
}

extension SchedulerTask {
    /// When the task starts, as the day of November 2026 and the minutes into it.
    func isAt(_ day: Int, hour: Int, minute: Int = 0) throws -> Bool {
        scheduledAt == (try Fixtures.november(day, hour: hour, minute: minute))
    }

    /// The day of the start, as the start of that day.
    var day: Date {
        Fixtures.calendar.startOfDay(for: scheduledAt)
    }
}

extension Fixtures {
    /// A one-time task at a set time.
    static func taskAt(_ number: Int, _ name: String, at date: Date) throws -> TonyTask {
        var task = try Fixtures.task(number, name, cadence: nil)
        task.schedule = .onceAt(exactlyAt: date)
        return task
    }

    /// Laundry, due since before the tests start.
    static func dueLaundry() throws -> TonyTask {
        var task = try laundry()
        task.createdAt = try november(-10)
        return task
    }

    /// Meetings back to back from 9:00 to 22:00 on a day of November.
    static func meetingsAllDay(_ day: Int) throws -> [DateInterval] {
        try (9..<22).map { DateInterval(start: try november(day, hour: $0), duration: 3600) }
    }

    /// The whole of a day of November taken by a meeting.
    static func busyDay(_ day: Int) throws -> DateInterval {
        DateInterval(start: try november(day), end: try november(day + 1))
    }

    /// Drains high enough for a day of meetings, or a few moderate tasks, to use up the budget.
    static func drainingConfiguration() throws -> SchedulerConfiguration {
        var configuration = try configuration()
        configuration.energy.meetingPercentPerHour = 6
        configuration.energy.physicalPercentPerHour.moderate = 20
        return configuration
    }

    /// A task of one hour that drains moderately.
    static func moderateTask(_ number: Int, rank: Int, cadence: Cadence = .every(1, .day)) throws -> TonyTask {
        var task = try Fixtures.task(
            number,
            "Task \(number)",
            rank: rank,
            cadence: cadence,
            steps: [Subtask(id: try identifier(number * 100), name: "Task \(number)", duration: 3600)]
        )
        task.effort = Effort(physical: .moderate, mental: .none, feeling: .neutral)
        return task
    }
}
