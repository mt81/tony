import Foundation

enum Scheduler {}

extension Scheduler {
    /// Whether the block meets the requirements and is free.
    static func fits(_ requirements: Requirements, in block: DayContext.Block, conditions: DayConditions) -> Bool {
        if let location = requirements.location, location != block.location {
            return false
        }
        let allowedWindows: Set<Window> = requirements.windows.isEmpty ? [.morning, .workday, .evening] : requirements.windows
        if !allowedWindows.contains(block.window) {
            return false
        }
        if let weather = conditions.weather, !requirements.neededWeather.isEmpty, !requirements.neededWeather.contains(weather) {
            return false
        }
        return block.availability == .free
    }

    /// The tasks with a deadline first, then the rest, each by score.
    static func inOrder(_ tasks: [TonyTask], input: SchedulerInput, history: TaskHistory) -> [TonyTask] {
        let scored = tasks
            .map { (task: $0, score: score($0, input: input, history: history)) }
            .sorted { ($0.score, $1.task.rank, $0.task.id.uuidString) > ($1.score, $0.task.rank, $1.task.id.uuidString) }
            .map(\.task)
        return scored.filter { $0.mustHappenBy != nil } + scored.filter { $0.mustHappenBy == nil }
    }

    static func score(_ task: TonyTask, input: SchedulerInput, history: TaskHistory) -> Double {
        let rankScore = 1 / Double(1 + max(task.rank, 0))
        let neglect = min(task.neglect(history: history, on: input.now, calendar: input.calendar), input.configuration.maximumNeglect)
        return input.configuration.rankWeight * rankScore + input.configuration.neglectWeight * neglect
    }
}

extension Requirements {
    /// A step narrows its task's requirements: its own location, windows and weather win.
    func merged(with step: Requirements) -> Requirements {
        Requirements(
            location: step.location ?? location,
            windows: step.windows.isEmpty ? windows : step.windows,
            weekdays: weekdays,
            neededWeather: step.neededWeather.isEmpty ? neededWeather : step.neededWeather
        )
    }
}
