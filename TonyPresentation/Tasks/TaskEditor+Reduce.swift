import Foundation
import TonyCore

/// What each kind of action does to the form.
extension TaskEditor {
    public static func reduce(_ state: inout State, _ action: Action) -> [Effect] {
        switch action {
        case .sentenceChanged, .sentenceSent, .sentenceRead, .nameChanged, .iconChanged:
            reduceSentence(&state, action)
        case .repeatsChanged, .typeChanged, .targetChanged, .periodChanged, .dayToggled, .customUnitChanged, .intervalCountChanged,
            .countedFromChanged, .scheduleStartChanged, .deadlineToggled, .deadlineChanged:
            reduceSchedule(&state, action)
        case .locationChanged, .windowToggled, .weatherSwitched, .weatherToggled, .moreExpandedChanged:
            reduceRequirements(&state, action)
        case .stepNameChanged, .stepMinutesChanged, .stepAdded, .stepsMoved, .stepsDeleted, .waitMinutesChanged, .stepsSuggested:
            reduceSteps(&state, action)
        case .physicalEffortChanged, .mentalEffortChanged, .feelingChanged:
            reduceEffort(&state, action)
        }
    }

    private static func reduceSentence(_ state: inout State, _ action: Action) -> [Effect] {
        switch action {
        case .sentenceChanged(let sentence):
            // The composer grows over several lines, so return types a line break: it sends instead.
            guard sentence.contains(where: \.isNewline) else {
                state.sentence = sentence
                break
            }
            state.sentence = String(sentence.filter { !$0.isNewline })
            return reduce(&state, .sentenceSent)
        case .sentenceSent:
            guard state.stage == .composing, !state.trimmedSentence.isEmpty else { break }
            state.stage = .reading
            return [.read(sentence: state.trimmedSentence, now: state.today)]
        case .sentenceRead(let draft, let stepIDs):
            guard state.stage == .reading else { break }
            return fill(&state, with: draft, stepIDs: stepIDs)
        case .nameChanged(let name):
            // The name field grows over several lines; a name stays on one.
            state.task.name = String(name.filter { !$0.isNewline })
            return state.isNew && state.stepsAreUntouched ? [.suggestSteps(forName: state.trimmedName)] : []
        case .iconChanged(let text):
            // The field shows one emoji: what is typed after it replaces it, and clearing it keeps it.
            if let picked = text.last {
                state.task.icon = String(picked)
            }
        default:
            break
        }
        return []
    }

    private static func reduceSchedule(_ state: inout State, _ action: Action) -> [Effect] {
        switch action {
        case .repeatsChanged(let repeats):
            apply(repeats, to: &state)
        case .typeChanged(let type):
            state.setType(type)
        case .targetChanged(let target):
            state.setTarget(target)
        case .periodChanged(let period):
            state.setPeriod(period)
        case .dayToggled(let day, let isOn):
            state.toggleDay(day, isOn: isOn)
        case .customUnitChanged(let unit):
            let count = state.task.cadence?.interval.count ?? 1
            state.setInterval(Cadence.Interval(count: min(count, unit.maximumCount), unit: unit))
        case .intervalCountChanged(let count):
            guard let interval = state.task.cadence?.interval else { break }
            state.setInterval(Cadence.Interval(count: count, unit: interval.unit))
        case .countedFromChanged(let isFixed):
            state.countedFrom = isFixed ? .schedule(from: state.today) : .lastCompletion
            if let interval = state.task.cadence?.interval {
                state.setInterval(interval)
            }
        case .scheduleStartChanged(let date):
            state.countedFrom = .schedule(from: date)
            if let interval = state.task.cadence?.interval {
                state.setInterval(interval)
            }
        case .deadlineToggled(let isOn):
            state.hasDeadline = isOn
        case .deadlineChanged(let date):
            state.deadline = date
        default:
            break
        }
        return []
    }

    private static func reduceRequirements(_ state: inout State, _ action: Action) -> [Effect] {
        switch action {
        case .locationChanged(let location):
            state.task.requirements.location = location
        case .windowToggled(let window, let isOn):
            if let window {
                state.task.requirements.windows.set(window, isOn)
            } else if isOn {
                state.task.requirements.windows = []
            }
        case .weatherSwitched(let isOn):
            state.picksWeather = isOn
            if !isOn {
                state.task.requirements.neededWeather = []
            }
        case .weatherToggled(let condition, let isOn):
            state.task.requirements.neededWeather.set(condition, isOn)
        case .moreExpandedChanged(let isExpanded):
            state.isMoreExpanded = isExpanded
        default:
            break
        }
        return []
    }

    private static func reduceSteps(_ state: inout State, _ action: Action) -> [Effect] {
        switch action {
        case .stepNameChanged(let id, let name):
            state.updateStep(id) { $0.name = name }
        case .stepMinutesChanged(let id, let minutes):
            state.updateStep(id) { $0.duration = TimeInterval(minutes * 60) }
        case .stepAdded(let id):
            state.task.steps.append(.blank(id: id))
        case .stepsMoved(let source, let destination):
            state.task.steps.move(fromOffsets: source, toOffset: destination)
        case .stepsDeleted(let offsets):
            if state.task.steps.count > offsets.count {
                state.task.steps.remove(atOffsets: offsets)
            }
        case .waitMinutesChanged(let id, let minutes):
            state.updateStep(id) { $0.minimumGapToNextStep = TimeInterval(minutes * 60) }
        case .stepsSuggested(let name, let steps, let effort):
            guard state.isNew, name == state.trimmedName else { break }
            state.catalogueEffort = effort
            state.applyReadEffort()
            guard state.stepsAreUntouched else { break }
            if let steps, !steps.isEmpty {
                state.task.steps = steps
                state.suggestedSteps = steps
            } else {
                state.task.steps = state.initialSteps
                state.suggestedSteps = nil
            }
        default:
            break
        }
        return []
    }

    private static func reduceEffort(_ state: inout State, _ action: Action) -> [Effect] {
        switch action {
        case .physicalEffortChanged(let physical):
            state.effortIsTouched = true
            state.task.effort.physical = physical
        case .mentalEffortChanged(let mental):
            state.effortIsTouched = true
            state.task.effort.mental = mental
        case .feelingChanged(let feeling):
            state.effortIsTouched = true
            state.task.effort.feeling = feeling
        default:
            break
        }
        return []
    }

    private static func apply(_ repeats: Repeats, to state: inout State) {
        if state.repeats == .weekdays, repeats != .weekdays {
            state.task.requirements.weekdays = []
        }
        state.isCustom = repeats == .custom
        switch repeats {
        case .never: state.task.schedule = .once(deadline: nil)
        case .everyDay: state.setInterval(Cadence.Interval(count: 1, unit: .day))
        case .weekdays:
            state.setInterval(Cadence.Interval(count: 1, unit: .day))
            state.task.requirements.weekdays = Requirements.workweek
        case .everyWeek: state.setInterval(Cadence.Interval(count: 1, unit: .week))
        case .everyTwoWeeks: state.setInterval(Cadence.Interval(count: 2, unit: .week))
        case .everyMonth: state.setInterval(Cadence.Interval(count: 1, unit: .month))
        case .everyYear: state.setInterval(Cadence.Interval(count: 1, unit: .year))
        case .custom:
            // Custom starts from what is there; from never, it starts every 2 days.
            if state.task.cadence == nil {
                state.setInterval(Cadence.Interval(count: 2, unit: .day))
            }
        }
    }
}

extension TaskEditor.State {
    fileprivate mutating func updateStep(_ id: UUID, _ change: (inout Step) -> Void) {
        guard let index = task.steps.firstIndex(where: { $0.id == id }) else { return }
        change(&task.steps[index])
    }
}

extension Set {
    fileprivate mutating func set(_ element: Element, _ isMember: Bool) {
        if isMember {
            insert(element)
        } else {
            remove(element)
        }
    }
}
