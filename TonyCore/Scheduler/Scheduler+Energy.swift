import Foundation
import MemberwiseInit

/// What the energy model knows of the days being planned: the charge at the start of the first day,
/// the nights, and the load that does not depend on the plan (work, meetings, the commute, steps already done).
@MemberwiseInit
public struct EnergyContext: Sendable, Hashable {
    public var morning: EnergyState
    public var sleep: [SleepPeriod]
    var activities: [EnergyActivity]
}

/// The energy side of scheduling: the first morning's charge and the fixed load, and what a step drains.
extension Scheduler {

    /// The energy context of `dayCount` days from the start of `day`. The first morning's charge comes from the nights
    /// over the warm-up days, from a full reservoir, with the work, meetings, workouts and steps done on those days.
    /// A night kept from Health takes the place of the routine's night that ends the same day.
    static func energyContext(
        routine: Routine,
        nights: [Night],
        workoutDays: [WorkoutDay],
        busyIntervals: [DateInterval],
        log: [SchedulerTask],
        from day: Date,
        dayCount: Int,
        calendar: Calendar,
        configuration: EnergyConfiguration
    ) -> EnergyContext {
        let start = calendar.startOfDay(for: day)
        let warmUpStart = calendar.date(byAdding: .day, value: -configuration.warmUpDays, to: start) ?? start
        let end = calendar.date(byAdding: .day, value: dayCount, to: start) ?? start
        let span = DateInterval(start: warmUpStart, end: end)
        let sleep = routine.sleepPeriods(in: span, calendar: calendar).map { period in
            nights.first { calendar.isDate($0.day, inSameDayAs: period.interval.end) }?.sleepPeriod ?? period
        }
        let workouts = workoutDays.flatMap(\.workouts)
            .filter { $0.interval.end > span.start && $0.interval.start < span.end }
            .map { EnergyActivity(kind: .workout($0.intensity), interval: $0.interval) }
        let activities = fixedLoad(routine: routine, busyIntervals: busyIntervals, in: span, calendar: calendar)
            + workouts
            + log.compactMap(doneActivity)
        let warmUp = EnergyModel.forecast(
            from: .rested(configuration),
            at: warmUpStart,
            until: start,
            inputs: EnergyInputs(sleep: sleep, activities: activities),
            calendar: calendar,
            configuration: configuration
        )
        return EnergyContext(
            morning: warmUp.end,
            sleep: sleep.filter { $0.interval.end > start },
            activities: activities.filter { $0.interval.end >= start }
        )
    }

    /// Work hours on working days, split by lunch; the commute on office days; every meeting.
    static func fixedLoad(routine: Routine, busyIntervals: [DateInterval], in span: DateInterval, calendar: Calendar) -> [EnergyActivity] {
        func time(_ components: DateComponents, on day: Date) -> Date {
            calendar.date(bySettingHour: components.hour ?? 0, minute: components.minute ?? 0, second: 0, of: day) ?? day
        }
        var activities = busyIntervals.map { EnergyActivity(kind: .meeting, interval: $0) }
        var day = calendar.startOfDay(for: span.start)
        while day < span.end, let nextDay = calendar.date(byAdding: .day, value: 1, to: day) {
            let weekday = calendar.localeWeekday(of: day)
            let isOfficeDay = routine.officeDays.contains(weekday)
            if isOfficeDay || routine.homeDays.contains(weekday) {
                let workStart = time(routine.workStart, on: day)
                let workEnd = time(routine.workEnd, on: day)
                let lunchStart = min(max(time(routine.lunchStart, on: day), workStart), workEnd)
                let lunchEnd = min(max(time(routine.lunchEnd, on: day), lunchStart), workEnd)
                for (start, end) in [(workStart, lunchStart), (lunchEnd, workEnd)] where start < end {
                    activities.append(EnergyActivity(kind: .work, interval: DateInterval(start: start, end: end)))
                }
                if isOfficeDay {
                    activities.append(EnergyActivity(kind: .commute, interval: DateInterval(start: workStart, duration: 0)))
                    activities.append(EnergyActivity(kind: .commute, interval: DateInterval(start: workEnd, duration: 0)))
                }
            }
            day = nextDay
        }
        return activities.filter { $0.interval.end > span.start && $0.interval.start < span.end }
    }

    /// A step done, ending when it was checked.
    static func doneActivity(_ task: SchedulerTask) -> EnergyActivity? {
        task.completedAt.map { EnergyActivity(kind: .task(task.effort), interval: DateInterval(start: $0.addingTimeInterval(-task.duration), end: $0)) }
    }

    static func activity(of task: SchedulerTask) -> EnergyActivity {
        EnergyActivity(kind: .task(task.effort), interval: task.interval)
    }
}
