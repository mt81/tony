import Foundation
import MemberwiseInit

/// What the user decided about today, kept so today changes only through them or the calendar. The later days are not
/// kept: they are planned again every time.
@MemberwiseInit(.public)
public struct SavedPlan: Codable, Sendable, Hashable {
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
}
