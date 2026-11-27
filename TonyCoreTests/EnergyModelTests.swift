import Foundation
import Testing
@testable import TonyCore

/// The charge while awake on each day of a fortnight of the same nights, from a full reservoir on 1 November.
private func dailyCharges(bedHour: Int, wakeHour: Int) throws -> [(lowest: Double, highest: Double)] {
    let configuration = try Fixtures.configuration().energy
    var routine = Routine.standard
    routine.bedtime = DateComponents(hour: bedHour, minute: 0)
    routine.wakeTime = DateComponents(hour: wakeHour, minute: 0)
    let start = try Fixtures.november(1)
    let end = try Fixtures.november(15)
    let inputs = EnergyInputs(sleep: routine.sleepPeriods(in: DateInterval(start: start, end: end), calendar: Fixtures.calendar))
    let forecast = EnergyModel.forecast(from: .rested(configuration), at: start, until: end, inputs: inputs, calendar: Fixtures.calendar, configuration: configuration)
    return (0..<14).map { day in
        let awake = (day * 1440..<(day + 1) * 1440).filter { !forecast.asleep[$0] }.map { forecast.charges[$0] }
        return (awake.min() ?? 0, awake.max() ?? 0)
    }
}

// MARK: Sleep (Hursh et al. 2004)

@Test func eightHoursANightKeepTheChargeInThePapersRange() throws {
    let days = try dailyCharges(bedHour: 23, wakeHour: 7)

    // From the second day on, once the first night has set the rhythm.
    for day in days.dropFirst() {
        #expect(day.lowest >= 85)
        #expect(day.highest <= 100)
    }
}

@Test func fourHoursANightLowerTheChargeDayAfterDay() throws {
    let rested = try dailyCharges(bedHour: 23, wakeHour: 7)
    let short = try dailyCharges(bedHour: 3, wakeHour: 7)
    let lows = short.prefix(7).map(\.lowest)

    #expect(zip(lows, lows.dropFirst()).allSatisfy { $0 > $1 })
    #expect(lows[6] < rested[6].lowest - 20)
}

@Test func awakeningsPauseTheRefill() throws {
    let configuration = try Fixtures.configuration().energy
    let night = DateInterval(start: try Fixtures.november(6, hour: 23), end: try Fixtures.november(7, hour: 7))
    let tired = EnergyState(reservoir: 2000, capacity: 2880)
    func reservoir(after sleep: SleepPeriod) -> Double {
        EnergyModel.forecast(from: tired, at: night.start, until: night.end, inputs: EnergyInputs(sleep: [sleep]), calendar: Fixtures.calendar, configuration: configuration)
            .end.reservoir
    }
    let awakenings = try [1, 3, 5].map { try Fixtures.november(7, hour: $0) }

    #expect(reservoir(after: SleepPeriod(interval: night, awakenings: awakenings)) < reservoir(after: SleepPeriod(interval: night)))
}

@Test func theRoutineSleepsFromBedtimeToWakeTime() throws {
    var routine = Routine.standard
    let day = DateInterval(start: try Fixtures.november(7), duration: 86_400)

    let evening = routine.sleepPeriods(in: day, calendar: Fixtures.calendar).map(\.interval)
    routine.bedtime = DateComponents(hour: 0, minute: 30)
    let afterMidnight = routine.sleepPeriods(in: day, calendar: Fixtures.calendar).map(\.interval)

    #expect(evening == [
        DateInterval(start: try Fixtures.november(6, hour: 23), end: try Fixtures.november(7, hour: 7)),
        DateInterval(start: try Fixtures.november(7, hour: 23), end: try Fixtures.november(8, hour: 7)),
    ])
    // The next night starts at 0:30 on the 8th, after the day.
    #expect(afterMidnight == [DateInterval(start: try Fixtures.november(7, minute: 30), end: try Fixtures.november(7, hour: 7))])
}

// MARK: Tony's drains and recharges

/// One input on an awake afternoon, and what it costs in % of a full reservoir; negative recharges.
struct DrainCase: CustomTestStringConvertible, Sendable {
    let name: String
    /// Minutes from 12:00 and lengths in minutes.
    let activities: [(kind: EnergyActivity.Kind, start: Int, minutes: Int)]
    let cost: Double

    var testDescription: String { name }
}

private let neutral = Effort(physical: .none, mental: .none, feeling: .neutral)

private let drainCases: [DrainCase] = [
    DrainCase(name: "a meeting", activities: [(.meeting, 0, 60)], cost: 8),
    DrainCase(name: "two hours of meetings in a row", activities: [(.meeting, 0, 60), (.meeting, 60, 60)], cost: 8 + 12),
    DrainCase(name: "two meetings with a break", activities: [(.meeting, 0, 60), (.meeting, 70, 60)], cost: 8 + 8 - 5),
    DrainCase(name: "two meetings far apart", activities: [(.meeting, 0, 60), (.meeting, 120, 60)], cost: 8 + 8),
    DrainCase(name: "work", activities: [(.work, 0, 60)], cost: 3),
    DrainCase(name: "a meeting during work", activities: [(.work, 0, 60), (.meeting, 0, 30)], cost: 4 + 1.5),
    DrainCase(name: "a commute", activities: [(.commute, 0, 30)], cost: 3),
    DrainCase(name: "a light task", activities: [(.task(Effort()), 0, 60)], cost: 10 + 5 * 15 / 60 + 2),
    DrainCase(name: "a task of no effort", activities: [(.task(neutral), 0, 30)], cost: 5 * 0.5 + 2),
    DrainCase(name: "a hard, tedious task", activities: [(.task(Effort(physical: .hard, mental: .none, feeling: .tedious)), 0, 60)], cost: 35 * 1.2 + 2),
    DrainCase(name: "a moderate, enjoyable task", activities: [(.task(Effort(physical: .moderate, mental: .none, feeling: .enjoyable)), 0, 60)], cost: 20 * 0.5 + 2),
    DrainCase(name: "a demanding task", activities: [(.task(Effort(physical: .none, mental: .demanding)), 0, 60)], cost: 5 + 20 * 15 / 60 + 2),
    DrainCase(name: "two steps with a break", activities: [(.task(neutral), 0, 30), (.task(neutral), 40, 30)], cost: 2 * (2.5 + 2) - 5),
    DrainCase(name: "a step that runs on its own", activities: [(.backgroundTask, 0, 60)], cost: 0),
    DrainCase(name: "a vigorous workout", activities: [(.workout(.vigorous), 0, 60)], cost: 15),
    DrainCase(name: "a light workout", activities: [(.workout(.light), 0, 60)], cost: -5),
    DrainCase(name: "a walk", activities: [(.walk, 0, 20)], cost: -7),
]

@Test(arguments: drainCases)
func eachInputDrainsOrRechargesItsShare(_ drainCase: DrainCase) throws {
    let configuration = try Fixtures.configuration().energy
    let noon = try Fixtures.november(7, hour: 12)
    let end = try Fixtures.november(7, hour: 16)
    // Low enough that a recharge is never capped by the capacity.
    let state = EnergyState(reservoir: 2000, capacity: 2880)
    func reservoir(_ activities: [EnergyActivity]) -> Double {
        EnergyModel.forecast(from: state, at: noon, until: end, inputs: EnergyInputs(activities: activities), calendar: Fixtures.calendar, configuration: configuration)
            .end.reservoir
    }
    let activities = drainCase.activities.map { kind, start, minutes in
        EnergyActivity(kind: kind, interval: DateInterval(start: noon.addingTimeInterval(Double(start) * 60), duration: Double(minutes) * 60))
    }

    let cost = (reservoir([]) - reservoir(activities)) / 28.8

    #expect(abs(cost - drainCase.cost) < 0.001)
}

@Test func aNapCountsAsSleep() throws {
    let configuration = try Fixtures.configuration().energy
    let start = try Fixtures.november(7, hour: 14)
    let end = try Fixtures.november(7, hour: 15)
    let state = EnergyState(reservoir: 2000, capacity: 2880)
    let nap = EnergyActivity(kind: .nap, interval: DateInterval(start: start, duration: 20 * 60))

    let napping = EnergyModel.forecast(from: state, at: start, until: end, inputs: EnergyInputs(activities: [nap]), calendar: Fixtures.calendar, configuration: configuration)
    let awake = EnergyModel.forecast(from: state, at: start, until: end, inputs: EnergyInputs(), calendar: Fixtures.calendar, configuration: configuration)

    #expect(napping.end.reservoir > awake.end.reservoir)
    #expect(napping.asleep.filter { $0 }.count == 20)
}

// MARK: Speed

@Test func lowChargeSlowsATask() {
    #expect(EnergyModel.duration(of: 30 * 60, atCharge: 80) == 37.5 * 60)
    #expect(EnergyModel.duration(of: 30 * 60, atCharge: 100) == 30 * 60)
    #expect(EnergyModel.duration(of: 30 * 60, atCharge: 104) == 30 * 60)
}

@Test func theShippedConfigurationReads() throws {
    let configuration = try Fixtures.configuration()

    #expect(configuration.energy.safte.capacity == 2880)
    #expect(configuration.energy.floor == 20)
}
