import Foundation
import MemberwiseInit

/// The plan of a day as it was made, kept so that it changes only through the user or the calendar.
@MemberwiseInit(.public)
public struct SavedPlan: Codable, Sendable, Hashable {
    /// The start of the day it plans.
    public var day: Date
    public var madeAt: Date
    /// That day first, then the 6 after it.
    public var week: WeekPlan
    /// The day mode the user turned on; nil when none is.
    public var mode: DayMode? = nil
    /// The plan from before the mode, which Undo restores.
    public var beforeMode: WeekPlan? = nil
}
