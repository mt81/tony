import Foundation
import Testing
@testable import TonyCore

// Days are days of November 2026; a setup starts on Saturday 7 at 8:00.

private func asleep(_ start: Date, _ end: Date) -> SleepSample {
    SleepSample(interval: DateInterval(start: start, end: end), stage: .asleep)
}

/// A night kept from Health that ends on the 7th at 6:00.
private func keptNight() throws -> Night {
    Night(
        day: try Fixtures.november(7),
        interval: DateInterval(start: try Fixtures.november(7, hour: 2), end: try Fixtures.november(7, hour: 6)),
        minutesAsleep: 240,
        awakenings: 0,
        source: .sleepTracker
    )
}

private func keptWorkouts() throws -> WorkoutDay {
    WorkoutDay(
        day: try Fixtures.november(6),
        workouts: [Workout(interval: DateInterval(start: try Fixtures.november(6, hour: 18), duration: 3600), intensity: .vigorous)]
    )
}

/// Whether today's forecast has the user asleep at that hour of 7 November.
private func isAsleep(atHour hour: Int, in setup: Setup) async throws -> Bool {
    let forecast = try #require(try await setup.current().forecast)
    return forecast.asleep[hour * 60]
}

@Test func lastNightFromHealthSetsThisMorningsCharge() async throws {
    // Sheet row 169
    let samples = HealthSamples(sleep: [asleep(try Fixtures.november(7, hour: 2), try Fixtures.november(7, hour: 6))])
    let setup = try Setup(health: FakeHealthSource(samples: samples))

    await setup.coordinator.start()

    #expect(try await isAsleep(atHour: 1, in: setup) == false)
    #expect(try await isAsleep(atHour: 3, in: setup))
}

@Test func withoutHealthDataTheRoutinesNightsAreUsed() async throws {
    // Sheet row 170
    let setup = try Setup()

    await setup.coordinator.start()

    #expect(try await isAsleep(atHour: 1, in: setup))
    #expect(await setup.repository.storedNights.isEmpty)
}

@Test func whenHealthCannotBeReadTheNightsKeptBeforeAreUsed() async throws {
    // Sheet row 171
    let setup = try Setup(health: FakeHealthSource(fails: true))
    let kept = try keptNight()
    await setup.repository.setNights([kept])

    await setup.coordinator.start()

    #expect(try await isAsleep(atHour: 1, in: setup) == false)
    #expect(try await isAsleep(atHour: 3, in: setup))
    #expect(await setup.repository.storedNights == [kept])
}

@Test func whenHealthIsUnavailableTheNightsAndWorkoutsKeptBeforeStay() async throws {
    // Sheet row 172
    let setup = try Setup(health: FakeHealthSource(isAvailable: false))
    let night = try keptNight()
    let workouts = try keptWorkouts()
    await setup.repository.setNights([night])
    await setup.repository.setWorkoutDays([workouts])

    await setup.coordinator.start()

    #expect(await setup.repository.storedNights == [night])
    #expect(await setup.repository.storedWorkoutDays == [workouts])
}

@Test func aHealthReadWithNoSleepOrWorkoutsForADayReplacesThatDaysKeptNightAndWorkouts() async throws {
    // Sheet row 173
    let setup = try Setup(health: FakeHealthSource())
    let workouts = try keptWorkouts()
    await setup.repository.setNights([try keptNight()])
    await setup.repository.setWorkoutDays([workouts])

    await setup.coordinator.start()

    #expect(await setup.repository.storedNights.isEmpty)
    #expect(await setup.repository.storedWorkoutDays.first { $0.day == workouts.day }?.workouts == [])
    #expect(try await isAsleep(atHour: 1, in: setup))
}
