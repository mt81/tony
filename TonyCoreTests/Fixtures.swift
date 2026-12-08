import Foundation
import Testing
@testable import TonyCore

enum Fixtures {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.firstWeekday = 2
        return calendar
    }()

    /// The same calendar with weeks starting on Sunday.
    static let sundayFirstCalendar: Calendar = {
        var sundayFirst = Fixtures.calendar
        sundayFirst.firstWeekday = 1
        return sundayFirst
    }()

    /// Day 2 is Monday 2 November 2026, so days 2 to 8 are one Monday-to-Sunday week.
    static func november(_ day: Int, hour: Int = 0, minute: Int = 0) throws -> Date {
        let components = DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute)
        return try #require(calendar.date(from: components))
    }

    /// Midnight of a day of November 2026, for the arguments of parameterised tests, which cannot throw.
    static func date(november day: Int) -> Date {
        Date(timeIntervalSince1970: 1_793_491_200 + TimeInterval(day - 1) * 86_400)
    }

    static func identifier(_ number: Int) throws -> UUID {
        let suffix = String(format: "%012d", number)
        return try #require(UUID(uuidString: "00000000-0000-0000-0000-\(suffix)"))
    }

    static func laundry() throws -> TonyTask {
        TonyTask(
            id: try identifier(1),
            name: "Laundry",
            icon: "washer",
            schedule: .repeating(.every(5, .day)),
            rank: 0,
            requirements: Requirements(location: .home),
            steps: [
                Subtask(id: try identifier(2), name: "Load", duration: 10 * 60, minimumGapToNextStep: 45 * 60),
                Subtask(id: try identifier(3), name: "Move to the dryer", duration: 5 * 60, minimumGapToNextStep: 90 * 60),
                Subtask(
                    id: try identifier(4),
                    name: "Fold",
                    duration: 15 * 60,
                    requirements: Requirements(windows: [.evening])
                )
            ],
            createdAt: try november(1)
        )
    }

    static func routine() -> Routine {
        Routine(
            homeDays: [.monday, .friday],
            officeDays: [.tuesday, .wednesday, .thursday],
            workStart: DateComponents(hour: 9, minute: 0),
            workEnd: DateComponents(hour: 17, minute: 0),
            wakeTime: DateComponents(hour: 7, minute: 0),
            bedtime: DateComponents(hour: 23, minute: 0)
        )
    }

    /// The standard routine, with a saved place for the weather.
    static var routineWithPlace: Routine {
        var routine = Routine.standard
        routine.place = Place(name: "Lyon", latitude: 45.76, longitude: 4.84)
        return routine
    }

    /// A task due since 1 November, with one 30-minute step unless told otherwise.
    /// Without a cadence it is a one-time task, by `mustHappenBy` when given.
    static func task(
        _ number: Int,
        _ name: String,
        rank: Int = 0,
        cadence: Cadence? = .every(5, .day),
        requirements: Requirements = Requirements(),
        steps: [Subtask]? = nil,
        mustHappenBy: Date? = nil
    ) throws -> TonyTask {
        let schedule: Schedule = if let cadence { .repeating(cadence) } else { .onceBetween(start: nil, end: mustHappenBy) }
        let singleStep = Subtask(id: try identifier(number * 100), name: name, duration: 30 * 60)
        return TonyTask(
            id: try identifier(number),
            name: name,
            icon: "star",
            schedule: schedule,
            rank: rank,
            requirements: requirements,
            steps: steps ?? [singleStep],
            createdAt: try november(1)
        )
    }

    static func dayContext(
        day: Int,
        routine: Routine = routine(),
        busyIntervals: [DateInterval] = [],
        conditions: DayConditions = DayConditions()
    ) throws -> DayContext {
        DayContext(
            routine: routine,
            busyIntervals: busyIntervals,
            conditions: conditions,
            day: try november(day),
            calendar: calendar
        )
    }
}

extension Fixtures {
    /// A subtask of a task done at `date`, as the log keeps it. A set of its own unless given.
    static func done(
        taskID: UUID,
        at date: Date,
        subtaskID: UUID = UUID(),
        setID: UUID = UUID(),
        duration: TimeInterval = 30 * 60
    ) -> SchedulerTask {
        SchedulerTask(
            id: UUID(),
            taskID: taskID,
            subtaskID: subtaskID,
            setID: setID,
            name: "Done",
            icon: "star",
            duration: duration,
            minimumGapToNextStep: 0,
            requirements: Requirements(),
            effort: Effort(),
            timing: .flexible(notBefore: nil, by: nil),
            scheduledAt: date.addingTimeInterval(-duration),
            completedAt: date
        )
    }

    /// What was done of each task: the log, with nothing undone unless given.
    static func history(_ log: [SchedulerTask] = [], scheduled: [SchedulerTask] = []) -> TaskHistory {
        TaskHistory(log: log, scheduled: scheduled)
    }
}

extension Fixtures {
    /// The values shipped with the app.
    static func configuration() throws -> SchedulerConfiguration {
        try SchedulerConfiguration.bundled()
    }
}

extension Fixtures {
    /// The energy of the week starting on `day`, after the routine's nights and nothing else.
    static func energy(
        routine: Routine = routine(),
        nights: [Night] = [],
        workoutDays: [WorkoutDay] = [],
        busyIntervals: [DateInterval] = [],
        log: [SchedulerTask] = [],
        day: Int,
        dayCount: Int = 1
    ) throws -> EnergyContext {
        Scheduler.energyContext(
            routine: routine,
            nights: nights,
            workoutDays: workoutDays,
            busyIntervals: busyIntervals,
            log: log,
            from: try november(day),
            dayCount: dayCount,
            calendar: calendar,
            configuration: try configuration().energy
        )
    }
}

extension TimeInterval {
    /// Steps are planned to the minute.
    var roundedToTheMinute: TimeInterval {
        (self / 60).rounded() * 60
    }
}

extension Tag {
    /// The rule comes from what the code does where the spec is silent: Matteo verifies it before it counts as spec.
    @Tag static var toVerify: Self
}
