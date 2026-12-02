import Foundation
import Testing
import TonyCore
import TonyUIModels
@testable import TonyPresentation

// The form of the task sheet: every value changes in place, so each is a control with its value, its choices and the
// action it sends.

private func existing(_ edits: [TaskEditor.Action] = [], cadence: Cadence? = .every(5, .day)) throws -> TaskEditor.State {
    var state = TaskEditor.State(task: try Sample.task(3, "Plants", cadence: cadence), isNew: false, today: try Sample.november(10))
    for edit in edits {
        _ = TaskEditor.reduce(&state, edit)
    }
    return state
}

@MainActor
private func form(_ state: TaskEditor.State, language: String = "en") throws -> (form: TaskFormDataModel, sent: SentActions<TaskEditor.Action>) {
    let sent = SentActions<TaskEditor.Action>()
    let none = TonyUIModels.Action<NoParameters, Void>(id: "x") { _ in }
    let model = TaskEditor.dataModel(for: state, context: try Sample.context(language: language), edit: sent.send, cancel: none, save: none, delete: none)
    return (try #require(model.form), sent)
}

private let repeatsChoices = ["never", "everyDay", "weekdays", "everyWeek", "everyTwoWeeks", "everyMonth", "everyYear", "custom"]

private let allDays: [Locale.Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]

// MARK: Type

@MainActor
@Test(arguments: [
    ("en", "Type", ["Task", "Goal"], "Task"),
    ("fr", "Type", ["Tâche", "Objectif"], "Tâche"),
])
func typeIsAMenuRowOfTaskAndGoal(language: String, title: String, titles: [String], value: String) throws {
    let type = try form(try existing(), language: language).form.type

    #expect(type.title == title)
    #expect(type.choices.options.map(\.id) == ["task", "goal"])
    #expect(type.choices.options.map(\.title) == titles)
    #expect(type.choices.selectedID == "task")
    #expect(type.value == value)
}

@MainActor
@Test(arguments: [("en", "Goal"), ("fr", "Objectif")])
func aGoalShowsGoalAsItsType(language: String, value: String) throws {
    let type = try form(try existing([.typeChanged(.goal)]), language: language).form.type

    #expect(type.choices.selectedID == "goal")
    #expect(type.value == value)
}

@MainActor
@Test func pickingATypeSendsIt() throws {
    let (form, sent) = try form(try existing())

    form.type.choices.onSelect.execute("goal")
    form.type.choices.onSelect.execute("task")

    #expect(sent.actions == [.typeChanged(.goal), .typeChanged(.task)])
}

@MainActor
@Test func aGoalHasATargetAndAFrequencyInsteadOfRepeatsAndDeadline() throws {
    let task = try form(try existing()).form
    let goal = try form(try existing([.typeChanged(.goal)])).form

    #expect(task.goal == nil)
    #expect(task.repeats != nil)
    #expect(goal.goal != nil)
    #expect(goal.repeats == nil)
    #expect(goal.deadline == nil)
}

// MARK: Goal

@MainActor
@Test(arguments: [
    ("en", "Target", "3 a week"),
    ("fr", "Cible", "3 par semaine"),
])
func aGoalShowsATargetRowWithItsValue(language: String, title: String, value: String) throws {
    let state = try existing([.typeChanged(.goal), .targetChanged(3)])

    let target = try #require(try form(state, language: language).form.goal).target

    #expect(target.title == title)
    #expect(target.valueText == value)
    #expect(target.value == 3)
    #expect(target.range == 1...7)
}

@MainActor
@Test(arguments: [
    (turnedOff: [Locale.Weekday](), period: Goal.Period.week, range: 1...7),
    (turnedOff: [.saturday, .sunday], period: .week, range: 1...5),
    (turnedOff: [.tuesday, .wednesday, .thursday, .friday, .saturday, .sunday], period: .week, range: 1...1),
    (turnedOff: [], period: .day, range: 1...1),
])
func theTargetRangeFollowsThePeriodAndTheAllowedDays(turnedOff: [Locale.Weekday], period: Goal.Period, range: ClosedRange<Int>) throws {
    let edits: [TaskEditor.Action] = [.typeChanged(.goal), .periodChanged(period)] + turnedOff.map { .dayToggled($0, isOn: false) }

    let target = try #require(try form(try existing(edits)).form.goal).target

    #expect(target.range == range)
}

@MainActor
@Test(arguments: [
    ("en", "Frequency", ["Daily", "Weekly"], "Weekly"),
    ("fr", "Fréquence", ["Tous les jours", "Toutes les semaines"], "Toutes les semaines"),
])
func aGoalsFrequencyIsDailyOrWeekly(language: String, title: String, titles: [String], value: String) throws {
    let state = try existing([.typeChanged(.goal), .periodChanged(.week)])

    let frequency = try #require(try form(state, language: language).form.goal).frequency

    #expect(frequency.title == title)
    #expect(frequency.choices.options.map(\.id) == ["day", "week"])
    #expect(frequency.choices.options.map(\.title) == titles)
    #expect(frequency.value == value)
}

@MainActor
@Test func theGoalControlsSendTheirActions() throws {
    let (form, sent) = try form(try existing([.typeChanged(.goal)]))
    let goal = try #require(form.goal)

    goal.target.onChange.execute(5)
    goal.frequency.choices.onSelect.execute("day")

    #expect(sent.actions == [.targetChanged(5), .periodChanged(.day)])
}

// MARK: Repeats

@MainActor
@Test(arguments: [
    ("en", ["Never", "Every day", "Weekdays", "Every week", "Every 2 weeks", "Every month", "Every year", "Custom"]),
    ("fr", ["Jamais", "Tous les jours", "En semaine", "Toutes les semaines", "Toutes les 2 semaines", "Tous les mois", "Tous les ans", "Personnalisé"]),
])
func repeatsIsAMenuRowWithTheSeparatorAfterNever(language: String, titles: [String]) throws {
    let menu = try #require(try form(try existing(), language: language).form.repeats).menu

    #expect(menu.choices.options.map(\.id) == repeatsChoices)
    #expect(menu.choices.options.map(\.title) == titles)
    #expect(menu.choices.options.filter(\.isNone).map(\.id) == ["never"])
    #expect(menu.choices.selectedID == "custom")
}

@MainActor
@Test(arguments: [
    ("en", "Every 5 days"),
    ("fr", "Tous les 5 jours"),
])
func theRepeatsRowShowsItsValue(language: String, value: String) throws {
    let menu = try #require(try form(try existing(), language: language).form.repeats).menu

    #expect(menu.title == (language == "en" ? "Repeats" : "Répétition"))
    #expect(menu.value == value)
}

/// The days are their own row, so the Repeats row never names them.
@MainActor
@Test(arguments: [
    ("en", [Locale.Weekday](), "Every day"),
    ("en", [.tuesday], "Every day"),
    ("en", [.monday, .tuesday, .wednesday, .thursday, .friday], "Weekdays"),
    ("fr", [], "Tous les jours"),
    ("fr", [.tuesday], "Tous les jours"),
    ("fr", [.monday, .tuesday, .wednesday, .thursday, .friday], "En semaine"),
])
func theRepeatsRowDoesNotNameTheDays(language: String, days: [Locale.Weekday], value: String) throws {
    let state = try existing([.repeatsChanged(.everyDay)] + allDays.filter { !days.isEmpty && !days.contains($0) }.map { .dayToggled($0, isOn: false) })

    let menu = try #require(try form(state, language: language).form.repeats).menu

    #expect(menu.value == value)
}

@MainActor
@Test func pickingAChoiceInTheRepeatsMenuSendsIt() throws {
    let (form, sent) = try form(try existing())

    try #require(form.repeats).menu.choices.onSelect.execute("everyMonth")

    #expect(sent.actions == [.repeatsChanged(.everyMonth)])
}

@MainActor
@Test(arguments: [Cadence?.none, .every(1, .week), .every(2, .week)])
func customIsOnlyThereForTheCustomChoice(cadence: Cadence?) throws {
    let repeats = try #require(try form(try existing(cadence: cadence)).form.repeats)

    #expect(repeats.custom == nil)
}

@MainActor
@Test func customShowsItsFrequencyAndEveryNInPlace() throws {
    let state = try existing([.repeatsChanged(.custom), .customUnitChanged(.month), .intervalCountChanged(3)])

    let english = try #require(try form(state).form.repeats?.custom)
    let french = try #require(try form(state, language: "fr").form.repeats?.custom)

    #expect(english.frequency.title == "Frequency")
    #expect(english.frequency.value == "Monthly")
    #expect(english.frequency.choices.options.map(\.title) == ["Daily", "Weekly", "Monthly", "Yearly"])
    #expect(english.count?.title == "Every 3 months")
    #expect(french.frequency.value == "Tous les mois")
    #expect(french.count?.title == "Tous les 3 mois")
}

@MainActor
@Test(arguments: [("en", "Every 3 weeks"), ("fr", "Toutes les 3 semaines")])
func customWeeklyIsEveryNWeeksWhateverTheDays(language: String, title: String) throws {
    let state = try existing([.dayToggled(.sunday, isOn: false), .repeatsChanged(.custom), .customUnitChanged(.week), .intervalCountChanged(3)])

    let custom = try #require(try form(state, language: language).form.repeats?.custom)

    #expect(custom.count?.title == title)
    #expect(custom.count?.value == 3)
}

@MainActor
@Test func theCustomControlsSendTheirActions() throws {
    let state = try existing([.repeatsChanged(.custom), .customUnitChanged(.week)])
    let (form, sent) = try form(state)
    let custom = try #require(form.repeats?.custom)

    custom.frequency.choices.onSelect.execute("month")
    custom.count?.onChange.execute(4)

    #expect(sent.actions == [.customUnitChanged(.month), .intervalCountChanged(4)])
}

// MARK: Days

@MainActor
@Test(arguments: [
    ("en", "Days", ["M", "T", "W", "T", "F", "S", "S"], "Monday"),
    ("fr", "Jours", ["L", "M", "M", "J", "V", "S", "D"], "Lundi"),
])
func daysAreSevenCirclesAllOnForAnyDay(language: String, title: String, labels: [String], first: String) throws {
    let days = try form(try existing(), language: language).form.days

    #expect(days.title == title)
    #expect(days.chips.map(\.label) == labels)
    #expect(days.chips.first?.title == first)
    #expect(days.chips.allSatisfy { $0.isOn })
}

@MainActor
@Test(arguments: [
    ("en", ["Monday", "Thursday"]),
    ("fr", ["Lundi", "Jeudi"]),
])
func daysShowTheOnesThatAreOn(language: String, titles: [String]) throws {
    let off: [Locale.Weekday] = [.tuesday, .wednesday, .friday, .saturday, .sunday]
    let state = try existing(off.map { .dayToggled($0, isOn: false) })

    let days = try form(state, language: language).form.days

    #expect(days.chips.filter(\.isOn).map(\.title) == titles)
}

@MainActor
@Test func theLastDayOffShowsAllTheDaysOn() throws {
    let state = try existing(allDays.map { .dayToggled($0, isOn: false) })

    let chips = try form(state).form.days.chips

    #expect(chips.count == 7)
    #expect(chips.allSatisfy { $0.isOn })
}

@MainActor
@Test func theDaysAreThereForAGoalToo() throws {
    let days = try form(try existing([.typeChanged(.goal)])).form.days

    #expect(days.chips.count == 7)
}

@MainActor
@Test func theDayCirclesSendTheirActions() throws {
    let (form, sent) = try form(try existing())

    form.days.chips[0].onChange.execute(false)
    form.days.chips[6].onChange.execute(true)

    #expect(sent.actions == [.dayToggled(.monday, isOn: false), .dayToggled(.sunday, isOn: true)])
}

// MARK: Deadline

@MainActor
@Test(arguments: ["en", "fr"])
func theDeadlineIsASwitchWithoutADateWhileOff(language: String) throws {
    let deadline = try #require(try form(try existing(cadence: nil), language: language).form.deadline)

    #expect(deadline.toggle.title == (language == "en" ? "Deadline" : "Échéance"))
    #expect(!deadline.toggle.isOn)
    #expect(deadline.toggle.value == nil)
    #expect(deadline.date == nil)
}

@MainActor
@Test(arguments: [
    ("en", "Nov 20"),
    ("fr", "20 nov."),
])
func theDeadlineShowsItsDateOnItsRowAndTheCalendarUnderIt(language: String, value: String) throws {
    let state = try existing([.deadlineToggled(true), .deadlineChanged(try Sample.november(20))], cadence: nil)

    let deadline = try #require(try form(state, language: language).form.deadline)

    #expect(deadline.toggle.isOn)
    #expect(deadline.toggle.value == value)
    #expect(deadline.date?.date == (try Sample.november(20)))
}

@MainActor
@Test func theDeadlineSwitchAndCalendarSendTheirActions() throws {
    let (form, sent) = try form(try existing([.deadlineToggled(true)], cadence: nil))
    let deadline = try #require(form.deadline)

    deadline.toggle.onChange.execute(false)
    deadline.date?.onChange.execute(try Sample.november(25))

    #expect(sent.actions == [.deadlineToggled(false), .deadlineChanged(try Sample.november(25))])
}

@MainActor
@Test(arguments: [Cadence.every(5, .day), .every(1, .week)])
func onlyANeverRepeatingTaskHasADeadline(cadence: Cadence) throws {
    #expect(try form(try existing(cadence: cadence)).form.deadline == nil)
    #expect(try form(try existing([.typeChanged(.goal)])).form.deadline == nil)
}

// MARK: When it fits

@MainActor
@Test(arguments: [
    ("en", "Where", "Anywhere", ["Anywhere", "At home", "At the office"]),
    ("fr", "Où", "N’importe où", ["N’importe où", "À la maison", "Au bureau"]),
])
func whereIsAMenuRowWithTheSeparatorAfterAnywhere(language: String, title: String, value: String, titles: [String]) throws {
    let location = try form(try existing(), language: language).form.location

    #expect(location.title == title)
    #expect(location.value == value)
    #expect(location.choices.options.map(\.title) == titles)
    #expect(location.choices.options.filter(\.isNone).map(\.id) == ["anywhere"])
}

@MainActor
@Test func pickingAPlaceSendsIt() throws {
    let (form, sent) = try form(try existing())

    form.location.choices.onSelect.execute("home")
    form.location.choices.onSelect.execute("anywhere")

    #expect(sent.actions == [.locationChanged(.home), .locationChanged(nil)])
}

@MainActor
@Test(arguments: [
    ("en", "Any time", ["Any time", "Morning", "Work hours", "Evening"]),
    ("fr", "N’importe quand", ["N’importe quand", "Matin", "Heures de travail", "Soir"]),
])
func timeOfDayIsAMultiSelectMenuWithAnyTimeFirst(language: String, value: String, titles: [String]) throws {
    let timeOfDay = try form(try existing(), language: language).form.timeOfDay

    #expect(timeOfDay.value == value)
    #expect(([timeOfDay.none] + timeOfDay.items).map(\.title) == titles)
    #expect(timeOfDay.none.isOn)
    #expect(timeOfDay.items.allSatisfy { !$0.isOn })
}

@MainActor
@Test(arguments: [
    ("en", "Morning and evening"),
    ("fr", "Matin et soir"),
])
func timeOfDayListsTheTickedOnesAndUnticksAnyTime(language: String, value: String) throws {
    let state = try existing([.windowToggled(.morning, isOn: true), .windowToggled(.evening, isOn: true)])

    let timeOfDay = try form(state, language: language).form.timeOfDay

    #expect(timeOfDay.value == value)
    #expect(!timeOfDay.none.isOn)
    #expect(timeOfDay.items.filter(\.isOn).map(\.id) == ["morning", "evening"])
}

@MainActor
@Test func tickingTimesOfDaySendsEachOneAndAnyTimeClearsThem() throws {
    let (form, sent) = try form(try existing())

    form.timeOfDay.items[0].onChange.execute(true)
    form.timeOfDay.items[2].onChange.execute(true)
    form.timeOfDay.none.onChange.execute(true)

    #expect(sent.actions == [.windowToggled(.morning, isOn: true), .windowToggled(.evening, isOn: true), .windowToggled(nil, isOn: true)])
}

// MARK: Weather

@MainActor
@Test(arguments: ["en", "fr"])
func theWeatherSwitchIsOffWithNoConditionsForAnyWeather(language: String) throws {
    let weather = try form(try existing(), language: language).form.weather

    #expect(weather.toggle.title == (language == "en" ? "Weather" : "Météo"))
    #expect(weather.toggle.value == (language == "en" ? "Any weather" : "Par tous les temps"))
    #expect(!weather.toggle.isOn)
    #expect(weather.conditions.isEmpty)
    #expect(weather.footer == nil)
}

@MainActor
@Test(arguments: [
    ("en", "Rain or snow", "Tony plans it only on days with this weather. When there’s no forecast, any day works."),
    ("fr", "Pluie ou neige", "Tony ne le planifie que les jours avec ce temps. Sans prévision, n’importe quel jour convient."),
])
func withTheWeatherSwitchOnTheConditionsShowInPlace(language: String, value: String, footer: String) throws {
    let state = try existing([.weatherSwitched(true), .weatherToggled(.rain, isOn: true), .weatherToggled(.snow, isOn: true)])

    let weather = try form(state, language: language).form.weather

    #expect(weather.toggle.isOn)
    #expect(weather.toggle.value == value)
    #expect(weather.conditions.map(\.id) == WeatherCondition.allCases.map(\.rawValue))
    #expect(weather.conditions.filter(\.isOn).map(\.id) == ["rain", "snow"])
    #expect(weather.footer == footer)
}

@MainActor
@Test func theWeatherSwitchAndChipsSendTheirActions() throws {
    let (form, sent) = try form(try existing([.weatherSwitched(true)]))

    form.weather.toggle.onChange.execute(false)
    form.weather.conditions[5].onChange.execute(true)

    #expect(sent.actions == [.weatherSwitched(false), .weatherToggled(.rain, isOn: true)])
}

// MARK: Steps

@MainActor
@Test func theStepsAreEditedInPlace() throws {
    let state = try existing([.stepAdded(id: try Sample.identifier(9)), .waitMinutesChanged(id: try Sample.identifier(300), minutes: 45)])
    let (form, sent) = try form(state)
    let subtasks = form.subtasks

    #expect(subtasks.subtasks.map(\.name.text) == ["Plants", ""])
    #expect(subtasks.subtasks.map(\.duration.selectedID) == ["30", "30"])
    #expect(subtasks.subtasks.map(\.wait?.selectedID) == ["45", nil])
    #expect(subtasks.canDelete)

    subtasks.subtasks[0].name.onChange.execute("Water")
    subtasks.subtasks[0].duration.onSelect.execute("15")
    subtasks.add.action.execute()
    subtasks.move.execute(Move(source: [0], destination: 2))
    subtasks.delete.execute([1])

    #expect(sent.actions.count == 5)
    #expect(sent.actions[0] == .stepNameChanged(id: try Sample.identifier(300), name: "Water"))
    #expect(sent.actions[1] == .stepMinutesChanged(id: try Sample.identifier(300), minutes: 15))
    #expect(sent.actions[3] == .stepsMoved(from: [0], to: 2))
    #expect(sent.actions[4] == .stepsDeleted([1]))
}

@MainActor
@Test func theWaitMenuSeparatesNoWaitFromTheDurations() throws {
    let state = try existing([.stepAdded(id: try Sample.identifier(9))])

    let wait = try #require(try form(state).form.subtasks.subtasks.first?.wait)

    #expect(wait.options.filter(\.isNone).map(\.title) == ["No wait"])
    #expect(wait.options.first?.isNone == true)
}

@MainActor
@Test func theOnlyStepCannotBeDeleted() throws {
    #expect(try form(try existing()).form.subtasks.canDelete == false)
}

// MARK: More

@MainActor
@Test(arguments: [
    ("en", "More", "Light · Tedious"),
    ("fr", "Plus", "Léger · Fastidieux"),
])
func moreIsCollapsedByDefaultAndSaysWhatIsInside(language: String, title: String, value: String) throws {
    var state = try existing()
    state.task.effort = Effort(physical: .light, mental: .none, feeling: .tedious)

    let more = try form(state, language: language).form.more

    #expect(more.disclosure.title == title)
    #expect(more.disclosure.value == value)
    #expect(!more.disclosure.isExpanded)
    #expect(more.details == nil)
}

@MainActor
@Test func theMoreRowSendsItsExpansion() throws {
    let (form, sent) = try form(try existing())

    form.more.disclosure.toggle.execute(true)

    #expect(sent.actions == [.moreExpandedChanged(true)])
}

@MainActor
@Test(arguments: [
    ("en", "Counted from", "Last time done", "Physical effort", "Light", "Mental effort", "None", "Feeling", "Tedious"),
    ("fr", "Compté depuis", "La dernière fois", "Effort physique", "Léger", "Effort mental", "Aucun", "Ressenti", "Fastidieux"),
])
func openingMoreShowsCountedFromAndTheEffortMenusInPlace(
    language: String,
    countedFrom: String,
    countedFromValue: String,
    physical: String,
    physicalValue: String,
    mental: String,
    mentalValue: String,
    feeling: String,
    feelingValue: String
) throws {
    var state = try existing([.moreExpandedChanged(true)])
    state.task.effort = Effort(physical: .light, mental: .none, feeling: .tedious)

    let more = try form(state, language: language).form.more
    let details = try #require(more.details)

    #expect(more.disclosure.isExpanded)
    #expect(details.countedFrom?.menu.title == countedFrom)
    #expect(details.countedFrom?.menu.value == countedFromValue)
    #expect(details.countedFrom?.start == nil)
    #expect([details.physical, details.mental, details.feeling].map(\.title) == [physical, mental, feeling])
    #expect([details.physical, details.mental, details.feeling].map(\.value) == [physicalValue, mentalValue, feelingValue])
}

@MainActor
@Test func theEffortMenusListTheirChoicesAndSeparateNone() throws {
    let details = try #require(try form(try existing([.moreExpandedChanged(true)])).form.more.details)

    #expect(details.physical.choices.options.map(\.title) == ["None", "Light", "Moderate", "Hard"])
    #expect(details.mental.choices.options.map(\.title) == ["None", "Light", "Focused", "Demanding"])
    #expect(details.feeling.choices.options.map(\.title) == ["Neutral", "Tedious", "Stressful", "Enjoyable"])
    #expect(details.physical.choices.options.filter(\.isNone).map(\.title) == ["None"])
    #expect(details.mental.choices.options.filter(\.isNone).map(\.title) == ["None"])
}

@MainActor
@Test func theEffortFooterSaysTonyFilledItInOnlyForANewTaskWhoseEffortWasRead() throws {
    var read = try existing([.moreExpandedChanged(true)])
    read.isNew = true
    read.readEffort = EffortReading(feeling: .stressful)

    let readFooter = try #require(try form(read).form.more.details).footer
    let existingFooter = try #require(try form(try existing([.moreExpandedChanged(true)])).form.more.details).footer

    #expect(readFooter == "Tony read these from what you wrote. Change them if they’re off.")
    #expect(existingFooter == nil)
}

@MainActor
@Test func countedFromIsOnlyThereForAnIntervalAndFixedAddsItsStart() throws {
    let never = try #require(try form(try existing([.moreExpandedChanged(true)], cadence: nil)).form.more.details)
    let goal = try #require(try form(try existing([.moreExpandedChanged(true), .typeChanged(.goal)])).form.more.details)
    let fixed = try #require(try form(try existing([.moreExpandedChanged(true), .countedFromChanged(isFixed: true), .scheduleStartChanged(try Sample.november(15))])).form.more.details)

    #expect(never.countedFrom == nil)
    #expect(goal.countedFrom == nil)
    #expect(fixed.countedFrom?.menu.value == "Fixed schedule")
    #expect(fixed.countedFrom?.start?.date == (try Sample.november(15)))
}

@MainActor
@Test func theMoreControlsSendTheirActions() throws {
    let (form, sent) = try form(try existing([.moreExpandedChanged(true), .countedFromChanged(isFixed: true)]))
    let details = try #require(form.more.details)

    details.countedFrom?.menu.choices.onSelect.execute("lastTime")
    details.countedFrom?.start?.onChange.execute(try Sample.november(18))
    details.physical.choices.onSelect.execute(Effort.Physical.hard.rawValue)
    details.mental.choices.onSelect.execute(Effort.Mental.focused.rawValue)
    details.feeling.choices.onSelect.execute(Effort.Feeling.enjoyable.rawValue)

    #expect(sent.actions == [
        .countedFromChanged(isFixed: false),
        .scheduleStartChanged(try Sample.november(18)),
        .physicalEffortChanged(.hard),
        .mentalEffortChanged(.focused),
        .feelingChanged(.enjoyable),
    ])
}
