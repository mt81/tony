import Foundation

/// What the days planned so far leave to the next.
struct WeekState {
    /// The completions, with the tasks planned on earlier days counted as done there, so their cadence moves on.
    var completions: [Completion]
    /// The charge at the start of the day being planned.
    var start: EnergyState
    /// Tasks slid to a later day, by the day's index, in the order they slid.
    var movedTo: [UUID: Int] = [:]
    var slidOrder: [UUID] = []

    /// Slides the task to the next day after `index` that keeps it, first in line there; false when there is none.
    mutating func slide(_ task: TonyTask, after index: Int, input: PlanInput) -> Bool {
        guard let later = Scheduler.nextLaterDay(for: task, after: index, days: input.days, completions: completions, calendar: input.calendar) else {
            return false
        }
        movedTo[task.id] = later
        slidOrder.removeAll { $0 == task.id }
        slidOrder.append(task.id)
        return true
    }
}

/// One day's charge: its nights and fixed load, from the charge it starts with, and the budget it is checked against.
struct DayEnergy {
    let interval: DateInterval
    /// Now, today; the start of the day, later.
    let from: Date
    let bedtime: Date
    let sleep: [SleepPeriod]
    let fixedLoad: [EnergyActivity]
    let start: EnergyState
    let input: PlanInput

    init(_ index: Int, input: PlanInput, start: EnergyState) {
        let interval = input.days[index].interval
        let from = index == 0 ? min(max(input.now, interval.start), interval.end) : interval.start
        let sleep = input.energy.sleep.filter { $0.interval.end > interval.start && $0.interval.start < interval.end }
        self.interval = interval
        self.from = from
        self.sleep = sleep
        bedtime = sleep.map(\.interval.start).filter { $0 > from && $0 < interval.end }.min() ?? interval.end
        fixedLoad = input.energy.activities.filter { $0.interval.end > interval.start && $0.interval.start < interval.end }
        self.start = start
        self.input = input
    }

    /// The day with its fixed load and the activities given.
    func forecast(adding activities: [EnergyActivity]) -> EnergyForecast {
        EnergyModel.forecast(
            from: start,
            at: interval.start,
            until: interval.end,
            inputs: EnergyInputs(sleep: sleep, activities: fixedLoad + activities),
            calendar: input.calendar,
            configuration: input.configuration.energy
        )
    }

    /// The day with its fixed load and the steps given.
    func forecast(with items: [DayPlan.Item]) -> EnergyForecast {
        forecast(adding: items.compactMap { Scheduler.activity(of: $0, in: input.tasks) })
    }

    /// The charge stays above the minimum until bedtime, and above the bedtime minimum then.
    func isWithinBudget(_ forecast: EnergyForecast) -> Bool {
        let lowest = forecast.lowestCharge(in: DateInterval(start: from, end: max(from, bedtime))) ?? 100
        let atBedtime = forecast.charge(at: bedtime.addingTimeInterval(-60)) ?? 100
        return lowest >= input.configuration.energy.minimumChargePercent && atBedtime >= input.configuration.energy.minimumBedtimeChargePercent
    }
}

/// One day being planned: what the user decided about it, its charge, and where its tasks go.
struct DayDraft {
    let index: Int
    let input: PlanInput
    let context: DayContext
    let energy: DayEnergy
    /// What the user decided about today; nil on the later days.
    let decisions: SavedPlan?
    let todays: [Completion]
    let today: Today?
    let ahead: Ahead?

    init(_ index: Int, input: PlanInput, start: EnergyState) {
        let context = input.days[index]
        let decisions = index == 0 ? input.today : nil
        let todays = index == 0 ? input.completions.filter { input.calendar.isDate($0.date, inSameDayAs: context.interval.start) } : []
        let today = decisions.map { Today($0, todays: todays, context: context, input: input) }
        self.index = index
        self.input = input
        self.context = context
        self.decisions = decisions
        self.todays = todays
        self.today = today
        energy = DayEnergy(index, input: input, start: start)
        ahead = today == nil ? Ahead(context: context, input: input) : nil
    }

    /// The tasks to place: the ones the user decided, else the day's due tasks.
    func toPlace(state: WeekState) -> [Scheduler.Candidate] {
        if let today {
            return today.toPlace
        }
        let userPlaced = ahead?.toPlace ?? []
        return userPlaced + Scheduler.candidates(index, context: context, from: energy.from, input: input, state: state)
            .filter { ahead?.leaves($0.task.id) != true }
    }

    /// A task the user added or put on this day.
    func isAdded(_ candidate: Scheduler.Candidate) -> Bool {
        decisions?.added.contains(candidate.task.id) == true || ahead?.toPlace.contains { $0.task.id == candidate.task.id } == true
    }

    /// The candidate's steps among the ones already placed; an added task goes in the first free slot when none fits its windows.
    func placed(_ candidate: Scheduler.Candidate, among items: [DayPlan.Item]) -> [DayPlan.Item] {
        let steps = place(candidate, among: items)
        return steps.nonEmpty ?? (isAdded(candidate) ? place(candidate.inAnyWindow, among: items) : [])
    }

    /// The tasks the day mode takes off the day; what the user added and naps stay.
    func leaving(_ items: [DayPlan.Item]) -> Set<UUID> {
        guard let mode = decisions?.mode else { return [] }
        let stays = Set((decisions?.added ?? []) + input.tasks.filter { $0.kind == .rest }.map(\.id))
        return Scheduler.modeLeaves(mode, items: items, stays: stays, input: input)
    }

    private func place(_ candidate: Scheduler.Candidate, among items: [DayPlan.Item]) -> [DayPlan.Item] {
        Scheduler.place(
            candidate,
            completions: todays.filter { $0.taskID == candidate.task.id },
            context: context,
            remainingContext: context.remaining(from: energy.from),
            occupied: items.map(\.interval),
            now: energy.from,
            forecast: energy.forecast(with: items),
            configuration: input.configuration.energy
        )
    }
}

extension Scheduler.Candidate {
    /// The same task with no window on it or its steps.
    var inAnyWindow: Self {
        var candidate = self
        candidate.task.requirements.windows = []
        for index in candidate.task.steps.indices {
            candidate.task.steps[index].requirements.windows = []
        }
        for index in candidate.remainingSteps.indices {
            candidate.remainingSteps[index].requirements.windows = []
        }
        return candidate
    }
}

extension Array {
    /// Nil when empty.
    var nonEmpty: Self? {
        isEmpty ? nil : self
    }
}

extension DateInterval {
    /// Whether the two share some time; touching ends do not count.
    func overlaps(_ other: DateInterval) -> Bool {
        start < other.end && other.start < end
    }
}
