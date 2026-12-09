import Foundation

/// The schedule as it stands, with everything a screen needs to show it.
public struct PlannedDay: Sendable, Hashable {
    public var plannedAt: Date
    public var context: DayContext
    public var routine: Routine
    /// Each scheduled day's context, today first.
    public var contexts: [DayContext] = []
    /// Today's tasks, done ones included.
    public var plan: DayPlan
    /// Today and the next 6 days, done tasks included.
    public var week: WeekPlan
    /// Every day from the earliest undone task's to the last one's, today included, done tasks too. It starts before today when a task was missed.
    public var days: [WeekPlan.Day]
    public var tasks: [TonyTask]
    /// The undone scheduler tasks, by time.
    public var scheduled: [SchedulerTask]
    /// The done scheduler tasks.
    public var log: [SchedulerTask]
    /// The busy events of the scheduled days, for the agenda.
    public var events: [CalendarEvent]
    /// Today's day mode; nil when none is on.
    public var mode: DayMode? = nil
    /// Today's charge minute by minute, with today's plan.
    public var forecast: EnergyForecast? = nil
}
