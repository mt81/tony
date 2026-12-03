import Foundation

/// A day of the Debug plan check as an energy ledger, like a bank statement: the charge at waking, each cause, the
/// charge at bedtime. English, not translated.
struct PlanCheckText {
    var day: DateInterval
    var wake: Date
    var bedtime: Date
    var ledger: EnergyLedger
    var lastNight: Night?
    var previousBedtimeCharge: Double?
    /// The task of each planned step's activity.
    var activityNames: [EnergyActivity: String]
    var floor: Double
    var bedtimeMinimum: Double
    var peakHour: Double
    var time: Date.FormatStyle
    var weekday: Date.FormatStyle

    var lines: [String] {
        var lines = ["\(day.start.formatted(weekday).uppercased()) · woke \(wake.formatted(time)) at \(percent(ledger.start))"]
        if let lastNight {
            let refilled = previousBedtimeCharge.map { ", refilled \(signed(ledger.start - $0, digits: 0))" } ?? ""
            lines.append("  Last night: slept \(lastNight.interval.start.formatted(time))–\(lastNight.interval.end.formatted(time)), \(lastNight.awakenings) awakenings\(refilled)")
        }
        lines.append("\(wake.formatted(time).padding(toLength: 5, withPad: " ", startingAt: 0)) \(percent(ledger.start)) woke up")
        lines += rows
        lines.append("\(bedtime.formatted(time)) \(percent(ledger.end)) bedtime (limits: \(Int(floor))% all day, \(Int(bedtimeMinimum))% at bedtime)")
        return lines
    }

    func taskLine(task: TonyTask, check: TaskCheck) -> String {
        switch check {
        case .planned(let date): "✓ \(task.name) \(date.formatted(time)) · costs \(percent(cost(ofTask: task.name)).replacingOccurrences(of: "-", with: ""))"
        case .doneToday: "– \(task.name): done today"
        case .refusedToday: "– \(task.name): refused today"
        case .notDue: "– \(task.name): not due"
        case .noBlock: "✗ \(task.name): a step fits no block (place, window or weather)"
        case .noRoom: "✗ \(task.name): no free time where it fits"
        case .fits(let at, let lowest, let atBedtime):
            "✗ \(task.name): fits at \(at.formatted(time)) (lowest \(percent(lowest)), bedtime \(percent(atBedtime))) but was not planned"
        case .overBudget(let at, let lowest, let atBedtime):
            "✗ \(task.name): over budget at \(at.formatted(time)) (lowest \(percent(lowest)), bedtime \(percent(atBedtime)))"
        }
    }

    private var rows: [String] {
        let hours = max(bedtime.timeIntervalSince(wake), 0) / 3600
        func total(_ matches: (EnergyActivity.Kind) -> Bool) -> Double {
            ledger.entries.reduce(0) { sum, entry in
                if case .activity(let activity) = entry.cause, matches(activity.kind) { sum + entry.percent } else { sum }
            }
        }
        func duration(_ matches: (EnergyActivity.Kind) -> Bool) -> TimeInterval {
            ledger.entries.reduce(0) { sum, entry in
                if case .activity(let activity) = entry.cause, matches(activity.kind) { sum + activity.interval.duration } else { sum }
            }
        }
        func isWork(_ kind: EnergyActivity.Kind) -> Bool { kind == .work }
        func isMeeting(_ kind: EnergyActivity.Kind) -> Bool { kind == .meeting }
        func isCommute(_ kind: EnergyActivity.Kind) -> Bool { kind == .commute }
        func isTask(_ kind: EnergyActivity.Kind) -> Bool { if case .task = kind { true } else { false } }
        func isWorkout(_ kind: EnergyActivity.Kind) -> Bool { if case .workout = kind { true } else { false } }
        func isWalk(_ kind: EnergyActivity.Kind) -> Bool { kind == .walk }

        let tasks = Dictionary(grouping: ledger.entries.compactMap { entry -> (String, Double)? in
            guard case .activity(let activity) = entry.cause, isTask(activity.kind) else { return nil }
            return (activityNames[activity] ?? "done steps", entry.percent)
        }, by: \.0).mapValues { $0.reduce(0) { $0 + $1.1 } }
        let taskText = tasks.sorted { $0.key < $1.key }.map { "\($0.key) \(percent($0.value).replacingOccurrences(of: "-", with: ""))" }.joined(separator: ", ")
        let workouts = total(isWorkout)
        let rows: [(Double, String)] = [
            (amount(.grogginess), "groggy after waking"),
            (amount(.awake), "awake \(clock(hours))"),
            (total(isWork), "work \(clock(duration(isWork) / 3600)) outside meetings"),
            (total(isMeeting), "meetings \(Int(duration(isMeeting) / 60)) min"),
            (total(isCommute), "commute"),
            (tasks.values.reduce(0, +), "tasks: \(taskText)"),
            (workouts, workouts < 0 ? "workout" : "workout (recharge)"),
            (total(isWalk), "walk (recharge)"),
            (amount(.breakRecharge), "breaks between meetings or steps (recharge)"),
            (amount(.timeOfDay), "time of day (peak \(Int(peakHour)):00, dip around 14:00)"),
        ]
        return rows.filter { abs($0.0) >= 0.05 }.map { "  \(signed($0.0).padding(toLength: 6, withPad: " ", startingAt: 0)) \($0.1)" }
    }

    private func amount(_ cause: EnergyLedger.Cause) -> Double {
        ledger.entries.first { $0.cause == cause }?.percent ?? 0
    }

    private func cost(ofTask name: String) -> Double {
        ledger.entries.reduce(0) { sum, entry in
            if case .activity(let activity) = entry.cause, activityNames[activity] == name { sum + entry.percent } else { sum }
        }
    }

    private func clock(_ hours: Double) -> String {
        "\(Int(hours))h\(String(format: "%02d", Int((hours.truncatingRemainder(dividingBy: 1) * 60).rounded())))"
    }

    private func percent(_ value: Double?) -> String {
        value.map { signed($0, digits: 0, plus: false) } ?? "–"
    }

    private func signed(_ value: Double, digits: Int = 1, plus: Bool = true) -> String {
        String(format: "%\(plus ? "+" : "").\(digits)f%%", value)
    }
}
