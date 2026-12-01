import Foundation
import Testing
@testable import TonyCore

private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
    try Fixtures.november(day, hour: hour, minute: minute)
}

private func span(_ start: Date, _ end: Date) -> DateInterval {
    DateInterval(start: start, end: end)
}

private func sample(_ stage: SleepSample.Stage, _ start: Date, _ end: Date) -> SleepSample {
    SleepSample(interval: span(start, end), stage: stage)
}

// MARK: The night

struct NightCase: CustomTestStringConvertible, Sendable {
    let name: String
    let sleep: [SleepSample]
    /// Nil when there is no night ending on 7 November.
    let night: Night?

    var testDescription: String { name }
}

/// Nights ending on Saturday 7 November.
private let nightCases: [NightCase] = {
    do {
        let day = try at(7, 0)
        return [
            NightCase(
                name: "a Watch night with one awakening",
                sleep: [
                    sample(.asleep, try at(6, 23), try at(7, 3)),
                    sample(.awake, try at(7, 3), try at(7, 3, 10)),
                    sample(.asleep, try at(7, 3, 10), try at(7, 7)),
                ],
                night: Night(day: day, interval: span(try at(6, 23), try at(7, 7)), minutesAsleep: 470, awakenings: 1, source: .sleepTracker)
            ),
            NightCase(
                name: "a gap under 60 minutes is joined",
                sleep: [sample(.asleep, try at(6, 23), try at(7, 2)), sample(.asleep, try at(7, 2, 59), try at(7, 7))],
                night: Night(day: day, interval: span(try at(6, 23), try at(7, 7)), minutesAsleep: 421, awakenings: 0, source: .sleepTracker)
            ),
            NightCase(
                name: "a gap of 60 minutes splits, and the longest stretch is the night",
                sleep: [sample(.asleep, try at(6, 23, 30), try at(7, 0, 30)), sample(.asleep, try at(7, 1, 30), try at(7, 6))],
                night: Night(day: day, interval: span(try at(7, 1, 30), try at(7, 6)), minutesAsleep: 270, awakenings: 0, source: .sleepTracker)
            ),
            NightCase(
                name: "two sources asleep at the same time count once",
                sleep: [sample(.asleep, try at(6, 23), try at(7, 7)), sample(.asleep, try at(6, 23, 30), try at(7, 6, 30))],
                night: Night(day: day, interval: span(try at(6, 23), try at(7, 7)), minutesAsleep: 480, awakenings: 0, source: .sleepTracker)
            ),
            NightCase(
                name: "a nap the same day is not the night, nor its awakening",
                sleep: [
                    sample(.asleep, try at(6, 23), try at(7, 7)),
                    sample(.asleep, try at(7, 14), try at(7, 14, 20)),
                    sample(.awake, try at(7, 14, 20), try at(7, 14, 25)),
                    sample(.asleep, try at(7, 14, 25), try at(7, 15)),
                ],
                night: Night(day: day, interval: span(try at(6, 23), try at(7, 7)), minutesAsleep: 480, awakenings: 0, source: .sleepTracker)
            ),
            NightCase(
                name: "sleep that ends the next day is the next night",
                sleep: [sample(.asleep, try at(7, 23), try at(8, 7))],
                night: nil
            ),
            NightCase(
                name: "someone who sleeps during the day",
                sleep: [sample(.asleep, try at(7, 9), try at(7, 16))],
                night: Night(day: day, interval: span(try at(7, 9), try at(7, 16)), minutesAsleep: 420, awakenings: 0, source: .sleepTracker)
            ),
            NightCase(
                name: "without asleep samples, the sleep schedule's time in bed",
                sleep: [sample(.inBed, try at(6, 23, 30), try at(7, 7))],
                night: Night(day: day, interval: span(try at(6, 23, 30), try at(7, 7)), minutesAsleep: 450, awakenings: 0, source: .sleepSchedule)
            ),
            NightCase(
                name: "asleep samples win over time in bed",
                sleep: [sample(.inBed, try at(6, 22), try at(7, 8)), sample(.asleep, try at(6, 23), try at(7, 7))],
                night: Night(day: day, interval: span(try at(6, 23), try at(7, 7)), minutesAsleep: 480, awakenings: 0, source: .sleepTracker)
            ),
            NightCase(name: "no sleep in Health", sleep: [], night: nil),
        ]
    } catch {
        return []
    }
}()

@Test(arguments: nightCases)
func theNightIsTheLongestStretchOfSleepEndingThatDay(_ night: NightCase) throws {
    let configuration = try Fixtures.configuration().energy

    let found = Night.ending(on: try at(7, 12), from: HealthSamples(sleep: night.sleep), calendar: Fixtures.calendar, configuration: configuration)

    #expect(found == night.night)
}

@Test func theNightsHeartRateIsTheAverageWhileNoStepsAreCounted() throws {
    let samples = HealthSamples(
        sleep: [sample(.asleep, try at(6, 23), try at(7, 7))],
        heartRates: [
            HeartRateSample(date: try at(7, 1), beatsPerMinute: 50),
            HeartRateSample(date: try at(7, 2, 15), beatsPerMinute: 70),
            HeartRateSample(date: try at(7, 3), beatsPerMinute: 60),
            // Walking to the bathroom.
            HeartRateSample(date: try at(7, 5), beatsPerMinute: 95),
            // After the night.
            HeartRateSample(date: try at(7, 8), beatsPerMinute: 100),
        ],
        steps: [
            StepSample(interval: span(try at(7, 2), try at(7, 2, 30)), count: 0),
            StepSample(interval: span(try at(7, 4, 55), try at(7, 5, 5)), count: 20),
        ]
    )

    let night = Night.ending(on: try at(7, 12), from: samples, calendar: Fixtures.calendar, configuration: try Fixtures.configuration().energy)

    #expect(night?.averageHeartRate == 60)
}

@Test func withoutHeartRateTheNightKeepsNone() throws {
    let samples = HealthSamples(sleep: [sample(.asleep, try at(6, 23), try at(7, 7))])

    let night = try #require(Night.ending(on: try at(7, 12), from: samples, calendar: Fixtures.calendar, configuration: try Fixtures.configuration().energy))

    #expect(night.averageHeartRate == nil)
}

@Test func theNightsAwakeningsAreSpreadEvenlyForTheEnergyModel() throws {
    let night = Night(day: try at(7, 0), interval: span(try at(6, 23), try at(7, 7)), minutesAsleep: 470, awakenings: 3, source: .sleepTracker)

    #expect(night.sleepPeriod == SleepPeriod(interval: night.interval, awakenings: [try at(7, 1), try at(7, 3), try at(7, 5)]))
}

// MARK: Workouts

@Test(arguments: [
    (mets: nil, intensity: EnergyActivity.WorkoutIntensity.moderate),
    (mets: 2.9, intensity: .light),
    (mets: 3, intensity: .moderate),
    (mets: 5.9, intensity: .moderate),
    (mets: 6, intensity: .vigorous),
] as [(mets: Double?, intensity: EnergyActivity.WorkoutIntensity)])
func aWorkoutsIntensityComesFromItsAverageMETs(mets: Double?, intensity: EnergyActivity.WorkoutIntensity) throws {
    #expect(try Fixtures.configuration().energy.intensity(averageMETs: mets) == intensity)
}

@Test func aDayKeepsEachWorkoutThatStartsOnItWithItsIntensity() throws {
    let samples = HealthSamples(workouts: [
        WorkoutSample(interval: span(try at(6, 23, 30), try at(7, 0, 30)), averageMETs: 7),
        WorkoutSample(interval: span(try at(7, 7), try at(7, 8)), averageMETs: 8),
        WorkoutSample(interval: span(try at(7, 18), try at(7, 18, 30)), averageMETs: 2),
    ])

    let day = WorkoutDay.on(try at(7, 12), from: samples, calendar: Fixtures.calendar, configuration: try Fixtures.configuration().energy)

    #expect(day == WorkoutDay(day: try at(7, 0), workouts: [
        Workout(interval: span(try at(7, 7), try at(7, 8)), intensity: .vigorous),
        Workout(interval: span(try at(7, 18), try at(7, 18, 30)), intensity: .light),
    ]))
}

// MARK: Energy

@Test func aNightFromHealthTakesThePlaceOfTheRoutinesNightThatEndsTheSameDay() throws {
    let night = Night(day: try at(7, 0), interval: span(try at(7, 2), try at(7, 6)), minutesAsleep: 240, awakenings: 0, source: .sleepSchedule)

    let energy = try Fixtures.energy(nights: [night], day: 7, dayCount: 2)

    #expect(energy.sleep.map(\.interval) == [span(try at(7, 2), try at(7, 6)), span(try at(7, 23), try at(8, 7))])
}

@Test func aShortNightFromHealthLowersTheNextMorningsCharge() throws {
    let short = Night(day: try at(6, 0), interval: span(try at(6, 3), try at(6, 7)), minutesAsleep: 240, awakenings: 0, source: .sleepTracker)

    let routine = try Fixtures.energy(day: 7)
    let afterShortNight = try Fixtures.energy(nights: [short], day: 7)

    #expect(afterShortNight.morning.reservoir < routine.morning.reservoir)
}

@Test func workoutsFromHealthJoinTheDaysLoadWithTheirIntensity() throws {
    let run = Workout(interval: span(try at(7, 18), try at(7, 19)), intensity: .vigorous)

    let energy = try Fixtures.energy(workoutDays: [WorkoutDay(day: try at(7, 0), workouts: [run])], day: 7)

    #expect(energy.activities.contains(EnergyActivity(kind: .workout(.vigorous), interval: run.interval)))
}
