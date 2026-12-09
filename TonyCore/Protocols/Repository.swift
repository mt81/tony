import Foundation

/// Where tasks, scheduled tasks, the task log, the routine and preferences are kept. The app provides the SwiftData store; tests use fakes.
public protocol Repository: Sendable {
    /// Every task, in rank order.
    func tasks() async throws -> [TonyTask]
    /// Updates the task with the same id and keeps its rank, or adds it at the end of the list.
    func save(_ task: TonyTask) async throws
    /// Deletes the task; its log entries stay.
    func deleteTask(id: UUID) async throws
    /// Puts the given tasks in this order, within the ranks they already hold. Other tasks do not move.
    func reorderTasks(_ orderedIDs: [UUID]) async throws

    /// The first undone task of each scheduled set; each links to the rest of its set.
    func schedulerTasks() async throws -> [SchedulerTask]
    /// Replaces the scheduler list.
    func save(_ schedulerTasks: [SchedulerTask]) async throws

    /// Every done task, oldest completion first.
    func taskLog() async throws -> [SchedulerTask]
    /// Adds a done task to the log.
    func complete(_ task: SchedulerTask) async throws
    /// Takes a task off the log.
    func undo(_ task: SchedulerTask) async throws

    func routine() async throws -> Routine?
    func save(_ routine: Routine) async throws

    func preferences() async throws -> [Preference]
    /// Replaces the preference with the same key, or adds it.
    func save(_ preference: Preference) async throws

    /// The day mode of each day that has one, by the start of the day.
    func dayModes() async throws -> [Date: DayMode]
    /// Sets the mode of the day; nil takes it off.
    func save(_ mode: DayMode?, on day: Date) async throws

    /// Every night kept from Health, oldest first.
    func nights() async throws -> [Night]
    /// Replaces the night of the same day, or adds it.
    func save(_ night: Night) async throws
    /// Removes the night of the day, if any.
    func deleteNight(on day: Date) async throws

    /// Every day of workouts kept from Health, oldest first.
    func workoutDays() async throws -> [WorkoutDay]
    /// Replaces the workouts of the same day, or adds them.
    func save(_ workoutDay: WorkoutDay) async throws
}
