import Foundation

/// One day's charge: its night and fixed load, from the charge it starts with, and the budget it is checked against.
struct DayEnergy {
    private let interval: DateInterval
    /// Now, today; the start of the day, later.
    let from: Date
    private let bedtime: Date
    private let sleep: [SleepPeriod]
    private let fixedLoad: [EnergyActivity]
    /// The charge the day starts with.
    let start: EnergyState
    private let calendar: Calendar
    private let configuration: EnergyConfiguration

    init(day: DayContext, start: EnergyState, input: SchedulerInput) {
        let interval = day.interval
        let from = min(max(input.now, interval.start), interval.end)
        let sleep = input.energy.sleep.filter { $0.interval.end > interval.start && $0.interval.start < interval.end }
        self.interval = interval
        self.from = from
        self.sleep = sleep
        bedtime = sleep.map(\.interval.start).filter { $0 > from && $0 < interval.end }.min() ?? interval.end
        fixedLoad = input.energy.activities.filter { $0.interval.end > interval.start && $0.interval.start < interval.end }
        self.start = start
        calendar = input.calendar
        configuration = input.configuration.energy
    }

    /// The day with its fixed load and the activities given.
    func forecast(adding activities: [EnergyActivity]) -> EnergyForecast {
        EnergyModel.forecast(
            from: start,
            at: interval.start,
            until: interval.end,
            inputs: EnergyInputs(sleep: sleep, activities: fixedLoad + activities),
            calendar: calendar,
            configuration: configuration
        )
    }

    /// Whether the day stays within budget with `activities` in place of the ones `forecast` was made with, worked out from
    /// the difference when it can be.
    func isWithinBudget(with activities: [EnergyActivity], changing forecast: EnergyForecast) -> Bool {
        let inputs = EnergyInputs(sleep: sleep, activities: fixedLoad + activities)
        let changed = forecast.changed(to: inputs, until: bedtime, configuration: configuration) ?? self.forecast(adding: activities)
        return isWithinBudget(changed)
    }

    /// The charge stays above the minimum until bedtime, and above the bedtime minimum then.
    private func isWithinBudget(_ forecast: EnergyForecast) -> Bool {
        let lowest = forecast.lowestCharge(in: DateInterval(start: from, end: max(from, bedtime))) ?? 100
        let atBedtime = forecast.charge(at: bedtime.addingTimeInterval(-60)) ?? 100
        return lowest >= configuration.minimumChargePercent && atBedtime >= configuration.minimumBedtimeChargePercent
    }
}
