import Foundation
import MemberwiseInit

/// What the energy model knows of the days being planned: the charge at the start of the first day,
/// the nights, and the load that does not depend on the plan (work, meetings, the commute, steps already done).
@MemberwiseInit(.public)
public struct EnergyContext: Sendable, Hashable {
    public var morning: EnergyState
    public var sleep: [SleepPeriod]
    public var activities: [EnergyActivity]
}

/// The energy side of planning: the week's starting charge and fixed load, what a step drains, and the rest proposal.
extension Planner {

    /// The energy context of `dayCount` days from the start of `day`. The first morning's charge comes from the nights
    /// over the warm-up days, from a full reservoir, with the work, meetings, workouts and steps done on those days.
    /// A night kept from Health takes the place of the routine's night that ends the same day.
    public static func energyContext(
        routine: Routine,
        nights: [Night],
        workoutDays: [WorkoutDay],
        busyIntervals: [DateInterval],
        tasks: [TonyTask],
        completions: [Completion],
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
            + doneSteps(tasks: tasks, completions: completions)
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

    /// The steps done, each ending when it was checked.
    static func doneSteps(tasks: [TonyTask], completions: [Completion]) -> [EnergyActivity] {
        completions.compactMap { completion in
            guard
                completion.outcome == .done,
                let stepID = completion.stepID,
                let task = tasks.first(where: { $0.id == completion.taskID }),
                let step = task.steps.first(where: { $0.id == stepID })
            else {
                return nil
            }
            return EnergyActivity(kind: activityKind(of: step, in: task), interval: DateInterval(start: completion.date.addingTimeInterval(-step.duration), end: completion.date))
        }
    }

    static func activityKind(of step: Step, in task: TonyTask) -> EnergyActivity.Kind {
        if task.kind == .rest {
            return .nap
        }
        return step.mode == .background ? .backgroundTask : .task(task.effort(of: step))
    }

    static func activity(of item: DayPlan.Item, in tasks: [TonyTask]) -> EnergyActivity? {
        guard let task = tasks.first(where: { $0.id == item.taskID }), let step = task.steps.first(where: { $0.id == item.stepID }) else { return nil }
        return EnergyActivity(kind: activityKind(of: step, in: task), interval: item.interval)
    }

    /// Before the first active step that would drop the charge below the floor, a nap when it ends the day with more charge
    /// than going on: the step then starts groggier but with more in the reservoir.
    static func restProposal(
        items: [DayPlan.Item],
        tasks: [TonyTask],
        context: DayContext,
        from: Date,
        bedtime: Date,
        final: EnergyForecast,
        /// The day with its fixed load and the activities given, without the planned steps.
        forecast: ([EnergyActivity]) -> EnergyForecast,
        configuration: EnergyConfiguration
    ) -> DayPlan.Rest? {
        let length = configuration.restMinutes * 60
        let atBedtime = bedtime.addingTimeInterval(-60)
        for item in items {
            guard
                let task = tasks.first(where: { $0.id == item.taskID }),
                let step = task.steps.first(where: { $0.id == item.stepID }),
                step.mode == .active,
                (final.lowestCharge(in: item.interval) ?? 100) < configuration.minimumChargePercent
            else {
                continue
            }
            let nap = DateInterval(start: item.interval.start.addingTimeInterval(-length), duration: length)
            let isFree = nap.start >= from
                && context.blocks.filter { $0.interval.overlaps(nap) }.allSatisfy { $0.availability == .free }
                && !items.contains { $0.stepID != item.stepID && $0.interval.overlaps(nap) && isActive($0, in: tasks) }
            guard isFree else { return nil }

            // Every planned step as it is, but this one at the speed it would have after the nap.
            let others = items.filter { $0.stepID != item.stepID }.compactMap { other -> EnergyActivity? in
                guard let otherTask = tasks.first(where: { $0.id == other.taskID }), let otherStep = otherTask.steps.first(where: { $0.id == other.stepID }) else { return nil }
                return EnergyActivity(kind: activityKind(of: otherStep, in: otherTask), interval: other.interval)
            }
            let napped = forecast(others + [EnergyActivity(kind: .nap, interval: nap)])
            let duration = stretched(step.duration, atCharge: napped.charge(at: item.interval.start), configuration)
            let rested = forecast(others + [
                EnergyActivity(kind: .nap, interval: nap),
                EnergyActivity(kind: activityKind(of: step, in: task), interval: DateInterval(start: item.interval.start, duration: duration)),
            ])
            let restedCharge = rested.charge(at: atBedtime) ?? 0
            let goingOnCharge = final.charge(at: atBedtime) ?? 0
            return restedCharge > goingOnCharge ? DayPlan.Rest(interval: nap, beforeStepID: item.stepID) : nil
        }
        return nil
    }
}
