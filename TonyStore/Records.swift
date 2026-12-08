import Foundation
import SwiftData

// Each record keeps its domain value as JSON, plus the few columns the store sorts or looks up by.

@Model
final class TaskRecord {
    @Attribute(.unique) var id: UUID
    var rank: Int
    var json: Data

    init(id: UUID, rank: Int, json: Data) {
        self.id = id
        self.rank = rank
        self.json = json
    }
}

/// The scheduler list, whole: the first undone task of each set, each linking to the rest.
@Model
final class SchedulerListRecord {
    var json: Data

    init(json: Data) {
        self.json = json
    }
}

@Model
final class TaskLogRecord {
    @Attribute(.unique) var id: UUID
    var completedAt: Date
    var json: Data

    init(id: UUID, completedAt: Date, json: Data) {
        self.id = id
        self.completedAt = completedAt
        self.json = json
    }
}

@Model
final class RoutineRecord {
    var json: Data

    init(json: Data) {
        self.json = json
    }
}

@Model
final class DayModeRecord {
    @Attribute(.unique) var day: Date
    var mode: String

    init(day: Date, mode: String) {
        self.day = day
        self.mode = mode
    }
}

@Model
final class PreferenceRecord {
    @Attribute(.unique) var key: String
    var json: Data

    init(key: String, json: Data) {
        self.key = key
        self.json = json
    }
}

@Model
final class NightRecord {
    @Attribute(.unique) var day: Date
    var json: Data

    init(day: Date, json: Data) {
        self.day = day
        self.json = json
    }
}

@Model
final class WorkoutDayRecord {
    @Attribute(.unique) var day: Date
    var json: Data

    init(day: Date, json: Data) {
        self.day = day
        self.json = json
    }
}
