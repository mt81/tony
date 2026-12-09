import Foundation

extension EnergyForecast {
    /// The forecast with `inputs` in place of the ones it was made from, right up to `end` only. While awake, the charge
    /// moves in step with the reservoir, so each step moves by what the change took out of the reservoir before it. Nil when
    /// a step the change reaches is asleep, or the reservoir hits empty or full: only a new forecast tells then.
    func changed(to inputs: EnergyInputs, until end: Date, configuration: EnergyConfiguration) -> EnergyForecast? {
        let stepMinutes = EnergyModel.stepMinutes
        // One step past `end`: the minutes before it lean on the next step's charge.
        let last = min(max(Int((end.timeIntervalSince(start) / Double(60 * stepMinutes)).rounded(.up)) + 1, 0), steps.count)
        let load = EnergyLoad(steps: steps.count, of: stepMinutes, start: start, inputs: inputs, configuration: configuration)
        let unit = configuration.safte.capacityMinutes / 100
        var changed = steps.map(\.charge)
        var taken = 0.0
        for index in 0..<last {
            let step = steps[index]
            let difference = load.units(at: index, unit: unit) - step.load
            guard taken != 0 || difference != 0 else { continue }
            let reservoir = step.reservoir - taken
            guard !load.asleep[index], !step.clamped, reservoir > 0, reservoir < step.capacity else { return nil }
            changed[index] -= taken * step.chargePerUnit
            taken += difference
        }
        var forecast = self
        forecast.charges = EnergyModel.everyMinute(changed, count: charges.count)
        return forecast
    }
}
