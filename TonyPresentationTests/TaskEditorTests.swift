import Foundation
import Testing
import TonyCore
import TonyUIModels
@testable import TonyPresentation

private func newEditor() throws -> TaskEditor.State {
    .newTask(id: try Sample.identifier(1), stepID: try Sample.identifier(2), now: try Sample.november(10))
}

/// A new task past the composer, on the form.
private func reviewing() throws -> TaskEditor.State {
    var state = try newEditor()
    _ = TaskEditor.reduce(&state, .sentenceChanged("Laundry"))
    _ = TaskEditor.reduce(&state, .sentenceSent)
    _ = TaskEditor.reduce(&state, .sentenceRead(TaskDraft(name: "Laundry", cadence: .every(1, .week)), stepIDs: []))
    return state
}

private let suggested = [
    Subtask(id: UUID(), name: "Load", duration: 600, minimumGapToNextStep: 2700),
    Subtask(id: UUID(), name: "Fold", duration: 900)
]

// MARK: Composer

@Test func aNewTaskStartsOnTheComposerAndAnExistingOneOnTheForm() throws {
    let existing = TaskEditor.State(task: try Sample.task(3, "Vacuum"), isNew: false, today: try Sample.november(10))

    #expect(try newEditor().stage == .composing)
    #expect(existing.stage == .reviewing)
}

@Test func sendingTheSentenceReadsIt() throws {
    var state = try newEditor()
    _ = TaskEditor.reduce(&state, .sentenceChanged("  Water the plants every 5 days "))

    let effects = TaskEditor.reduce(&state, .sentenceSent)

    #expect(state.stage == .reading)
    #expect(effects == [.read(sentence: "Water the plants every 5 days", now: try Sample.november(10))])
    #expect(TaskEditor.reduce(&state, .sentenceSent).isEmpty)
}

@Test func anEmptySentenceIsNotSent() throws {
    var state = try newEditor()
    _ = TaskEditor.reduce(&state, .sentenceChanged("   "))

    #expect(TaskEditor.reduce(&state, .sentenceSent).isEmpty)
    #expect(state.stage == .composing)
}

@Test func returnInTheComposerSends() throws {
    var state = try newEditor()

    let effects = TaskEditor.reduce(&state, .sentenceChanged("Vacuum\n"))

    #expect(state.sentence == "Vacuum")
    #expect(effects == [.read(sentence: "Vacuum", now: try Sample.november(10))])
}

@Test func whatWasReadFillsTheForm() throws {
    var state = try newEditor()
    _ = TaskEditor.reduce(&state, .sentenceChanged("Water the plants every 5 days at home in the morning"))
    _ = TaskEditor.reduce(&state, .sentenceSent)
    let deadline = try Sample.november(20)
    let draft = TaskDraft(
        name: "Water the plants",
        icon: "🪴",
        cadence: .every(5, .day),
        requirements: Requirements(location: .home, windows: [.morning]),
        deadline: deadline
    )

    let effects = TaskEditor.reduce(&state, .sentenceRead(draft, stepIDs: []))

    #expect(state.stage == .reviewing)
    #expect(state.task.name == "Water the plants")
    #expect(state.task.icon == "🪴")
    #expect(state.task.cadence == .every(5, .day))
    #expect(state.task.requirements == Requirements(location: .home, windows: [.morning]))
    #expect(state.deadlineKind == .anytimeBefore && state.deadline == deadline)
    #expect(effects == [.suggestSteps(forName: "Water the plants")])
}

@Test func subTasksReadInTheSentenceStandWithoutTheCatalogue() throws {
    var state = try newEditor()
    _ = TaskEditor.reduce(&state, .sentenceChanged("Laundry: wash, then fold"))
    _ = TaskEditor.reduce(&state, .sentenceSent)
    let subtasks = [
        StepTemplate(name: "Wash", duration: 600),
        StepTemplate(name: "Fold", duration: 900)
    ]
    let ids = [try Sample.identifier(5), try Sample.identifier(6)]

    let effects = TaskEditor.reduce(&state, .sentenceRead(TaskDraft(name: "Laundry", cadence: nil, subtasks: subtasks), stepIDs: ids))

    #expect(effects.isEmpty)
    #expect(state.task.steps == [subtasks[0].step(id: ids[0]), subtasks[1].step(id: ids[1])])
}

@Test func aTaskCannotBeSavedFromTheComposer() throws {
    var state = try newEditor()
    _ = TaskEditor.reduce(&state, .nameChanged("Plants"))

    #expect(!state.isValid)
}

// MARK: Steps

@Test func typingANewTaskNameAsksForSteps() throws {
    var state = try reviewing()

    let effects = TaskEditor.reduce(&state, .nameChanged("  Laundry "))

    #expect(state.task.name == "  Laundry ")
    #expect(effects == [.suggestSteps(forName: "Laundry")])
}

@Test func suggestedStepsReplaceUntouchedStepsForTheCurrentName() throws {
    var state = try reviewing()
    _ = TaskEditor.reduce(&state, .nameChanged("Laundry"))

    _ = TaskEditor.reduce(&state, .stepsSuggested(forName: "Laundry", steps: suggested))

    #expect(state.task.steps == suggested)
    #expect(state.suggestedSteps == suggested)
}

@Test func anAnswerForAnOldNameIsIgnored() throws {
    var state = try reviewing()
    _ = TaskEditor.reduce(&state, .nameChanged("Laundry day"))

    _ = TaskEditor.reduce(&state, .stepsSuggested(forName: "Laundry", steps: suggested))

    #expect(state.task.steps == state.initialSteps)
}

@Test func editedStepsAreNeverReplaced() throws {
    var state = try reviewing()
    _ = TaskEditor.reduce(&state, .nameChanged("Laundry"))
    _ = TaskEditor.reduce(&state, .stepsSuggested(forName: "Laundry", steps: suggested))
    _ = TaskEditor.reduce(&state, .stepMinutesChanged(id: suggested[0].id, minutes: 20))

    let effects = TaskEditor.reduce(&state, .nameChanged("Laundry and ironing"))
    _ = TaskEditor.reduce(&state, .stepsSuggested(forName: "Laundry and ironing", steps: nil))

    #expect(effects.isEmpty)
    #expect(state.task.steps.first?.duration == 1200)
}

@Test func anUnknownNameRestoresTheInitialSteps() throws {
    var state = try reviewing()
    _ = TaskEditor.reduce(&state, .nameChanged("Laundry"))
    _ = TaskEditor.reduce(&state, .stepsSuggested(forName: "Laundry", steps: suggested))
    _ = TaskEditor.reduce(&state, .nameChanged("Passport"))

    _ = TaskEditor.reduce(&state, .stepsSuggested(forName: "Passport", steps: nil))

    #expect(state.task.steps == state.initialSteps)
}

@Test func anExistingTaskNeverAsksForSteps() throws {
    var state = TaskEditor.State(task: try Sample.task(3, "Vacuum"), isNew: false, today: try Sample.november(10))

    #expect(TaskEditor.reduce(&state, .nameChanged("Laundry")).isEmpty)
}

@Test func theLastStepCannotBeDeleted() throws {
    var state = try reviewing()

    _ = TaskEditor.reduce(&state, .stepsDeleted([0]))
    #expect(state.task.steps.count == 1)

    _ = TaskEditor.reduce(&state, .stepAdded(id: try Sample.identifier(9)))
    _ = TaskEditor.reduce(&state, .stepsDeleted([0]))
    #expect(state.task.steps.map(\.id) == [try Sample.identifier(9)])
}

// MARK: Waits

/// A laundry form: Load, then a wait of 45 minutes, then Fold.
private func laundryWithAWait() throws -> TaskEditor.State {
    var state = try reviewing()
    _ = TaskEditor.reduce(&state, .stepAdded(id: try Sample.identifier(9)))
    _ = TaskEditor.reduce(&state, .waitMinutesChanged(id: try Sample.identifier(2), minutes: 45))
    return state
}

@Test func aWaitTakesTheDurationPickedAfterItsSubTask() throws {
    let state = try laundryWithAWait()

    #expect(state.task.steps.map(\.id) == [try Sample.identifier(2), try Sample.identifier(9)])
    #expect(state.task.steps.map(\.minimumGapToNextStep) == [45 * 60, 0])
}

@Test func noWaitRemovesItAndKeepsTheSubTasks() throws {
    var state = try laundryWithAWait()

    _ = TaskEditor.reduce(&state, .waitMinutesChanged(id: try Sample.identifier(2), minutes: 0))

    #expect(state.task.steps.map(\.id) == [try Sample.identifier(2), try Sample.identifier(9)])
    #expect(state.task.steps.map(\.minimumGapToNextStep) == [0, 0])
}

@Test func aSubTaskMovesWithItsWait() throws {
    var state = try laundryWithAWait()

    _ = TaskEditor.reduce(&state, .stepsMoved(from: [0], to: 2))

    #expect(state.task.steps.map(\.id) == [try Sample.identifier(9), try Sample.identifier(2)])
    #expect(state.task.steps.map(\.minimumGapToNextStep) == [0, 45 * 60])
}

@Test func aWaitThatEndsUpLastIsDroppedOnSave() throws {
    var state = try laundryWithAWait()
    _ = TaskEditor.reduce(&state, .stepsMoved(from: [0], to: 2))

    #expect(state.editedTask.steps.map(\.minimumGapToNextStep) == [0, 0])
}

// MARK: Repeats

@Test(arguments: [
    (TaskEditor.Occurrence.once, Schedule.onceBetween(start: nil, end: nil)),
    (.everyDay, .repeating(.every(1, .day))),
    (.weekdays, .repeating(.every(1, .day))),
    (.everyWeek, .repeating(.every(1, .week))),
    (.everyTwoWeeks, .repeating(.every(2, .week))),
    (.everyMonth, .repeating(.every(1, .month))),
    (.everyYear, .repeating(.every(1, .year)))
] as [(TaskEditor.Occurrence, Schedule)])
func eachRepeatsChoiceSetsItsSchedule(repeats: TaskEditor.Occurrence, schedule: Schedule) throws {
    var state = try reviewing()

    _ = TaskEditor.reduce(&state, .occurrenceChanged(repeats))

    let expected = repeats == .once ? Schedule.onceBetween(start: state.today, end: nil) : schedule
    #expect(state.task.schedule == expected)
    #expect(state.occurrence == repeats)
}

@Test func customKeepsTheCadenceAndStaysPicked() throws {
    var state = try reviewing()

    _ = TaskEditor.reduce(&state, .occurrenceChanged(.custom))
    #expect(state.task.cadence == .every(1, .week))
    #expect(state.occurrence == .custom)

    _ = TaskEditor.reduce(&state, .customUnitChanged(.month))
    _ = TaskEditor.reduce(&state, .intervalCountChanged(3))
    #expect(state.task.cadence == .every(3, .month))
    #expect(state.occurrence == .custom)
}

@Test func customFromNeverStartsEveryTwoDays() throws {
    var state = try reviewing()
    _ = TaskEditor.reduce(&state, .occurrenceChanged(.once))

    _ = TaskEditor.reduce(&state, .occurrenceChanged(.custom))

    #expect(state.task.cadence == .every(2, .day))
}

@Test func aSmallerUnitKeepsTheCountItAllows() throws {
    var state = try reviewing()
    _ = TaskEditor.reduce(&state, .occurrenceChanged(.custom))
    _ = TaskEditor.reduce(&state, .customUnitChanged(.day))
    _ = TaskEditor.reduce(&state, .intervalCountChanged(40))

    _ = TaskEditor.reduce(&state, .customUnitChanged(.year))

    #expect(state.task.cadence == .every(10, .year))
}

@Test func customWeeklyIsEveryNWeeksAndLeavesTheDaysAlone() throws {
    var state = try reviewing()
    _ = TaskEditor.reduce(&state, .dayToggled(.monday, isOn: false))
    _ = TaskEditor.reduce(&state, .occurrenceChanged(.custom))

    _ = TaskEditor.reduce(&state, .customUnitChanged(.week))
    _ = TaskEditor.reduce(&state, .intervalCountChanged(3))

    #expect(state.task.cadence == .every(3, .week))
    #expect(state.task.requirements.weekdays == [.tuesday, .wednesday, .thursday, .friday, .saturday, .sunday])
}

// MARK: Weekdays and Days

@Test func weekdaysIsEveryDayOnMondayToFriday() throws {
    var state = try reviewing()

    _ = TaskEditor.reduce(&state, .occurrenceChanged(.weekdays))

    #expect(state.task.schedule == .repeating(.every(1, .day)))
    #expect(state.task.requirements.weekdays == [.monday, .tuesday, .wednesday, .thursday, .friday])
    #expect(state.occurrence == .weekdays)
}

@Test(arguments: [TaskEditor.Occurrence.once, .everyDay, .everyWeek, .everyTwoWeeks, .everyMonth, .everyYear, .custom])
func leavingWeekdaysTurnsAllTheDaysOn(repeats: TaskEditor.Occurrence) throws {
    var state = try reviewing()
    _ = TaskEditor.reduce(&state, .occurrenceChanged(.weekdays))

    _ = TaskEditor.reduce(&state, .occurrenceChanged(repeats))

    #expect(state.task.requirements.weekdays.isEmpty)
}

@Test(arguments: [TaskEditor.Occurrence.once, .everyDay, .everyWeek, .everyMonth])
func otherChoicesKeepTheDaysThatWerePicked(repeats: TaskEditor.Occurrence) throws {
    var state = try reviewing()
    _ = TaskEditor.reduce(&state, .dayToggled(.sunday, isOn: false))

    _ = TaskEditor.reduce(&state, .occurrenceChanged(repeats))

    #expect(state.task.requirements.weekdays == [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday])
}

@Test(arguments: [
    (Set<Locale.Weekday>(), TaskEditor.Occurrence.everyDay),
    ([.tuesday], .everyDay),
    ([.monday, .wednesday], .everyDay),
    ([.monday, .tuesday, .wednesday, .thursday, .friday], .weekdays)
] as [(Set<Locale.Weekday>, TaskEditor.Occurrence)])
func everyDayWithDaysIsNeverCustom(weekdays: Set<Locale.Weekday>, repeats: TaskEditor.Occurrence) throws {
    var state = try reviewing()
    _ = TaskEditor.reduce(&state, .occurrenceChanged(.everyDay))
    state.task.requirements.weekdays = weekdays

    #expect(state.occurrence == repeats)
}

@Test func turningADayOffAllowsTheOtherSix() throws {
    var state = try reviewing()

    _ = TaskEditor.reduce(&state, .dayToggled(.monday, isOn: false))

    #expect(state.task.requirements.weekdays == [.tuesday, .wednesday, .thursday, .friday, .saturday, .sunday])
}

@Test func turningTheLastDayOffTurnsAllTheDaysOn() throws {
    var state = try reviewing()
    for day: Locale.Weekday in [.tuesday, .wednesday, .thursday, .friday, .saturday, .sunday] {
        _ = TaskEditor.reduce(&state, .dayToggled(day, isOn: false))
    }
    #expect(state.task.requirements.weekdays == [.monday])

    _ = TaskEditor.reduce(&state, .dayToggled(.monday, isOn: false))

    #expect(state.task.requirements.weekdays.isEmpty)
}

@Test func turningTheSeventhDayOnMeansAnyDay() throws {
    var state = try reviewing()
    _ = TaskEditor.reduce(&state, .dayToggled(.monday, isOn: false))

    _ = TaskEditor.reduce(&state, .dayToggled(.monday, isOn: true))

    #expect(state.task.requirements.weekdays.isEmpty)
}

@Test func aOneTimeTaskSavedFromTheFormWithNoStartStartsNow() throws {
    // Sheet row 40
    var state = try reviewing()
    _ = TaskEditor.reduce(&state, .occurrenceChanged(.once))

    #expect(state.editedTask.schedule == .onceBetween(start: try Sample.november(10), end: nil))
}

// MARK: Deadline

@Test func theDeadlineIsKeptWhileTheOccurrenceIsTried() throws {
    // Review sheet row 35
    var state = try reviewing()
    let deadline = try Sample.november(20)
    for action: TaskEditor.Action in [.occurrenceChanged(.once), .deadlineKindChanged(.anytimeBefore), .deadlineChanged(deadline)] {
        _ = TaskEditor.reduce(&state, action)
    }

    _ = TaskEditor.reduce(&state, .occurrenceChanged(.everyWeek))
    _ = TaskEditor.reduce(&state, .occurrenceChanged(.once))

    #expect(state.deadlineKind == .anytimeBefore)
    #expect(state.deadline == deadline)
}

@Test func aSentenceWithARepeatAndDaysFillsBoth() throws {
    var state = try newEditor()
    _ = TaskEditor.reduce(&state, .sentenceChanged("Vacuum every 2 weeks on Saturday"))
    _ = TaskEditor.reduce(&state, .sentenceSent)
    let draft = TaskDraft(name: "Vacuum", cadence: .every(2, .week), requirements: Requirements(weekdays: [.saturday]))

    _ = TaskEditor.reduce(&state, .sentenceRead(draft, stepIDs: []))

    #expect(state.occurrence == .everyTwoWeeks)
    #expect(state.task.requirements.weekdays == [.saturday])
}

// MARK: When it fits

@Test func anyTimeClearsTheTimesOfDay() throws {
    var state = try reviewing()
    _ = TaskEditor.reduce(&state, .windowToggled(.morning, isOn: true))
    _ = TaskEditor.reduce(&state, .windowToggled(.evening, isOn: true))
    #expect(state.task.requirements.windows == [.morning, .evening])

    _ = TaskEditor.reduce(&state, .windowToggled(nil, isOn: true))

    #expect(state.task.requirements.windows.isEmpty)
}

@Test func theWeatherSwitchShowsTheConditionsAndOffClearsThem() throws {
    var state = try reviewing()
    #expect(!state.picksWeather)

    _ = TaskEditor.reduce(&state, .weatherSwitched(true))
    _ = TaskEditor.reduce(&state, .weatherToggled(.rain, isOn: true))
    _ = TaskEditor.reduce(&state, .weatherToggled(.snow, isOn: true))
    #expect(state.picksWeather)
    #expect(state.task.requirements.neededWeather == [.rain, .snow])

    _ = TaskEditor.reduce(&state, .weatherSwitched(false))
    #expect(!state.picksWeather)
    #expect(state.task.requirements.neededWeather.isEmpty)
}

@Test func untickingLastConditionKeepsTheSwitchOn() throws {
    var state = try reviewing()
    _ = TaskEditor.reduce(&state, .weatherSwitched(true))
    _ = TaskEditor.reduce(&state, .weatherToggled(.rain, isOn: true))

    _ = TaskEditor.reduce(&state, .weatherToggled(.rain, isOn: false))

    #expect(state.picksWeather)
    #expect(state.task.requirements.neededWeather.isEmpty)
}

@Test func aTaskWithWeatherOpensWithTheSwitchOn() throws {
    var task = try Sample.task(3, "Vacuum")
    task.requirements.neededWeather = [.clear]
    let existing = TaskEditor.State(task: task, isNew: false, today: try Sample.november(10))

    #expect(existing.picksWeather)
}

@Test func weatherReadInTheSentenceTurnsTheSwitchOn() throws {
    var state = try newEditor()
    _ = TaskEditor.reduce(&state, .sentenceChanged("Wash the car when it is sunny"))
    _ = TaskEditor.reduce(&state, .sentenceSent)

    _ = TaskEditor.reduce(&state, .sentenceRead(TaskDraft(name: "Wash the car", cadence: nil, requirements: Requirements(neededWeather: [.clear])), stepIDs: []))

    #expect(state.picksWeather)
}

@Test func theMoreRowStartsCollapsedAndOpensAndClosesInPlace() throws {
    var state = try reviewing()
    #expect(!state.isMoreExpanded)

    _ = TaskEditor.reduce(&state, .moreExpandedChanged(true))
    #expect(state.isMoreExpanded)

    _ = TaskEditor.reduce(&state, .moreExpandedChanged(false))
    #expect(!state.isMoreExpanded)
}

// MARK: Saving

@Test func editedTaskTrimsTheNameAndFoldsInTheDeadline() throws {
    // Review sheet row 36
    var state = try reviewing()
    let deadline = try Sample.november(20)
    for action: TaskEditor.Action in [
        .nameChanged(" Plants "),
        .occurrenceChanged(.once),
        .deadlineKindChanged(.anytimeBefore),
        .deadlineChanged(deadline)
    ] {
        _ = TaskEditor.reduce(&state, action)
    }

    let task = state.editedTask

    #expect(task.name == "Plants")
    #expect(task.schedule == .onceBetween(start: state.today, end: deadline))
    #expect(task.steps.map(\.name) == ["Plants"])
}

@Test(arguments: [
    (name: "", weekday: nil, isValid: false),
    (name: "Plants", weekday: nil, isValid: true),
    (name: "Plants", weekday: Locale.Weekday.tuesday, isValid: true)
] as [(name: String, weekday: Locale.Weekday?, isValid: Bool)])
func aTaskNeedsAName(name: String, weekday: Locale.Weekday?, isValid: Bool) throws {
    var state = try reviewing()
    _ = TaskEditor.reduce(&state, .nameChanged(name))
    if let weekday {
        _ = TaskEditor.reduce(&state, .dayToggled(weekday, isOn: false))
    }

    #expect(state.isValid == isValid)
}

@Test func aNameStaysOnOneLine() throws {
    var state = try reviewing()

    _ = TaskEditor.reduce(&state, .nameChanged("Water\nthe plants"))

    #expect(state.task.name == "Waterthe plants")
}

@Test func thePickedEmojiReplacesTheIcon() throws {
    var state = try reviewing()

    _ = TaskEditor.reduce(&state, .iconChanged("✅🪴"))
    #expect(state.task.icon == "🪴")

    _ = TaskEditor.reduce(&state, .iconChanged(""))
    #expect(state.task.icon == "🪴")
}

// MARK: Effort

private let tedious = Effort(physical: .light, mental: .none, feeling: .tedious)

/// A new task whose sentence was read with this effort, on the form.
private func read(effort: EffortReading) throws -> TaskEditor.State {
    var state = try newEditor()
    _ = TaskEditor.reduce(&state, .sentenceChanged("Laundry, I hate it"))
    _ = TaskEditor.reduce(&state, .sentenceSent)
    _ = TaskEditor.reduce(&state, .sentenceRead(TaskDraft(name: "Laundry", cadence: .every(1, .week), effort: effort), stepIDs: []))
    return state
}

@Test func theSentenceFillsTheEffortAndTheCatalogueTheRest() throws {
    var state = try read(effort: EffortReading(feeling: .stressful))
    #expect(state.task.effort == Effort(physical: .light, mental: .light, feeling: .stressful))

    _ = TaskEditor.reduce(&state, .stepsSuggested(forName: "Laundry", steps: suggested, effort: tedious))

    #expect(state.task.effort == Effort(physical: .light, mental: .none, feeling: .stressful))
    #expect(state.effortWasRead)
}

@Test func withoutTheModelTheCatalogueFillsTheEffort() throws {
    var state = try read(effort: EffortReading())

    _ = TaskEditor.reduce(&state, .stepsSuggested(forName: "Laundry", steps: suggested, effort: tedious))

    #expect(state.task.effort == tedious)
    #expect(state.effortWasRead)
}

@Test func aChangedEffortStaysWhatTheUserPicked() throws {
    var state = try read(effort: EffortReading())

    _ = TaskEditor.reduce(&state, .physicalEffortChanged(.hard))
    _ = TaskEditor.reduce(&state, .mentalEffortChanged(.focused))
    _ = TaskEditor.reduce(&state, .feelingChanged(.enjoyable))
    _ = TaskEditor.reduce(&state, .stepsSuggested(forName: "Laundry", steps: suggested, effort: tedious))

    #expect(state.task.effort == Effort(physical: .hard, mental: .focused, feeling: .enjoyable))
    #expect(state.editedTask.effort == Effort(physical: .hard, mental: .focused, feeling: .enjoyable))
}

@Test func nothingReadLeavesTheDefaultEffortWithoutTheFooter() throws {
    let state = try read(effort: EffortReading())

    #expect(state.task.effort == Effort())
    #expect(!state.effortWasRead)
}
