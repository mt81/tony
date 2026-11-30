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

extension Planner {
    /// Plans the days in order: today from `now` to the minute, then each next day from where the one before leaves the charge.
    /// Tasks are taken by score while the charge stays above the floor, and above the floor plus the evening reserve at bedtime.
    /// A task that does not fit goes to the later day with the lightest load that keeps its cadence, deadline and windows.
    /// A task with a deadline is never dropped.
    public static func planWeek(
        tasks: [TonyTask],
        completions: [Completion],
        days: [DayContext],
        now: Date,
        energy: EnergyContext,
        calendar: Calendar,
        configuration: PlannerConfiguration
    ) -> WeekPlan {
        var week = WeekState(completions: completions, start: energy.morning)
        var planned: [WeekPlan.Day] = []
        for index in days.indices {
            planned.append(planDay(index, tasks: tasks, days: days, now: now, energy: energy, week: &week, calendar: calendar, configuration: configuration))
        }
        return WeekPlan(days: planned)
    }

    /// One day planned on its own, as the first day of a week of one.
    public static func plan(
        tasks: [TonyTask],
        completions: [Completion],
        context: DayContext,
        now: Date,
        energy: EnergyContext,
        calendar: Calendar,
        configuration: PlannerConfiguration
    ) -> DayPlan {
        planWeek(tasks: tasks, completions: completions, days: [context], now: now, energy: energy, calendar: calendar, configuration: configuration)
            .days.first?.plan ?? DayPlan(items: [])
    }

    /// The energy context of `dayCount` days from the start of `day`. The first morning's charge comes from the routine's nights
    /// over the warm-up days, from a full reservoir, with the work, meetings and steps done on those days.
    public static func energyContext(
        routine: Routine,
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
        let sleep = routine.sleepPeriods(in: span, calendar: calendar)
        let activities = fixedLoad(routine: routine, busyIntervals: busyIntervals, in: span, calendar: calendar)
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

    // MARK: One day

    /// What the days planned so far leave to the next.
    private struct WeekState {
        /// The completions, with the tasks planned on earlier days counted as done there, so their cadence moves on.
        var completions: [Completion]
        /// The charge at the start of the day being planned.
        var start: EnergyState
        /// Tasks moved to a later day, by the day's index.
        var movedTo: [UUID: Int] = [:]
        /// What the tasks moved to each day cost, in %.
        var movedCost: [Int: Double] = [:]
    }

    private static func planDay(
        _ index: Int,
        tasks: [TonyTask],
        days: [DayContext],
        now: Date,
        energy: EnergyContext,
        week: inout WeekState,
        calendar: Calendar,
        configuration: PlannerConfiguration
    ) -> WeekPlan.Day {
        let context = days[index]
        let dayInterval = context.interval
        let isToday = index == 0
        let from = isToday ? min(max(now, dayInterval.start), dayInterval.end) : dayInterval.start
        let remainingContext = context.remaining(from: from)
        let sleep = energy.sleep.filter { $0.interval.end > dayInterval.start && $0.interval.start < dayInterval.end }
        let bedtime = sleep.map(\.interval.start).filter { $0 > from && $0 < dayInterval.end }.min() ?? dayInterval.end
        let fixedLoad = energy.activities.filter { $0.interval.end > dayInterval.start && $0.interval.start < dayInterval.end }
        var activities = fixedLoad
        let startState = week.start

        /// The day with its fixed load, the activities given, and the steps planned so far unless told otherwise.
        func forecast(_ extra: [EnergyActivity], withPlannedSteps: Bool = true) -> EnergyForecast {
            EnergyModel.forecast(
                from: startState,
                at: dayInterval.start,
                until: dayInterval.end,
                inputs: EnergyInputs(sleep: sleep, activities: (withPlannedSteps ? activities : fixedLoad) + extra),
                calendar: calendar,
                configuration: configuration.energy
            )
        }
        func isWithinBudget(_ forecast: EnergyForecast) -> Bool {
            let lowest = forecast.lowestCharge(in: DateInterval(start: from, end: max(from, bedtime))) ?? 100
            let atBedtime = forecast.charge(at: bedtime.addingTimeInterval(-60)) ?? 100
            return lowest >= configuration.energy.floor && atBedtime >= configuration.energy.floor + configuration.energy.eveningReserve
        }

        let dayCompletions = isToday ? week.completions.filter { calendar.isDate($0.date, inSameDayAs: from) } : []
        // A nap joins a day only when the user adds it.
        let candidates = Planner.candidates(
            tasks: tasks.filter { $0.kind != .rest },
            completions: week.completions,
            context: remainingContext,
            now: from,
            calendar: calendar,
            configuration: configuration
        )
        .filter { week.movedTo[$0.task.id].map { $0 <= index } ?? true }
        // Tasks moved here come first, then the ones with a deadline, then the rest by score.
        let ordered = candidates.filter { week.movedTo[$0.task.id] == index }
            + candidates.filter { week.movedTo[$0.task.id] != index && $0.hasDeadline }
            + candidates.filter { week.movedTo[$0.task.id] != index && !$0.hasDeadline }

        var current = forecast([])
        var items: [DayPlan.Item] = []
        var movedForEnergy: [UUID] = []
        var occupied: [DateInterval] = []
        for candidate in ordered {
            let task = candidate.task
            let placed = placeAtTheirSpeed(
                candidate,
                completions: dayCompletions.filter { $0.taskID == task.id },
                context: context,
                remainingContext: remainingContext,
                occupied: occupied,
                now: from,
                forecast: current,
                configuration: configuration.energy
            )
            guard let last = placed.last else { continue }
            let stepActivities = placed.compactMap { item in
                task.steps.first { $0.id == item.stepID }.map { EnergyActivity(kind: activityKind(of: $0, in: task), interval: item.interval) }
            }
            let next = forecast(stepActivities)

            if !isWithinBudget(next),
               let later = cheapestLaterDay(for: task, after: index, days: days, completions: week.completions, movedCost: week.movedCost, calendar: calendar, configuration: configuration) {
                week.movedTo[task.id] = later
                week.movedCost[later, default: 0] += cost(of: task, on: days[later].interval.start, calendar: calendar, configuration: configuration.energy)
                if isToday {
                    movedForEnergy.append(task.id)
                }
                continue
            }
            guard isWithinBudget(next) || candidate.hasDeadline else { continue }

            items += placed
            let activeIDs = Set(task.steps.filter { $0.mode == .active }.map(\.id))
            occupied += placed.filter { activeIDs.contains($0.stepID) }.map(\.interval)
            activities += stepActivities
            current = next
            week.completions.append(Completion(id: UUID(), taskID: task.id, date: last.interval.end, outcome: .done))
        }

        items.sort { ($0.interval.start, $0.stepID.uuidString) < ($1.interval.start, $1.stepID.uuidString) }
        for itemIndex in items.indices {
            items[itemIndex].charge = current.charge(at: items[itemIndex].interval.start)
        }
        let rests = isToday
            ? restProposal(
                items: items,
                tasks: tasks,
                context: context,
                from: from,
                bedtime: bedtime,
                final: current,
                forecast: { forecast($0, withPlannedSteps: false) },
                configuration: configuration.energy
            ).map { [$0] } ?? []
            : []
        week.start = current.end
        return WeekPlan.Day(date: dayInterval.start, plan: DayPlan(items: items, rests: rests, movedForEnergy: movedForEnergy))
    }

    /// Places the task's steps at the speed of the charge they start with, to the minute.
    static func placeAtTheirSpeed(
        _ candidate: Candidate,
        completions: [Completion],
        context: DayContext,
        remainingContext: DayContext,
        occupied: [DateInterval],
        now: Date,
        forecast: EnergyForecast,
        configuration: EnergyConfiguration
    ) -> [DayPlan.Item] {
        let atFullSpeed = place(candidate, completions: completions, context: context, remainingContext: remainingContext, occupied: occupied, now: now)
        var durations: [UUID: TimeInterval] = [:]
        for item in atFullSpeed {
            guard let step = candidate.task.steps.first(where: { $0.id == item.stepID }), step.mode == .active else { continue }
            durations[step.id] = stretched(step.duration, atCharge: forecast.charge(at: item.interval.start), configuration)
        }
        let atTheirSpeed = place(candidate, completions: completions, context: context, remainingContext: remainingContext, occupied: occupied, now: now, durations: durations)
        return atTheirSpeed.isEmpty ? atFullSpeed : atTheirSpeed
    }

    private static func stretched(_ duration: TimeInterval, atCharge charge: Double?, _ configuration: EnergyConfiguration) -> TimeInterval {
        (EnergyModel.duration(of: duration, atCharge: charge ?? 100, configuration) / 60).rounded() * 60
    }

    /// The later day with the lightest load on which the task is still due, fits, and meets its deadline; nil when there is none.
    static func cheapestLaterDay(
        for task: TonyTask,
        after index: Int,
        days: [DayContext],
        completions: [Completion],
        movedCost: [Int: Double] = [:],
        calendar: Calendar,
        configuration: PlannerConfiguration
    ) -> Int? {
        let lastDay = task.mustHappenBy.map { calendar.startOfDay(for: $0) }
        let options = days.indices.filter { later in
            guard later > index else { return false }
            let context = days[later]
            let day = context.interval.start
            if let lastDay, day > lastDay {
                return false
            }
            return task.isDue(completions: completions, on: day, calendar: calendar)
                && task.steps.allSatisfy { step in context.blocks.contains { fits(step, of: task, in: $0, conditions: context.conditions) } }
        }
        return options.min { first, second in
            let firstLoad = load(of: days[first], calendar: calendar, configuration: configuration.energy) + movedCost[first, default: 0]
            let secondLoad = load(of: days[second], calendar: calendar, configuration: configuration.energy) + movedCost[second, default: 0]
            return (firstLoad, first) < (secondLoad, second)
        }
    }

    /// What a day's work and meetings cost, in %.
    private static func load(of context: DayContext, calendar: Calendar, configuration: EnergyConfiguration) -> Double {
        let busy = context.blocks.filter { $0.availability == .busy }.map { EnergyActivity(kind: .meeting, interval: $0.interval) }
        let work = context.blocks.filter { $0.availability == .partiallyAvailable }.map { EnergyActivity(kind: .work, interval: $0.interval) }
        return cost(of: busy + work, over: context.interval, calendar: calendar, configuration: configuration)
    }

    /// What the task's steps cost back to back from the start of the day, in %.
    private static func cost(of task: TonyTask, on day: Date, calendar: Calendar, configuration: EnergyConfiguration) -> Double {
        var cursor = day
        var activities: [EnergyActivity] = []
        for step in task.steps {
            activities.append(EnergyActivity(kind: activityKind(of: step, in: task), interval: DateInterval(start: cursor, duration: step.duration)))
            cursor = cursor.addingTimeInterval(step.duration + step.minimumGapToNextStep)
        }
        return cost(of: activities, over: DateInterval(start: day, end: max(cursor, day.addingTimeInterval(60))), calendar: calendar, configuration: configuration)
    }

    /// What the activities drain over the interval, awake, in % of a full reservoir.
    private static func cost(of activities: [EnergyActivity], over interval: DateInterval, calendar: Calendar, configuration: EnergyConfiguration) -> Double {
        let reference = EnergyState(reservoir: configuration.safte.capacity / 2, capacity: configuration.safte.capacity)
        func end(_ activities: [EnergyActivity]) -> Double {
            EnergyModel.forecast(from: reference, at: interval.start, until: interval.end, inputs: EnergyInputs(activities: activities), calendar: calendar, configuration: configuration)
                .end.reservoir
        }
        return (end([]) - end(activities)) / (configuration.safte.capacity / 100)
    }

    /// Before the first active step that would drop the charge below the floor, a nap when it ends the day with more charge
    /// than going on: the step then starts groggier but with more in the reservoir.
    private static func restProposal(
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
                (final.lowestCharge(in: item.interval) ?? 100) < configuration.floor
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

    static func isActive(_ item: DayPlan.Item, in tasks: [TonyTask]) -> Bool {
        tasks.first { $0.id == item.taskID }?.steps.first { $0.id == item.stepID }?.mode == .active
    }
}

extension DateInterval {
    /// Whether the two share some time; touching ends do not count.
    func overlaps(_ other: DateInterval) -> Bool {
        start < other.end && other.start < end
    }
}
