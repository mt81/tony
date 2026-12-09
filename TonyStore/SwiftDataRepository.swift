import Foundation
import SwiftData
import TonyCore
import TonyLog

@ModelActor
public actor SwiftDataRepository: Repository {
    /// The store shared by the app and the widget extension.
    public static func appGroup() throws -> SwiftDataRepository {
        let configuration = ModelConfiguration(groupContainer: .identifier(TonyCore.appGroupIdentifier))
        return SwiftDataRepository(modelContainer: try container(configuration))
    }

    /// A store in memory holding these tasks, in this order.
    public static func inMemory(holding tasks: [TonyTask] = []) throws -> SwiftDataRepository {
        let modelContainer = try container(ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(modelContainer)
        for (rank, task) in tasks.enumerated() {
            context.insert(TaskRecord(id: task.id, rank: rank, json: try JSONEncoder().encode(task)))
        }
        try context.save()
        return SwiftDataRepository(modelContainer: modelContainer)
    }

    static func container(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(
            for: TaskRecord.self, SchedulerListRecord.self, TaskLogRecord.self, RoutineRecord.self, PreferenceRecord.self,
            DayModeRecord.self, NightRecord.self, WorkoutDayRecord.self,
            configurations: configuration
        )
    }

    // MARK: Tasks

    public func tasks() throws -> [TonyTask] {
        try taskRecords().map { record in
            var task = try JSONDecoder().decode(TonyTask.self, from: record.json)
            task.rank = record.rank
            return task
        }
    }

    public func save(_ task: TonyTask) throws {
        let records = try taskRecords()
        let json = try JSONEncoder().encode(task)
        if let record = records.first(where: { $0.id == task.id }) {
            record.json = json
        } else {
            let lastRank = records.last?.rank ?? -1
            modelContext.insert(TaskRecord(id: task.id, rank: lastRank + 1, json: json))
        }
        try modelContext.save()
    }

    public func deleteTask(id: UUID) throws {
        for record in try taskRecords() where record.id == id {
            modelContext.delete(record)
        }
        try modelContext.save()
    }

    public func reorderTasks(_ orderedIDs: [UUID]) throws {
        let records = try taskRecords().filter { orderedIDs.contains($0.id) }
        let ranks = records.map(\.rank)
        let reordered = orderedIDs.compactMap { id in records.first { $0.id == id } }
        for (record, rank) in zip(reordered, ranks) {
            record.rank = rank
        }
        try modelContext.save()
    }

    // MARK: Scheduler list and task log

    /// A list saved in a format this build can't read is dropped, so the scheduler starts a fresh one from the tasks.
    public func schedulerTasks() throws -> [SchedulerTask] {
        guard let record = try modelContext.fetch(FetchDescriptor<SchedulerListRecord>()).first else { return [] }
        do {
            return try JSONDecoder().decode([SchedulerTask].self, from: record.json)
        } catch is DecodingError {
            Logger.shared.log(.error, [.plan], "scheduler list dropped: it can't be read in this format")
            modelContext.delete(record)
            try modelContext.save()
            return []
        }
    }

    public func save(_ schedulerTasks: [SchedulerTask]) throws {
        let json = try JSONEncoder().encode(schedulerTasks)
        if let record = try modelContext.fetch(FetchDescriptor<SchedulerListRecord>()).first {
            record.json = json
        } else {
            modelContext.insert(SchedulerListRecord(json: json))
        }
        try modelContext.save()
    }

    public func taskLog() throws -> [SchedulerTask] {
        try modelContext.fetch(FetchDescriptor<TaskLogRecord>(sortBy: [SortDescriptor(\.completedAt)]))
            .map { try JSONDecoder().decode(SchedulerTask.self, from: $0.json) }
    }

    public func complete(_ task: SchedulerTask) throws {
        let json = try JSONEncoder().encode(task)
        let id = task.id
        let completedAt = task.completedAt ?? task.scheduledAt
        if let record = try modelContext.fetch(FetchDescriptor<TaskLogRecord>(predicate: #Predicate { $0.id == id })).first {
            record.completedAt = completedAt
            record.json = json
        } else {
            modelContext.insert(TaskLogRecord(id: id, completedAt: completedAt, json: json))
        }
        try modelContext.save()
    }

    public func undo(_ task: SchedulerTask) throws {
        let id = task.id
        try modelContext.delete(model: TaskLogRecord.self, where: #Predicate { $0.id == id })
        try modelContext.save()
    }

    // MARK: Routine

    public func routine() throws -> Routine? {
        try modelContext.fetch(FetchDescriptor<RoutineRecord>()).first
            .map { try JSONDecoder().decode(Routine.self, from: $0.json) }
    }

    public func save(_ routine: Routine) throws {
        let json = try JSONEncoder().encode(routine)
        if let record = try modelContext.fetch(FetchDescriptor<RoutineRecord>()).first {
            record.json = json
        } else {
            modelContext.insert(RoutineRecord(json: json))
        }
        try modelContext.save()
    }

    // MARK: Preferences

    public func preferences() throws -> [Preference] {
        try modelContext.fetch(FetchDescriptor<PreferenceRecord>(sortBy: [SortDescriptor(\.key)]))
            .map { try JSONDecoder().decode(Preference.self, from: $0.json) }
    }

    public func save(_ preference: Preference) throws {
        let json = try JSONEncoder().encode(preference)
        let records = try modelContext.fetch(FetchDescriptor<PreferenceRecord>())
        if let record = records.first(where: { $0.key == preference.key }) {
            record.json = json
        } else {
            modelContext.insert(PreferenceRecord(key: preference.key, json: json))
        }
        try modelContext.save()
    }

    // MARK: Day modes

    public func dayModes() throws -> [Date: DayMode] {
        let records = try modelContext.fetch(FetchDescriptor<DayModeRecord>())
        return Dictionary(records.compactMap { record in DayMode(rawValue: record.mode).map { (record.day, $0) } }) { first, _ in first }
    }

    public func save(_ mode: DayMode?, on day: Date) throws {
        let record = try modelContext.fetch(FetchDescriptor<DayModeRecord>(predicate: #Predicate { $0.day == day })).first
        switch (mode, record) {
        case (nil, let record?):
            modelContext.delete(record)
        case (let mode?, let record?):
            record.mode = mode.rawValue
        case (let mode?, nil):
            modelContext.insert(DayModeRecord(day: day, mode: mode.rawValue))
        case (nil, nil):
            return
        }
        try modelContext.save()
    }

    // MARK: Health

    public func nights() throws -> [Night] {
        try modelContext.fetch(FetchDescriptor<NightRecord>(sortBy: [SortDescriptor(\.day)]))
            .map { try JSONDecoder().decode(Night.self, from: $0.json) }
    }

    public func save(_ night: Night) throws {
        let json = try JSONEncoder().encode(night)
        let day = night.day
        if let record = try modelContext.fetch(FetchDescriptor<NightRecord>(predicate: #Predicate { $0.day == day })).first {
            record.json = json
        } else {
            modelContext.insert(NightRecord(day: day, json: json))
        }
        try modelContext.save()
    }

    public func deleteNight(on day: Date) throws {
        try modelContext.delete(model: NightRecord.self, where: #Predicate { $0.day == day })
        try modelContext.save()
    }

    public func workoutDays() throws -> [WorkoutDay] {
        try modelContext.fetch(FetchDescriptor<WorkoutDayRecord>(sortBy: [SortDescriptor(\.day)]))
            .map { try JSONDecoder().decode(WorkoutDay.self, from: $0.json) }
    }

    public func save(_ workoutDay: WorkoutDay) throws {
        let json = try JSONEncoder().encode(workoutDay)
        let day = workoutDay.day
        if let record = try modelContext.fetch(FetchDescriptor<WorkoutDayRecord>(predicate: #Predicate { $0.day == day })).first {
            record.json = json
        } else {
            modelContext.insert(WorkoutDayRecord(day: day, json: json))
        }
        try modelContext.save()
    }

    // MARK: Records

    private func taskRecords() throws -> [TaskRecord] {
        try modelContext.fetch(FetchDescriptor<TaskRecord>(sortBy: [SortDescriptor(\.rank)]))
    }
}
