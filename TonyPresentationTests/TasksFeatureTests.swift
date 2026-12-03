import Foundation
import Testing
import TonyCore
import TonyUIModels
@testable import TonyPresentation

private func loadedState() throws -> TasksFeature.State {
    var state = TasksFeature.State()
    let tasks = [
        try Sample.task(1, "Laundry"),
        try Sample.task(2, "Gym", cadence: nil, goal: Goal(target: 4, period: .week)),
        try Sample.task(3, "Plants"),
        try Sample.task(4, "Vacuum"),
    ]
    _ = TasksFeature.reduce(&state, .loaded(tasks: tasks, completions: []))
    return state
}

@MainActor
private func dataModel(_ state: TasksFeature.State, language: String = "en") throws -> (TasksScreenDataModel, SentActions<TasksFeature.Action>) {
    let sent = SentActions<TasksFeature.Action>()
    let model = TasksFeature.dataModel(for: state, context: try Sample.context(language: language), send: sent.send)
    return (model, sent)
}

// MARK: Reducer

@Test func appearingLoadsTheTasks() {
    var state = TasksFeature.State()

    #expect(TasksFeature.reduce(&state, .appeared) == [.load])
}

@Test func movingReordersOnlyThatKindAndSavesTheOrder() throws {
    var state = try loadedState()

    let effects = TasksFeature.reduce(&state, .moved(kind: .recurring, from: [2], to: 0))

    #expect(state.tasks.map(\.name) == ["Vacuum", "Gym", "Laundry", "Plants"])
    #expect(effects == [.reorder([try Sample.identifier(4), try Sample.identifier(1), try Sample.identifier(3)])])
}

@Test func savingANewTaskClosesTheEditorAndSavesIt() throws {
    var state = try loadedState()
    _ = TasksFeature.reduce(&state, .addTapped(id: try Sample.identifier(7), stepID: try Sample.identifier(8), now: try Sample.november(10)))
    _ = TasksFeature.reduce(&state, .editor(.sentenceChanged("Dentist")))
    _ = TasksFeature.reduce(&state, .editor(.sentenceSent))
    _ = TasksFeature.reduce(&state, .editor(.sentenceRead(TaskDraft(name: "Dentist", cadence: nil), stepIDs: [])))

    let effects = TasksFeature.reduce(&state, .editorSaved)

    #expect(state.editor == nil)
    #expect(state.tasks.last?.name == "Dentist")
    #expect(effects.count == 1)
    guard case .save(let saved) = effects.first else {
        Issue.record("expected a save effect, got \(effects)")
        return
    }
    #expect(saved.id == (try Sample.identifier(7)))
}

@Test func anInvalidTaskIsNotSaved() throws {
    var state = try loadedState()
    _ = TasksFeature.reduce(&state, .addTapped(id: try Sample.identifier(7), stepID: try Sample.identifier(8), now: try Sample.november(10)))

    #expect(TasksFeature.reduce(&state, .editorSaved).isEmpty)
    #expect(state.editor != nil)
}

@Test func deletingFromTheEditorRemovesTheTask() throws {
    var state = try loadedState()
    _ = TasksFeature.reduce(&state, .rowTapped(id: try Sample.identifier(3), now: try Sample.november(10)))

    let effects = TasksFeature.reduce(&state, .editorDeleted)

    #expect(effects == [.delete(id: try Sample.identifier(3))])
    #expect(!state.tasks.contains { $0.name == "Plants" })
    #expect(state.editor == nil)
}

@Test func editorEffectsBecomeFeatureEffects() throws {
    var state = TasksFeature.State()
    _ = TasksFeature.reduce(&state, .addTapped(id: try Sample.identifier(7), stepID: try Sample.identifier(8), now: try Sample.november(10)))

    #expect(TasksFeature.reduce(&state, .editor(.nameChanged("Laundry"))) == [.editor(.suggestSteps(forName: "Laundry"))])
}

@Test func swipingRightMarksTheTaskDone() throws {
    var state = try loadedState()
    let id = state.tasks[0].id

    #expect(TasksFeature.reduce(&state, .doneTapped(id: id)) == [.markDone(id: id)])
}

// MARK: Data model

@MainActor
@Test func sectionsFollowKindsAndSkipEmptyOnes() throws {
    let (model, _) = try dataModel(try loadedState())

    #expect(model.sections.map(\.title) == ["Recurring", "Goals"])
    #expect(model.sections.map(\.hint) == ["Top matters most", nil])
    #expect(model.sections[0].rows.map(\.title) == ["Laundry", "Plants", "Vacuum"])
    #expect(model.sections[0].rows[0].accessibilityIdentifier == "task-Laundry")
}

@MainActor
@Test func rowsSayWhenTheTaskIsDueInTheUsersLanguage() throws {
    var state = TasksFeature.State()
    let plants = try Sample.task(1, "Plants")
    let trash = try Sample.task(2, "Trash", cadence: .every(1, .day), requirements: Requirements(weekdays: [.tuesday]))
    _ = TasksFeature.reduce(&state, .loaded(tasks: [plants, trash], completions: [try Sample.done(plants, day: 9), try Sample.done(trash, day: 10)]))

    let (english, _) = try dataModel(state)
    let (french, _) = try dataModel(state, language: "fr")

    #expect(english.sections[0].rows.map(\.subtitle) == ["Every 5 days after last time", "Every Tuesday"])
    #expect(english.sections[0].rows.map(\.status.title) == ["In 4 days", "In 7 days"])
    #expect(french.sections[0].rows.map(\.subtitle) == ["Tous les 5 jours après la dernière fois", "Chaque mardi"])
    #expect(french.sections[0].rows.map(\.status.title) == ["Dans 4 jours", "Dans 7 jours"])
}

struct RowCase: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var cadence: Cadence?
    var goal: Goal?
    var weekdays: Set<Locale.Weekday> = []
    var deadline: Int?
    var english: String
    var french: String

    init(_ testDescription: String, cadence: Cadence? = nil, goal: Goal? = nil, weekdays: Set<Locale.Weekday> = [], deadline: Int? = nil, _ english: String, _ french: String) {
        self.testDescription = testDescription
        self.cadence = cadence
        self.goal = goal
        self.weekdays = weekdays
        self.deadline = deadline
        self.english = english
        self.french = french
    }
}

@MainActor
@Test(arguments: [
    RowCase("every day, one day", cadence: .every(1, .day), weekdays: [.tuesday], "Every Tuesday", "Chaque mardi"),
    RowCase("every day, two days", cadence: .every(1, .day), weekdays: [.monday, .wednesday], "Every Monday and Wednesday", "Chaque lundi et mercredi"),
    RowCase("every day, Monday to Friday", cadence: .every(1, .day), weekdays: [.monday, .tuesday, .wednesday, .thursday, .friday], "Every Monday, Tuesday, Wednesday, Thursday, and Friday", "Chaque lundi, mardi, mercredi, jeudi et vendredi"),
    RowCase("an interval and a day", cadence: .every(2, .week), weekdays: [.saturday], "Every 2 weeks after last time · Sat", "Toutes les 2 semaines après la dernière fois · sam."),
    RowCase("an interval and no days", cadence: .every(5, .day), "Every 5 days after last time", "Tous les 5 jours après la dernière fois"),
    RowCase("a weekly goal", goal: Goal(target: 3, period: .week), "3 times a week", "3 fois par semaine"),
    RowCase("a weekly goal and days", goal: Goal(target: 3, period: .week), weekdays: [.monday, .wednesday, .friday], "3 times a week · Mon, Wed, Fri", "3 fois par semaine · lun., mer., ven."),
    RowCase("a daily goal", goal: Goal(target: 1, period: .day), "Once a day", "Une fois par jour"),
    RowCase("a daily goal and days", goal: Goal(target: 1, period: .day), weekdays: [.monday, .wednesday], "Once a day · Mon, Wed", "Une fois par jour · lun., mer."),
    RowCase("one-time, no date", "No date", "Sans date"),
    RowCase("one-time, a day", weekdays: [.saturday], "No date · Sat", "Sans date · sam."),
    RowCase("one-time, a deadline", deadline: 20, "By Friday, November 20", "D’ici vendredi 20 novembre"),
    RowCase("one-time, a deadline and a day", weekdays: [.saturday], deadline: 20, "By Friday, November 20 · Sat", "D’ici vendredi 20 novembre · sam."),
])
func theRowTextJoinsTheScheduleAndTheDays(rowCase: RowCase) throws {
    let task = try Sample.task(
        1,
        "Task",
        cadence: rowCase.cadence,
        goal: rowCase.goal,
        requirements: Requirements(weekdays: rowCase.weekdays),
        mustHappenBy: try rowCase.deadline.map { try Sample.november($0) }
    )
    var state = TasksFeature.State()
    _ = TasksFeature.reduce(&state, .loaded(tasks: [task], completions: []))

    let english = try dataModel(state).0.sections[0].rows[0].subtitle
    let french = try dataModel(state, language: "fr").0.sections[0].rows[0].subtitle

    #expect(english == rowCase.english)
    #expect(french == rowCase.french)
}

@MainActor
@Test func rowsNameTheIntervalAndWhatItCountsFrom() throws {
    var state = TasksFeature.State()
    let fixedMonthly = Cadence(interval: Cadence.Interval(count: 1, unit: .month), countedFrom: .schedule(from: try Sample.november(1)))
    let tasks = [
        try Sample.task(1, "Sheets", cadence: .every(2, .week)),
        try Sample.task(2, "Kettle", cadence: .every(3, .month)),
        try Sample.task(3, "Boiler", cadence: .every(1, .year)),
        try Sample.task(4, "Rent", cadence: fixedMonthly),
    ]
    _ = TasksFeature.reduce(&state, .loaded(tasks: tasks, completions: []))

    let (english, _) = try dataModel(state)
    let (french, _) = try dataModel(state, language: "fr")

    #expect(english.sections[0].rows.map(\.subtitle) == [
        "Every 2 weeks after last time", "Every 3 months after last time", "Every year after last time", "Every month",
    ])
    #expect(french.sections[0].rows.map(\.subtitle) == [
        "Toutes les 2 semaines après la dernière fois", "Tous les 3 mois après la dernière fois", "Chaque année après la dernière fois", "Tous les mois",
    ])
}

@MainActor
@Test func aNeglectedTaskShowsDueInTheWarningStyle() throws {
    var state = TasksFeature.State()
    let plants = try Sample.task(1, "Plants")
    _ = TasksFeature.reduce(&state, .loaded(tasks: [plants], completions: [try Sample.done(plants, day: 2)]))

    let row = try #require(try dataModel(state).0.sections.first?.rows.first)

    #expect(row.status == ChipDataModel(title: "Due", style: .warning))
    #expect(row.isNeglected)
}

@MainActor
@Test func tappingSendsTheMatchingActions() throws {
    let (model, sent) = try dataModel(try loadedState())
    let row = model.sections[0].rows[1]

    model.onAppear.execute()
    row.done.action.execute()
    row.delete.action.execute()
    model.sections[0].move.execute(Move(source: [0], destination: 2))

    #expect(sent.actions == [
        .appeared,
        .doneTapped(id: row.id),
        .deleteTapped(id: row.id),
        .moved(kind: .recurring, from: [0], to: 2),
    ])
}

@MainActor
@Test func aNewTaskOpensOnTheComposer() throws {
    var state = try loadedState()
    _ = TasksFeature.reduce(&state, .addTapped(id: try Sample.identifier(7), stepID: try Sample.identifier(8), now: try Sample.november(10)))

    let (blank, _) = try dataModel(state)
    let blankEditor = try #require(blank.editor)
    let blankComposer = try #require(blankEditor.composer)
    #expect(blankEditor.title == "New task")
    #expect(blankEditor.form == nil)
    #expect(!blankEditor.save.isEnabled)
    #expect(blankComposer.prompt == "Describe your task")
    #expect(!blankComposer.composer.send.isEnabled)

    _ = TasksFeature.reduce(&state, .editor(.sentenceChanged("Arroser les plantes")))
    let (typed, sent) = try dataModel(state, language: "fr")
    let editor = try #require(typed.editor)
    let composer = try #require(editor.composer)
    #expect(editor.title == "Nouvelle tâche")
    #expect(composer.prompt == "Décrivez votre tâche")
    #expect(composer.composer.send.isEnabled)

    composer.composer.send.action.execute()
    #expect(sent.actions == [.editor(.sentenceSent)])

    _ = TasksFeature.reduce(&state, .editor(.sentenceSent))
    let reading = try #require(try dataModel(state).0.editor?.composer)
    #expect(reading.composer.isSending)
    #expect(!reading.composer.send.isEnabled)
}

/// Laundry on the form: its sub task, a wait of 45 minutes, then a second sub task.
private func laundryWithAWait() throws -> TasksFeature.State {
    var state = try loadedState()
    _ = TasksFeature.reduce(&state, .rowTapped(id: try Sample.identifier(1), now: try Sample.november(10)))
    _ = TasksFeature.reduce(&state, .editor(.stepAdded(id: try Sample.identifier(9))))
    _ = TasksFeature.reduce(&state, .editor(.waitMinutesChanged(id: try Sample.identifier(100), minutes: 45)))
    return state
}

@MainActor
@Test func everySubTaskButTheLastHasAWaitPickerInTheUsersLanguage() throws {
    let state = try laundryWithAWait()

    let english = try #require(try dataModel(state).0.editor?.form?.subtasks.subtasks)
    let french = try #require(try dataModel(state, language: "fr").0.editor?.form?.subtasks.subtasks)

    #expect(english.map(\.wait?.selectedID) == ["45", nil])
    #expect(english.first?.wait?.title == "then wait")
    #expect(english.first?.wait?.options.first?.title == "No wait")
    #expect(french.first?.wait?.title == "puis attendre")
    #expect(french.first?.wait?.options.first?.title == "Pas d’attente")
}

@MainActor
@Test func theWaitPickerSendsTheWaitOfItsSubTask() throws {
    let state = try laundryWithAWait()
    let (model, sent) = try dataModel(state)
    let wait = try #require(model.editor?.form?.subtasks.subtasks.first?.wait)

    wait.onSelect.execute("60")
    wait.onSelect.execute("0")

    #expect(sent.actions == [
        .editor(.waitMinutesChanged(id: try Sample.identifier(100), minutes: 60)),
        .editor(.waitMinutesChanged(id: try Sample.identifier(100), minutes: 0)),
    ])
}

@MainActor
@Test func aFailureShowsAnAlertThatCanBeDismissed() throws {
    var state = TasksFeature.State()
    _ = TasksFeature.reduce(&state, .failed)

    let (model, sent) = try dataModel(state)
    let alert = try #require(model.alert)
    alert.dismiss.action.execute()
    _ = TasksFeature.reduce(&state, sent.actions[0])

    #expect(alert.title == "Your tasks could not be saved")
    #expect(try dataModel(state).0.alert == nil)
}

@MainActor
@Test func eachRowCanBeMarkedDoneOrDeletedInTheUsersLanguage() throws {
    let english = try dataModel(try loadedState()).0.sections[0].rows[0]
    let french = try dataModel(try loadedState(), language: "fr").0.sections[0].rows[0]

    #expect(english.done.title == "Done")
    #expect(english.done.systemImage == "checkmark")
    #expect(english.delete.title == "Delete")
    #expect(english.delete.role == .destructive)
    #expect(french.done.title == "Fait")
    #expect(french.delete.title == "Supprimer")
}

// MARK: Effects

@MainActor
@Test func markingDoneCountsEveryStepDoneNowAndReloads() async throws {
    let task = try Sample.task(1, "Laundry")
    let now = try Sample.november(10, hour: 9)
    let repository = FakeRepository(tasks: [task])
    let coordinator = PlanCoordinator(repository: repository, calendarSource: FakeCalendarSource(), weatherSource: FakeWeatherSource(), healthSource: FakeHealthSource(), calendar: Sample.calendar) { now }
    let environment = TasksFeature.Environment(repository: repository, catalog: nil, locale: Locale(identifier: "en"), calendar: Sample.calendar, coordinator: coordinator)

    let action = await TasksFeature.run(.markDone(id: task.id), in: environment)

    let completions = await repository.completions()
    #expect(completions.contains { $0.taskID == task.id && $0.stepID == nil && $0.outcome == .done && $0.date == now })
    #expect(completions.contains { $0.taskID == task.id && $0.stepID == task.steps[0].id && $0.outcome == .done && $0.date == now })
    #expect(action == .loaded(tasks: [task], completions: completions))
}

@MainActor
@Test func savingStoresTheTaskAndReloads() async throws {
    let repository = FakeRepository()
    let environment = TasksFeature.Environment(repository: repository, catalog: nil, locale: Locale(identifier: "en"), calendar: Sample.calendar)
    let task = try Sample.task(1, "Laundry")

    let action = await TasksFeature.run(.save(task), in: environment)

    #expect(action == .loaded(tasks: [task], completions: []))
}

@MainActor
@Test func aFailedSaveReportsTheFailure() async throws {
    let repository = FakeRepository()
    await repository.setFailsOnSave(true)
    let environment = TasksFeature.Environment(repository: repository, catalog: nil, locale: Locale(identifier: "en"), calendar: Sample.calendar)

    #expect(await TasksFeature.run(.save(try Sample.task(1, "Laundry")), in: environment) == .failed)
}

@MainActor
@Test func theStoreFillsANewTasksStepsFromTheCatalogue() async throws {
    let environment = TasksFeature.Environment(
        repository: FakeRepository(),
        catalog: FakeCatalog(),
        locale: Locale(identifier: "en"),
        calendar: Sample.calendar,
        suggestionDelay: .zero
    )
    let store = Store<TasksFeature>(state: TasksFeature.State(), environment: environment)

    store.send(.addTapped(id: try Sample.identifier(7), stepID: try Sample.identifier(8), now: try Sample.november(10)))
    store.send(.editor(.nameChanged("Laundry")))
    await store.waitForEffects()

    #expect(store.state.editor?.task.steps.map(\.name) == ["Load", "Fold"])
}

@MainActor
@Test func onlyTheLastNameTypedIsLookedUp() async throws {
    let environment = TasksFeature.Environment(
        repository: FakeRepository(),
        catalog: FakeCatalog(),
        locale: Locale(identifier: "en"),
        calendar: Sample.calendar,
        suggestionDelay: .milliseconds(50)
    )
    let store = Store<TasksFeature>(state: TasksFeature.State(), environment: environment)
    store.send(.addTapped(id: try Sample.identifier(7), stepID: try Sample.identifier(8), now: try Sample.november(10)))

    store.send(.editor(.nameChanged("Laundry")))
    store.send(.editor(.nameChanged("Passport")))
    await store.waitForEffects()

    #expect(store.state.editor?.task.steps.map(\.name) == [""])
    #expect(store.state.editor?.suggestedSteps == nil)
}

// MARK: Composing

/// Types the sentence in a new task's composer and sends it, then returns the form it fills.
@MainActor
private func compose(_ sentence: String, language: String = "en", languageService: (any LanguageService)? = nil) async throws -> (Store<TasksFeature>, TaskFormDataModel) {
    let locale = Locale(identifier: language)
    let environment = TasksFeature.Environment(
        repository: FakeRepository(),
        catalog: FakeCatalog(),
        languageService: languageService,
        locale: locale,
        calendar: Sample.calendar,
        suggestionDelay: .zero
    )
    let store = Store<TasksFeature>(state: TasksFeature.State(), environment: environment)
    let context = try Sample.context(language: language)
    store.send(.addTapped(id: try Sample.identifier(7), stepID: try Sample.identifier(8), now: try Sample.november(10)))

    try #require(store.dataModel(context: context).editor?.composer).composer.text.onChange.execute(sentence)
    try #require(store.dataModel(context: context).editor?.composer).composer.send.action.execute()
    await store.waitForEffects()
    return (store, try #require(store.dataModel(context: context).editor?.form))
}

@MainActor
@Test func aSentenceFillsTheFormInEnglish() async throws {
    let (store, form) = try await compose("Water the plants every 5 days")

    #expect(form.name.text == "Water the plants")
    #expect(form.repeats?.menu.value == "Every 5 days")
    #expect(form.repeats?.menu.choices.selectedID == TaskEditor.Repeats.custom.rawValue)
    #expect(store.dataModel(context: try Sample.context()).editor?.save.isEnabled == true)
    #expect(store.state.tasks.isEmpty)
}

@MainActor
@Test func aSentenceFillsTheFormInFrench() async throws {
    let (_, form) = try await compose("Arroser les plantes tous les 5 jours", language: "fr")

    #expect(form.name.text == "Arroser les plantes")
    #expect(form.repeats?.menu.value == "Tous les 5 jours")
}

@MainActor
@Test func aSentenceCanGiveWeekdaysAGoalOrAOneTimeTaskAndItsSteps() async throws {
    let (_, trash) = try await compose("Take out the trash every Tuesday")
    let (gymStore, gym) = try await compose("Go to the gym 3 times a week")
    let (passportStore, passport) = try await compose("Renew my passport")
    let (laundryStore, laundry) = try await compose("Laundry every two weeks")

    #expect(trash.repeats?.menu.value == "Every day")
    #expect(trash.days.chips.filter(\.isOn).map(\.title) == ["Tuesday"])
    #expect(gym.repeats == nil)
    #expect(gym.type.value == "Goal")
    #expect(gym.goal?.target.valueText == "3")
    #expect(gymStore.state.editor?.editedTask.kind == .goal)
    #expect(passport.repeats?.menu.value == "Never")
    #expect(passportStore.state.editor?.editedTask.kind == .oneTime)
    #expect(laundry.repeats?.menu.choices.selectedID == TaskEditor.Repeats.everyTwoWeeks.rawValue)
    #expect(laundryStore.state.editor?.task.steps.map(\.name) == ["Load", "Fold"])
}

@MainActor
@Test(arguments: [
    ("en", "Gym 3 times a week on Monday, Wednesday and Friday", "Goal", "3", ["Monday", "Wednesday", "Friday"]),
    ("fr", "Salle de sport 3 fois par semaine le lundi, le mercredi et le vendredi", "Objectif", "3", ["Lundi", "Mercredi", "Vendredi"]),
])
func aSentenceCanGiveAGoalAndItsDays(language: String, sentence: String, type: String, target: String, days: [String]) async throws {
    let (store, form) = try await compose(sentence, language: language)

    #expect(form.type.value == type)
    #expect(form.goal?.target.valueText == target)
    #expect(form.days.chips.filter(\.isOn).map(\.title) == days)
    #expect(store.state.editor?.editedTask.kind == .goal)
}

@MainActor
@Test(arguments: [
    ("en", "Vacuum every 2 weeks on Saturday", "Every 2 weeks", "Saturday"),
    ("fr", "Balayer toutes les 2 semaines le samedi", "Toutes les 2 semaines", "Samedi"),
])
func aSentenceCanGiveARepeatAndItsDays(language: String, sentence: String, repeats: String, day: String) async throws {
    let (_, form) = try await compose(sentence, language: language)

    #expect(form.repeats?.menu.value == repeats)
    #expect(form.days.chips.filter(\.isOn).map(\.title) == [day])
}

@MainActor
@Test func theModelFillsWhatTheRulesDoNotRead() async throws {
    let reading = TaskReading(
        name: "Water the plants",
        icon: "🪴",
        cadence: .every(3, .day),
        requirements: Requirements(location: .home, windows: [.morning])
    )
    let service = FakeLanguageService(reading: reading)

    let (_, byRules) = try await compose("Water the plants every 5 days", languageService: service)
    let (_, byModel) = try await compose("Water the plants every couple of days", languageService: service)

    #expect(byRules.repeats?.menu.value == "Every 5 days")
    #expect(byRules.icon.text == "🪴")
    #expect(byRules.location.value == "At home")
    #expect(byRules.timeOfDay.value == "Morning")
    #expect(byModel.repeats?.menu.value == "Every 3 days")
    #expect(service.requests.map(\.plan) == ["Water the plants every 5 days", "Water the plants every couple of days"])
    #expect(service.requests.first?.instructions.contains("The sentence is in English. Today is Tuesday, November 10, 2026.") == true)
}
