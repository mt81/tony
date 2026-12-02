import Foundation
import MemberwiseInit

/// A notification the plan calls for, before it is worded.
@MemberwiseInit(.public)
public struct PlannedNotification: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        case morningSummary
        case step(taskID: UUID, stepID: UUID)
    }

    /// Stable for the same plan, so scheduling again replaces a notification instead of duplicating it.
    public var id: String
    public var date: Date
    public var kind: Kind
}

extension PlannedNotification {
    /// The morning summaries and the steps still to start, of today and tomorrow, as of the time the plan was made.
    public static func schedule(for planned: PlannedDay, calendar: Calendar) -> [PlannedNotification] {
        let today = calendar.startOfDay(for: planned.plannedAt)
        let stepsDoneToday = Set(
            planned.completions
                .filter { $0.outcome == .done && calendar.startOfDay(for: $0.date) == today }
                .compactMap(\.stepID)
        )
        let waitsForYesterday = !planned.unchecked.isEmpty
        return (0..<2).flatMap { offset in
            let day = calendar.date(byAdding: .day, value: offset, to: today) ?? today
            let key = Int(day.timeIntervalSince1970)
            let interval = calendar.dateInterval(of: .day, for: day) ?? DateInterval(start: day, duration: 86_400)
            let morningSummary = PlannedNotification(
                id: "morning-\(key)",
                date: DayContext.time(planned.routine.wakeTime, on: interval, calendar: calendar),
                kind: .morningSummary
            )
            // While yesterday's tasks wait for an answer, the week is only a draft.
            let items = waitsForYesterday || !planned.week.days.indices.contains(offset) ? [] : planned.week.days[offset].plan.items
            let steps = items
                .filter { offset > 0 || !stepsDoneToday.contains($0.stepID) }
                .map { PlannedNotification(id: "step-\($0.stepID)-\(key)", date: $0.interval.start, kind: .step(taskID: $0.taskID, stepID: $0.stepID)) }
            return ([morningSummary] + steps).filter { $0.date > planned.plannedAt }
        }
    }
}
