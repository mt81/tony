import Foundation
import MemberwiseInit

/// What the user decided about today and the next days, kept so a day changes only through them or the calendar.
/// Today is kept whole; a later day keeps only what the user did to it, and is planned again around that every time.
@MemberwiseInit(.public)
public struct SavedPlan: Codable, Sendable, Hashable {
    /// What the user did to a later day.
    @MemberwiseInit(.public)
    public struct LaterDay: Codable, Sendable, Hashable {
        /// The start of the day it is about.
        public var day: Date
        /// When the user last changed it: a task done since leaves its pins.
        public var changedAt: Date
        /// The steps the user put on this day, where they put them.
        public var pinned: [DayPlan.Item] = []
        /// Not that day: these go to their next good day.
        public var refused: [UUID] = []
        /// Tasks the user moved from this day to another.
        public var movedOff: [UUID] = []
    }

    /// The start of the day it is about.
    public var day: Date
    public var madeAt: Date
    /// Today's steps where they stand: as first planned, then moved, added, or placed again after a clash or Later.
    public var pinned: [DayPlan.Item]
    /// Tasks the user added to today.
    public var added: [UUID] = []
    public var mode: DayMode? = nil
    /// The steps whose rest question the user closed.
    public var dismissedRests: [UUID] = []
    /// Tasks that did not fit today's energy when today was first planned.
    public var movedForEnergy: [UUID] = []
    /// What the user did to the days after `day`.
    public var laterDays: [LaterDay] = []
}

extension SavedPlan {
    private enum CodingKeys: String, CodingKey {
        case day, madeAt, pinned, added, mode, dismissedRests, movedForEnergy, laterDays
    }

    /// Plans saved before a field existed read with its default.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            day: try container.decode(Date.self, forKey: .day),
            madeAt: try container.decode(Date.self, forKey: .madeAt),
            pinned: try container.decode([DayPlan.Item].self, forKey: .pinned),
            added: try container.decodeIfPresent([UUID].self, forKey: .added) ?? [],
            mode: try container.decodeIfPresent(DayMode.self, forKey: .mode),
            dismissedRests: try container.decodeIfPresent([UUID].self, forKey: .dismissedRests) ?? [],
            movedForEnergy: try container.decodeIfPresent([UUID].self, forKey: .movedForEnergy) ?? [],
            laterDays: try container.decodeIfPresent([LaterDay].self, forKey: .laterDays) ?? []
        )
    }

    /// Puts the steps of a task, moved by the user, on the day they now start, and takes them off the day they were on.
    /// Moved to a later day, the task leaves the days in between too.
    mutating func move(_ steps: [DayPlan.Item], from source: Date, now: Date, calendar: Calendar) {
        guard let first = steps.first else { return }
        let taskID = first.taskID
        let stepIDs = Set(steps.map(\.stepID))
        let target = first.interval.start
        let isSameDay = calendar.isDate(source, inSameDayAs: target)
        if calendar.isDate(source, inSameDayAs: day) {
            pinned.removeAll { stepIDs.contains($0.stepID) }
            if !isSameDay {
                added.removeAll { $0 == taskID }
            }
        } else {
            editLaterDay(source, at: now, calendar: calendar) { later in
                later.pinned.removeAll { stepIDs.contains($0.stepID) }
                if !isSameDay {
                    later.movedOff.append(taskID)
                }
            }
        }
        var between = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: source))
        while let date = between, date < calendar.startOfDay(for: target) {
            if date > day {
                editLaterDay(date, at: now, calendar: calendar) { $0.movedOff.append(taskID) }
            }
            between = calendar.date(byAdding: .day, value: 1, to: date)
        }
        if calendar.isDate(target, inSameDayAs: day) {
            pinned += steps
        } else {
            editLaterDay(target, at: now, calendar: calendar) { later in
                later.pinned.removeAll { stepIDs.contains($0.stepID) }
                later.pinned += steps
                later.refused.removeAll { $0 == taskID }
                later.movedOff.removeAll { $0 == taskID }
            }
        }
    }

    /// What the user did to that later day, changed by `change`, as of `date`.
    mutating func editLaterDay(_ day: Date, at date: Date, calendar: Calendar, _ change: (inout LaterDay) -> Void) {
        if !laterDays.contains(where: { calendar.isDate($0.day, inSameDayAs: day) }) {
            laterDays.append(LaterDay(day: calendar.startOfDay(for: day), changedAt: date))
        }
        guard let index = laterDays.firstIndex(where: { calendar.isDate($0.day, inSameDayAs: day) }) else { return }
        change(&laterDays[index])
        laterDays[index].changedAt = date
    }
}
