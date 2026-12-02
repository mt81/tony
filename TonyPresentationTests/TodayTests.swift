import Foundation
import Testing
import TonyCore
import TonyUIModels
@testable import TonyPresentation

/// Tuesday 10 November 2026, a working day at home: free until 9:00, then again from 17:00.
@MainActor
private struct Day {
    let clock: TestClock
    let repository: FakeRepository
    let permissions: PermissionStore
    let store: TodayStore

    init(
        hour: Int,
        tasks: [TonyTask],
        repository: FakeRepository? = nil,
        meetings: [CalendarEvent] = [],
        calendarAccess: FakePermissionProvider = FakePermissionProvider(status: .granted),
        healthAccess: FakePermissionProvider = FakePermissionProvider(.health, status: .granted),
        languageService: (any LanguageService)? = nil,
        language: String = "en_GB",
        flags: FeatureFlags = FeatureFlags(showsCharge: false),
        configuration: PlannerConfiguration? = nil
    ) throws {
        let clock = TestClock(try Sample.november(10, hour: hour))
        self.clock = clock
        self.repository = repository ?? FakeRepository(tasks: tasks)
        let coordinator = PlanCoordinator(
            repository: self.repository,
            calendarSource: FakeCalendarSource(events: meetings),
            weatherSource: FakeWeatherSource(),
            healthSource: FakeHealthSource(),
            calendar: Sample.calendar,
            configuration: try configuration ?? .bundled()
        ) { clock.now }
        let permissions = PermissionStore.fake(calendarAccess, healthAccess)
        self.permissions = permissions
        store = TodayStore(
            coordinator: coordinator,
            permissions: permissions,
            briefingWriter: BriefingWriter(service: languageService),
            repository: self.repository,
            catalog: FakeCatalog(),
            calendar: Sample.calendar,
            locale: Locale(identifier: language),
            flags: flags,
            suggestionDelay: .zero
        )
    }

    func open(language: String = "en_GB") async -> TodayViewModel {
        let viewModel = viewModel(language: language)
        await viewModel.load()
        return viewModel
    }

    func viewModel(language: String = "en_GB") -> TodayViewModel {
        TodayViewModel(store: store, context: PresentationContext(now: clock.now, calendar: Sample.calendar, locale: Locale(identifier: language)))
    }

    /// The plan's items, in order.
    func items() throws -> [DayPlan.Item] {
        try #require(store.state.planned).plan.items
    }

    /// Waits until the task form's lookups are over, including the ones they lead to.
    func settleEditor() async {
        while let work = store.editorWork {
            await work.value
            if store.editorWork == work {
                return
            }
        }
    }
}

extension TodayViewModel {
    /// The briefing's text, without its styles.
    fileprivate var briefingText: String {
        String(briefing.characters)
    }

    fileprivate var taskItems: [AgendaItemDataModel.TaskItem] {
        timeline.compactMap { entry in
            if case .task(let item) = entry.item { item } else { nil }
        }
    }

    fileprivate var taskItemIDs: [String] {
        timeline.compactMap { entry in
            if case .task = entry.item { entry.id } else { nil }
        }
    }

    /// Each meeting to come as "time title".
    fileprivate var events: [String] {
        timeline.compactMap { entry in
            if case .event(let event) = entry.item { "\(event.time) \(event.title)" } else { nil }
        }
    }

    fileprivate var questions: [QuestionDataModel] {
        timeline.compactMap { entry in
            if case .question(let question) = entry.item { question } else { nil }
        }
    }

    /// The timeline in order: a task by its title, a question as "?", a meeting by its title, now as "now".
    fileprivate var outline: [String] {
        timeline.compactMap(Self.outlineName)
    }

    /// Drags the task in the list to the drop spot just below the entry the outline names `other`.
    fileprivate func move(_ name: String, below other: String) throws {
        try startDragging(name)
        try drop(below: other)
    }

    private static func outlineName(of entry: TimelineEntry) -> String? {
        switch entry.item {
        case .task(let item): item.title
        case .question: "?"
        case .event(let event): event.title
        case .now: "now"
        default: nil
        }
    }

    fileprivate var done: [AgendaItemDataModel.DoneItem] {
        timeline.compactMap { entry in
            if case .done(let item) = entry.item { item } else { nil }
        }
    }

    /// The debug charge labels, by their time.
    fileprivate var charges: [String] {
        timeline.compactMap { entry in
            if case .charge(let time, _) = entry.item { time } else { nil }
        }
    }
}

/// Three meetings back to back from 10:00 to 11:00.
private func morningMeetings() throws -> [CalendarEvent] {
    let ten = try Sample.november(10, hour: 10)
    return zip([0.0, 20, 40], ["Daily scrum", "Weekly sync", "Design review"]).map { minutes, title in
        CalendarEvent(interval: DateInterval(start: ten.addingTimeInterval(minutes * 60), duration: 20 * 60), title: title)
    }
}

// MARK: Store

@MainActor
@Test func loadingReadsThePlanTheNameAndCalendarAccess() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")], calendarAccess: FakePermissionProvider(status: .denied))
    await day.repository.save(Preference(key: Preference.userNameKey, value: "Matteo", sourceSentence: "", date: day.clock.now))

    await day.store.load()

    #expect(try day.items().count == 1)
    #expect(day.store.state.userName == "Matteo")
    #expect(day.store.state.calendarAccess == .denied)
}

@MainActor
@Test func aMissingPlanKeepsTheOneOnScreen() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])
    _ = await day.open()
    let planned = day.store.state.planned

    await day.store.show(nil)

    #expect(planned != nil)
    #expect(day.store.state.planned == planned)
}

// MARK: Done when

@MainActor
@Test func openingLaterKeepsTheMorningsPlanAndShowsTheMeetingsThatAreOverAsDone() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Vacuum")], meetings: try morningMeetings())

    let morning = await day.open()
    let morningItems = morning.taskItems
    let morningMeetings = morning.events
    day.clock.set(try Sample.november(10, hour: 14))
    let afternoon = await day.open()

    // Both fit before work: at a good charge, tasks keep their length.
    #expect(morningItems.map(\.time) == ["8:00", "8:30"])
    // Never done since they were added, both are overdue.
    #expect(morningItems.map(\.state) == [.now, .neglected])
    #expect(morningMeetings == ["10:00 – 10:20 Daily scrum", "10:20 – 10:40 Weekly sync", "10:40 – 11:00 Design review"])
    // The morning's tasks, not done, wait without a time after the meetings that are over, just before now.
    #expect(afternoon.taskItems.map(\.title) == ["Plants", "Vacuum"])
    #expect(afternoon.taskItems.map(\.time) == [nil, nil])
    #expect(afternoon.taskItems.allSatisfy { $0.state != .now })
    // Meetings that are over stay meetings, dimmed; only what was done is marked done.
    let over = afternoon.timeline.compactMap { entry in
        if case .event(let event) = entry.item { event } else { nil }
    }
    #expect(over.map { "\($0.time) \($0.title)" } == ["10:00 – 10:20 Daily scrum", "10:20 – 10:40 Weekly sync", "10:40 – 11:00 Design review"])
    #expect(over.filter { !$0.isOver }.isEmpty)
    #expect(over.first?.accessibilityLabel == "10:00, Daily scrum, over")
    #expect(afternoon.done.isEmpty)
    let anyOverInTheMorning = morning.timeline.contains { entry in
        if case .event(let event) = entry.item { event.isOver } else { false }
    }
    #expect(!anyOverInTheMorning)
    #expect(afternoon.timeline.suffix(3).map(\.id) == afternoon.taskItemIDs + ["now"])
}

@MainActor
@Test func aTaskWhoseTimeHasPassedWaitsWithoutATimeBeforeTheTaskToDoNow() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Vacuum")])
    _ = await day.open()
    day.clock.set(try Sample.november(10, hour: 8).addingTimeInterval(40 * 60))

    let viewModel = await day.open()

    #expect(viewModel.taskItems.map(\.title) == ["Plants", "Vacuum"])
    #expect(viewModel.taskItems.map(\.time) == [nil, "8:30"])
    #expect(viewModel.taskItems.map(\.state) == [.neglected, .now])
    #expect(viewModel.timeline.map(\.id) == viewModel.taskItemIDs)
}

@MainActor
@Test func eachMeetingShowsItsStartEndAndCalendarColour() async throws {
    let blue = CalendarEvent.Colour(red: 0.1, green: 0.7, blue: 0.97)
    let review = CalendarEvent(interval: DateInterval(start: try Sample.november(10, hour: 13), duration: 3600), title: "Planning review", calendarColour: blue)
    let untitled = CalendarEvent(interval: DateInterval(start: try Sample.november(10, hour: 15), duration: 1800))
    let day = try Day(hour: 8, tasks: [], meetings: [review, untitled])

    let viewModel = await day.open()
    let colours = viewModel.timeline.compactMap { entry in
        if case .event(let event) = entry.item { event.colour } else { nil }
    }

    #expect(viewModel.events == ["13:00 – 14:00 Planning review", "15:00 – 15:30 Busy"])
    #expect(colours == [CalendarColour(red: 0.1, green: 0.7, blue: 0.97)])
}

@MainActor
@Test func doneMovesTheStepToWhenItWasCheckedAndTheRestOfTheDayStays() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Vacuum")])
    let viewModel = await day.open()
    let before = viewModel.taskItems

    await day.store.check(try day.items()[0])

    #expect(before.map(\.title) == ["Plants", "Vacuum"])
    #expect(before.map(\.time) == ["8:00", "8:30"])
    #expect(viewModel.taskItems.map(\.title) == ["Vacuum"])
    #expect(viewModel.taskItems.map(\.time) == ["8:30"])
    #expect(viewModel.done.map(\.title) == ["Plants"])
    #expect(viewModel.done.map(\.accessibilityLabel) == ["8:00, Plants, done"])
    #expect(day.viewModel(language: "fr_FR").done.map(\.accessibilityLabel) == ["8:00, Plants, fait"])
    #expect(await day.repository.completions().map(\.outcome) == [.done, .done])
}

@MainActor
@Test func theCheckButtonChecksItsItem() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])
    let viewModel = await day.open()

    try #require(viewModel.taskItems[0].check).action.execute()
    // The button starts the store's work without waiting for it; sleeping lets that work run.
    while await day.repository.completions().count < 2 {
        try await Task.sleep(for: .milliseconds(10))
    }

    #expect(await day.repository.completions().map(\.outcome) == [.done, .done])
}

@MainActor
@Test func eachTaskTakesAnAreaColourInTheOrderOfTheTasks() async throws {
    let tasks = try (1...7).map { try Sample.task($0, "Task \($0)") }
    let day = try Day(hour: 8, tasks: tasks)

    let viewModel = await day.open()
    let items = viewModel.taskItems + viewModel.nextDays.flatMap(\.items).compactMap { item in
        if case .task(let task) = item { task } else { nil }
    }
    let colours = Dictionary(items.map { ($0.title, $0.colour) }, uniquingKeysWith: { first, _ in first })

    #expect(colours.count == 7)
    #expect((1...7).map { colours["Task \($0)"] } == [.yellow, .green, .blue, .orange, .teal, .indigo, .yellow])
}

@MainActor
@Test func aStepWaitsForTheStepBeforeItUntilThatOneIsDone() async throws {
    var laundry = try Sample.task(1, "Laundry")
    laundry.steps = [
        Step(id: try Sample.identifier(100), name: "Load the washer", duration: 10 * 60),
        Step(id: try Sample.identifier(101), name: "Hang the laundry", duration: 15 * 60),
    ]
    let day = try Day(hour: 8, tasks: [laundry])
    let viewModel = await day.open()
    let before = viewModel.taskItems.map(\.state)

    await day.store.check(try day.items()[0])

    #expect(before == [.now, .waiting])
    #expect(viewModel.taskItems.map(\.state) == [.now])
}

// MARK: Answers

@MainActor
@Test func notTodayRemovesTheTaskAndLaterMovesItPastTheBlock() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Vacuum")])
    let viewModel = await day.open()
    #expect(viewModel.taskItems[0].actions.map(\.title) == ["Later", "Not today"])
    #expect(viewModel.taskItems[1].actions.isEmpty)

    await day.store.postpone(try day.items()[0])
    #expect(viewModel.taskItems.map(\.title) == ["Vacuum", "Plants"])
    #expect(viewModel.taskItems.map(\.time) == ["8:30", "12:30"])

    await day.store.refuse(try day.items()[0])
    #expect(viewModel.taskItems.map(\.title) == ["Plants"])
}

@MainActor
@Test func aTaskWithADeadlineCannotBeRefused() async throws {
    let passport = try Sample.task(1, "Passport", kind: .oneTime, cadence: nil, mustHappenBy: try Sample.november(12))
    let day = try Day(hour: 8, tasks: [passport])

    let viewModel = await day.open()

    #expect(viewModel.taskItems.first?.actions.map(\.title) == ["Later"])
}

@MainActor
@Test func aFailedAnswerShowsAnAlert() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])
    let viewModel = await day.open()
    await day.repository.setFailsOnSave(true)

    await day.store.check(try day.items()[0])
    let alert = try #require(viewModel.alert)
    alert.dismiss.action.execute()

    #expect(alert.title == "Your answer could not be saved")
    #expect(viewModel.alert == nil)
}

// MARK: The model's wording

@MainActor
@Test func aValidWordingFromTheModelReplacesTheTemplate() async throws {
    let service = FakeLanguageService(briefing: "Start with the plants at 8:00, then the vacuum. Your meetings begin at 10:00.")
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Vacuum")], meetings: try morningMeetings(), languageService: service)

    let viewModel = await day.open()

    #expect(viewModel.briefingText == "Start with the plants at 8:00, then the vacuum. Your meetings begin at 10:00.")
    #expect(service.requests.count == 1)
    #expect(service.requests.first?.plan == """
        Tuesday 10 November
        8:00 Plants
        8:30 Vacuum
        Busy from 10:00 to 10:20
        Busy from 10:20 to 10:40
        Busy from 10:40 to 11:00
        """)
    #expect(service.requests.first?.instructions.contains("Write in English") == true)
}

@MainActor
@Test func theModelsMarkdownIsShownStyledNotAsSymbols() async throws {
    let service = FakeLanguageService(briefing: "Start with **the plants** at 8:00, then *the vacuum*.")
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Vacuum")], languageService: service)

    let briefing = await day.open().briefing

    #expect(String(briefing.characters) == "Start with the plants at 8:00, then the vacuum.")
    let styled = briefing.runs.compactMap { run in run.inlinePresentationIntent.map { (String(briefing[run.range].characters), $0) } }
    #expect(styled.map(\.0) == ["the plants", "the vacuum"])
    #expect(styled.map(\.1) == [.stronglyEmphasized, .emphasized])
}

@MainActor
@Test func aWordingThatNamesATimeOrATaskOutsideThePlanIsNotShown() async throws {
    let plants = try Sample.task(1, "Plants")
    let gym = try Sample.task(2, "Gym", kind: .goal, cadence: .timesPerWeek(1))
    let wrongTime = try Day(hour: 8, tasks: [plants], languageService: FakeLanguageService(briefing: "Water the plants at 9:15."))
    let wrongTask = try Day(hour: 8, tasks: [plants, gym], languageService: FakeLanguageService(briefing: "Plants first, then the gym."))
    try await wrongTask.repository.save(try Sample.done(gym, day: 9))

    #expect(await wrongTime.open().briefingText == "One thing would be nice today: Plants.")
    #expect(await wrongTask.open().briefingText == "One thing would be nice today: Plants.")
}

@MainActor
@Test func theModelIsAskedInFrenchAndAgainOnlyWhenThePlanChanges() async throws {
    let service = FakeLanguageService(briefing: "Les Plants d'abord, puis le Vacuum.")
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Vacuum")], languageService: service, language: "fr_FR")

    let first = await day.open(language: "fr_FR").briefingText
    _ = await day.open(language: "fr_FR")
    await day.store.check(try day.items()[0])

    // Opening twice asks once. The new plan is asked twice: the answer still names Plants, now done, so it is retried, then dropped.
    #expect(first == "Les Plants d'abord, puis le Vacuum.")
    #expect(service.requests.count == 3)
    #expect(service.requests.first?.plan == "mardi 10 novembre\n8:00 Plants\n8:30 Vacuum")
    #expect(service.requests.last?.plan == "mardi 10 novembre\n8:30 Vacuum")
    #expect(day.viewModel(language: "fr_FR").briefingText == "Une chose serait bien aujourd'hui : Vacuum.")
    #expect(service.requests.first?.instructions.contains("Write in French") == true)
}

// MARK: Calendar

@MainActor
@Test func withoutCalendarAccessTodayAsksToConnectTheCalendarInBothLanguages() async throws {
    let undecided = try Day(hour: 8, tasks: [], calendarAccess: FakePermissionProvider(status: .notDetermined))
    let refused = try Day(hour: 8, tasks: [], calendarAccess: FakePermissionProvider(status: .denied))
    let granted = try Day(hour: 8, tasks: [])

    let question = try #require(await undecided.open().calendar)
    let french = try #require(undecided.viewModel(language: "fr").calendar)

    #expect(question.text == "Tony doesn’t see your calendar yet, so he can’t plan around your meetings.")
    #expect(question.answer.title == "Connect calendar")
    #expect(question.dismiss.title == "Dismiss")
    #expect(french.answer.title == "Connecter le calendrier")
    #expect(french.dismiss.title == "Ignorer")
    #expect(await refused.open().calendar != nil)
    #expect(await granted.open().calendar == nil)
}

@MainActor
@Test func connectCalendarAsksThroughThePermissionSheetAndTheQuestionGoesOnceGranted() async throws {
    let calendar = FakePermissionProvider(status: .notDetermined, answer: .granted)
    let day = try Day(hour: 8, tasks: [], calendarAccess: calendar)
    let viewModel = await day.open()

    #expect(viewModel.calendar != nil)
    let asking = Task { await day.store.planAroundEvents() }
    await day.permissions.untilAsking()
    let asked = await calendar.requestCount
    await day.permissions.grant()
    await asking.value

    #expect(asked == 0)
    #expect(await calendar.requestCount == 1)
    #expect(viewModel.calendar == nil)
}

@MainActor
@Test func closingThePermissionSheetKeepsTheQuestion() async throws {
    let calendar = FakePermissionProvider(status: .notDetermined)
    let day = try Day(hour: 8, tasks: [], calendarAccess: calendar)
    let viewModel = await day.open()

    let asking = Task { await day.store.planAroundEvents() }
    await day.permissions.untilAsking()
    day.permissions.notNow()
    await asking.value

    #expect(await calendar.requestCount == 0)
    #expect(viewModel.calendar != nil)
}

@MainActor
@Test func dismissHidesTheCalendarQuestionUntilTomorrowEvenAfterARelaunch() async throws {
    let day = try Day(hour: 8, tasks: [], calendarAccess: FakePermissionProvider(status: .notDetermined))
    let viewModel = await day.open()

    try #require(viewModel.calendar).dismiss.action.execute()
    await day.store.settle()
    let hidden = viewModel.calendar
    day.clock.set(try Sample.november(10, hour: 21))
    let relaunched = try Day(hour: 21, tasks: [], repository: day.repository, calendarAccess: FakePermissionProvider(status: .notDetermined))
    let laterToday = await relaunched.open().calendar
    relaunched.clock.set(try Sample.november(11, hour: 8))
    let tomorrow = await relaunched.open().calendar

    #expect(hidden == nil)
    #expect(laterToday == nil)
    #expect(tomorrow != nil)
}

// MARK: Health

@MainActor
@Test func untilHealthIsAnsweredTodayOffersToPlanWithYourSleepInBothLanguages() async throws {
    let undecided = try Day(hour: 8, tasks: [], healthAccess: FakePermissionProvider(.health, status: .notDetermined))
    let answered = try Day(hour: 8, tasks: [])

    let card = try #require(await undecided.open().health)
    let french = try #require(undecided.viewModel(language: "fr").health)

    #expect(card.title == "Your energy")
    #expect(card.text == "Tony can plan around how you slept and how your days go. He reads sleep, workouts, heart rate at night and steps.")
    #expect(card.allow?.title == "Plan with your sleep")
    #expect(card.close?.title == "Close")
    #expect(french.title == "Ton énergie")
    #expect(french.text == "Tony peut planifier selon ton sommeil et le rythme de tes journées. Il lit ton sommeil, tes entraînements, ton rythme cardiaque la nuit et tes pas.")
    #expect(french.allow?.title == "Planifier avec ton sommeil")
    #expect(french.close?.title == "Fermer")
    #expect(await answered.open().health == nil)
}

@MainActor
@Test func planWithYourSleepAsksThroughTheHealthSheetAndTheCardGoesOnceAnswered() async throws {
    let health = FakePermissionProvider(.health, status: .notDetermined, answer: .granted)
    let day = try Day(hour: 8, tasks: [], healthAccess: health)
    let viewModel = await day.open()

    #expect(viewModel.health != nil)
    let asking = Task { await day.store.planWithSleep() }
    await day.permissions.untilAsking()
    let asked = await health.requestCount
    let sheetPermission = day.permissions.state.permission
    await day.permissions.grant()
    await asking.value

    #expect(asked == 0)
    #expect(sheetPermission == .health)
    #expect(await health.requestCount == 1)
    #expect(viewModel.health == nil)
}

@MainActor
@Test func closingTheHealthSheetKeepsTheCard() async throws {
    let health = FakePermissionProvider(.health, status: .notDetermined)
    let day = try Day(hour: 8, tasks: [], healthAccess: health)
    let viewModel = await day.open()

    let asking = Task { await day.store.planWithSleep() }
    await day.permissions.untilAsking()
    day.permissions.notNow()
    await asking.value

    #expect(await health.requestCount == 0)
    #expect(viewModel.health != nil)
}

@MainActor
@Test func theHealthCardsCloseHidesItForGoodEvenAfterARelaunch() async throws {
    let day = try Day(hour: 8, tasks: [], healthAccess: FakePermissionProvider(.health, status: .notDetermined))
    let viewModel = await day.open()

    let card = try #require(viewModel.health)
    try #require(card.close).action.execute()
    await day.store.settle()
    let hidden = viewModel.health
    day.clock.set(try Sample.november(12, hour: 8))
    let relaunched = try Day(hour: 8, tasks: [], repository: day.repository, healthAccess: FakePermissionProvider(.health, status: .notDetermined))
    relaunched.clock.set(try Sample.november(12, hour: 8))
    let later = await relaunched.open().health

    #expect(hidden == nil)
    #expect(later == nil)
}

// MARK: Adding a task

@MainActor
@Test func aTaskAddedFromTodayIsSavedAndPlanned() async throws {
    let day = try Day(hour: 8, tasks: [])
    let viewModel = await day.open()

    day.store.startAdding(id: UUID(), stepID: UUID(), now: day.clock.now)
    let editor = try #require(viewModel.editor)
    try #require(editor.composer).composer.text.onChange.execute("Laundry")
    try #require(viewModel.editor?.composer).composer.send.action.execute()
    await day.settleEditor()
    let form = try #require(viewModel.editor?.form)
    await day.store.saveEditor()

    #expect(editor.title == "New task")
    #expect(form.name.text == "Laundry")
    #expect(form.delete == nil)
    #expect(viewModel.editor == nil)
    #expect(await day.repository.savedTasks.map(\.name) == ["Laundry"])
    #expect(await day.repository.savedTasks.first?.steps.map(\.name) == ["Load", "Fold"])
    // Today's plan stays; the new task joins the next days.
    let laundry = try #require(await day.repository.savedTasks.first)
    #expect(viewModel.taskItems.isEmpty)
    #expect(day.store.state.planned?.week.days.dropFirst().contains { $0.plan.items.contains { $0.taskID == laundry.id } } == true)
}

// MARK: Yesterday

@MainActor
@Test func aNewDayWithUncheckedTasksShowsYesterdayAndNoPlanInBothLanguages() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Vacuum")])
    _ = await day.open()
    day.clock.set(try Sample.november(11, hour: 8))

    let english = await day.open()
    let french = day.viewModel(language: "fr_FR")
    let card = try #require(english.yesterday)

    #expect(String(english.headline.characters) == "Good morning")
    #expect(english.briefingText == "Before Tony plans today, 2 things from yesterday are still open.")
    #expect(english.timeline.isEmpty)
    #expect(card.title == "Yesterday")
    #expect(card.text == "Tick what got done.")
    #expect(card.items.map(\.title) == ["Plants", "Vacuum"])
    #expect(card.items.map(\.isOn) == [false, false])
    #expect(card.plan.title == "Plan today")
    #expect(french.briefingText == "Avant que Tony planifie aujourd’hui, 2 choses d’hier restent ouvertes.")
    #expect(french.yesterday?.plan.title == "Planifier aujourd’hui")
}

@MainActor
@Test func planTodayCountsTheTickedTasksAsDoneAndPlansTheDay() async throws {
    let plants = try Sample.task(1, "Plants")
    let vacuum = try Sample.task(2, "Vacuum")
    let day = try Day(hour: 8, tasks: [plants, vacuum])
    _ = await day.open()
    day.clock.set(try Sample.november(11, hour: 8))
    let viewModel = await day.open()

    try #require(viewModel.yesterday).items[0].onChange.execute(true)
    #expect(viewModel.yesterday?.items.map(\.isOn) == [true, false])
    await day.store.planToday()
    let yesterday = try Sample.november(10)

    #expect(viewModel.yesterday == nil)
    #expect(!viewModel.timeline.isEmpty)
    #expect(await day.repository.completions().contains { $0.taskID == plants.id && $0.stepID == nil && Sample.calendar.isDate($0.date, inSameDayAs: yesterday) })
    #expect(await !day.repository.completions().contains { $0.taskID == vacuum.id })
    // Plants was done yesterday, so only the vacuum is due today.
    #expect(viewModel.taskItems.map(\.title) == ["Vacuum"])
}

@MainActor
@Test func cancellingTheFormSavesNothing() async throws {
    let day = try Day(hour: 8, tasks: [])
    let viewModel = await day.open()

    day.store.startAdding(id: UUID(), stepID: UUID(), now: day.clock.now)
    try #require(viewModel.editor).cancel.action.execute()

    #expect(viewModel.editor == nil)
    #expect(await day.repository.savedTasks.isEmpty)
}

@MainActor
@Test func aTaskThatCannotBeSavedShowsAnAlert() async throws {
    let day = try Day(hour: 8, tasks: [])
    let viewModel = await day.open()
    day.store.startAdding(id: UUID(), stepID: UUID(), now: day.clock.now)
    day.store.edit(.sentenceChanged("Passport"))
    day.store.edit(.sentenceSent)
    await day.settleEditor()
    await day.repository.setFailsOnSave(true)

    await day.store.saveEditor()

    #expect(viewModel.alert?.title == "Your tasks could not be saved")
}

// MARK: Wording

@MainActor
@Test func theHeadlineUsesTheNameFromTheYouTab() async throws {
    let day = try Day(hour: 8, tasks: [])
    await day.repository.save(Preference(key: Preference.userNameKey, value: "Matteo", sourceSentence: "", date: day.clock.now))

    let english = await day.open()

    #expect(String(english.headline.characters) == "A free day, Matteo")
    #expect(String(day.viewModel(language: "fr_FR").headline.characters) == "Une journée libre, Matteo")
}

@MainActor
@Test func theHeadlineEmphasisesTheKindOfDayInBothLanguages() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])
    await day.repository.save(Preference(key: Preference.userNameKey, value: "Matteo", sourceSentence: "", date: day.clock.now))

    let english = await day.open().headline
    let french = day.viewModel(language: "fr_FR").headline

    func emphasised(_ headline: AttributedString) -> [String] {
        headline.runs.filter { $0.inlinePresentationIntent == .emphasized }.map { String(headline[$0.range].characters) }
    }
    #expect(emphasised(english) == ["light"])
    #expect(emphasised(french) == ["légère"])
}

@MainActor
@Test func theBriefingNamesTheTasksAndTheMeetingsInBothLanguages() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Vacuum")], meetings: try morningMeetings())

    let english = await day.open()
    let french = day.viewModel(language: "fr_FR")

    #expect(english.date == "Tuesday 10 November")
    #expect(String(english.headline.characters) == "A light day")
    #expect(english.briefingText == "2 things would be nice today: Plants and Vacuum. You have 3 meetings left today, the next at 10:00.")
    #expect(!english.timeline.contains { $0.id == "now" })
    #expect(english.taskItems[0].state == .now)
    #expect(english.taskItems[0].time == "8:00")
    #expect(english.taskItems[0].check?.title == "Mark Plants as done")
    #expect(french.date == "mardi 10 novembre")
    #expect(String(french.headline.characters) == "Une journée légère")
    #expect(french.briefingText == "2 choses seraient bien aujourd'hui : Plants et Vacuum. Il te reste 3 réunions aujourd'hui, la prochaine à 10:00.")
    #expect(french.events == ["10:00 – 10:20 Daily scrum", "10:20 – 10:40 Weekly sync", "10:40 – 11:00 Design review"])
}

@MainActor
@Test func oneTaskAndAnEmptyDayHaveTheirOwnSentences() async throws {
    let one = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])
    let none = try Day(hour: 8, tasks: [])

    #expect(await one.open().briefingText == "One thing would be nice today: Plants.")
    #expect(await none.open().briefingText == "Nothing needs you today. Enjoy it.")
    #expect(String(none.viewModel().headline.characters) == "A free day")
    #expect(none.viewModel().timeline.map(\.id) == ["now"])
}

@MainActor
@Test func todaysTasksShowTheirTimeOnlyInBothLanguages() async throws {
    let day = try Day(hour: 8, tasks: [try laundry(), try Sample.task(2, "Plants"), try Sample.task(3, "Vacuum")], meetings: try morningMeetings())

    let english = await day.open().taskItems
    let french = day.viewModel(language: "fr_FR").taskItems

    #expect(!english.isEmpty)
    #expect(english.allSatisfy { $0.reason == nil })
    #expect(french.allSatisfy { $0.reason == nil })
}

/// Laundry: load the washer, wait 45 minutes, then wash.
private func laundry() throws -> TonyTask {
    var laundry = try Sample.task(1, "Laundry")
    laundry.steps = [
        Step(id: try Sample.identifier(100), name: "Load", duration: 10 * 60, minimumGapToNextStep: 45 * 60),
        Step(id: try Sample.identifier(101), name: "Wash", duration: 10 * 60),
    ]
    return laundry
}

// MARK: Overdue

/// Vacuum was last done on 2 November, every 5 days: overdue. Plants was done yesterday.
@MainActor
private func dayWithVacuumOverdue(others: [TonyTask] = [], languageService: (any LanguageService)? = nil) async throws -> Day {
    let plants = try Sample.task(1, "Plants")
    let vacuum = try Sample.task(2, "Vacuum")
    let day = try Day(hour: 8, tasks: [plants, vacuum] + others, languageService: languageService)
    try await day.repository.save(try Sample.done(vacuum, day: 2))
    try await day.repository.save(try Sample.done(plants, day: 9))
    return day
}

@MainActor
@Test func anOverdueTaskIsAGoodOneForTodayInBothLanguages() async throws {
    let day = try await dayWithVacuumOverdue()
    _ = await day.open()
    // Later moves Vacuum away from now, so its line shows its own state.
    await day.store.postpone(try #require(try day.items().first))

    let english = try #require(day.viewModel().taskItems.first { $0.title == "Vacuum" })
    let french = try #require(day.viewModel(language: "fr_FR").taskItems.first { $0.title == "Vacuum" })

    #expect(english.reason == "Its turn today")
    #expect(english.state == .neglected)
    #expect(french.reason == "C'est son tour")
}

@MainActor
@Test func theBriefingSuggestsTheOverdueTaskInBothLanguages() async throws {
    let day = try await dayWithVacuumOverdue()

    let english = await day.open().briefingText
    let french = day.viewModel(language: "fr_FR").briefingText

    #expect(english.hasSuffix("Vacuum is a good one for today."))
    #expect(french.hasSuffix("Vacuum tombe bien aujourd'hui."))
}

@MainActor
@Test func theBriefingSaysAFewMoreWhenOtherTasksAreOverdueInBothLanguages() async throws {
    let gym = try Sample.task(3, "Gym")
    let day = try await dayWithVacuumOverdue(others: [gym])
    try await day.repository.save(try Sample.done(gym, day: 1))
    _ = await day.open()
    await day.store.refuse(try #require(try day.items().first { $0.taskID == gym.id }))

    let english = day.viewModel().briefingText
    let french = day.viewModel(language: "fr_FR").briefingText

    #expect(english.hasSuffix("Vacuum is a good one for today. A few more like it and you're back in rhythm."))
    #expect(french.hasSuffix("Vacuum tombe bien aujourd'hui. Encore quelques-unes comme ça et tu retrouves ton rythme."))
}

@MainActor
@Test func severalOverdueTasksTodayShareOneSentenceInBothLanguages() async throws {
    let gym = try Sample.task(3, "Gym")
    let day = try await dayWithVacuumOverdue(others: [gym])
    try await day.repository.save(try Sample.done(gym, day: 1))

    let english = await day.open()
    let french = day.viewModel(language: "fr_FR").briefingText

    // In the order of the plan.
    let names = english.taskItems.map(\.title)
    #expect(Set(names) == ["Vacuum", "Gym"])
    #expect(english.briefingText.hasSuffix("\(names[0]) and \(names[1]) are good ones for today."))
    #expect(french.hasSuffix("\(names[0]) et \(names[1]) tombent bien aujourd'hui."))
}

@MainActor
@Test func aTaskDueTodayButNotOverdueIsNotSuggested() async throws {
    // Plants was never done: neglected, but not overdue.
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])

    let viewModel = await day.open()

    #expect(viewModel.briefingText == "One thing would be nice today: Plants.")
    #expect(viewModel.taskItems.first?.reason == nil)
}

@MainActor
@Test func theModelReadsTheOverdueSentenceAfterThePlan() async throws {
    let service = FakeLanguageService(briefing: "Vacuum at 8:00.")
    let day = try await dayWithVacuumOverdue(languageService: service)

    _ = await day.open()

    let plan = try #require(service.requests.first?.plan)
    #expect(plan.hasSuffix("\nVacuum is a good one for today."))
    #expect(!plan.contains("since last time"))
}

// MARK: Add to today

/// Plants is due today; the gym was done yesterday, so it comes back on Saturday 14 November.
@MainActor
private func dayWithGymOnSaturday() async throws -> (day: Day, plants: TonyTask, gym: TonyTask) {
    let plants = try Sample.task(1, "Plants")
    let gym = try Sample.task(2, "Gym")
    let day = try Day(hour: 8, tasks: [plants, gym])
    try await day.repository.save(try Sample.done(gym, day: 9))
    return (day, plants, gym)
}

@MainActor
@Test func plusOffersANewTaskOrAnExistingOneInBothLanguages() async throws {
    let day = try Day(hour: 8, tasks: [])
    let english = await day.open()
    let french = day.viewModel(language: "fr_FR")

    #expect(english.add.items.map(\.title) == ["New task", "Add an existing task"])
    #expect(french.add.items.map(\.title) == ["Nouvelle tâche", "Ajouter une tâche existante"])
}

@MainActor
@Test func newTaskOpensTheComposer() async throws {
    let day = try Day(hour: 8, tasks: [])
    let viewModel = await day.open()

    viewModel.add.items[0].action.execute()

    #expect(viewModel.editor?.title == "New task")
}

@MainActor
@Test func addAnExistingTaskListsTheTasksNotPlannedTodayFirstWithTheirNextDay() async throws {
    let (day, _, _) = try await dayWithGymOnSaturday()
    let viewModel = await day.open()

    viewModel.add.items[1].action.execute()
    let sheet = try #require(viewModel.addExisting)

    #expect(sheet.title == "Add to today")
    #expect(sheet.sections.map(\.title) == ["Not planned today", "Already today"])
    #expect(sheet.sections.map { $0.rows.map(\.title) } == [["Gym"], ["Plants"]])
    #expect(sheet.sections[0].rows[0].chip?.title == "Saturday")
    #expect(sheet.sections[1].rows[0].chip?.title == "8:00")
    #expect(sheet.sections[0].rows[0].subtitle == "Every 5 days after last time")
}

@MainActor
@Test func addAnExistingTaskSpeaksFrench() async throws {
    let (day, _, _) = try await dayWithGymOnSaturday()
    await day.open().add.items[1].action.execute()

    let sheet = try #require(day.viewModel(language: "fr_FR").addExisting)

    #expect(sheet.title == "Ajouter à aujourd’hui")
    #expect(sheet.sections.map(\.title) == ["Pas prévues aujourd’hui", "Déjà aujourd’hui"])
    #expect(sheet.sections[0].rows[0].chip?.title == "samedi")
}

@MainActor
@Test func searchKeepsTheTasksWhoseNameMatchesIgnoringCaseAndAccents() async throws {
    let (day, _, _) = try await dayWithGymOnSaturday()
    let viewModel = await day.open()
    viewModel.add.items[1].action.execute()

    try #require(viewModel.addExisting).search.onChange.execute("GŸ")

    let sheet = try #require(viewModel.addExisting)
    #expect(sheet.search.text == "GŸ")
    #expect(sheet.sections.map(\.title) == ["Not planned today"])
    #expect(sheet.sections.flatMap(\.rows).map(\.title) == ["Gym"])
}

@MainActor
@Test func pickingATaskPutsItInTodayAndClosesTheSheet() async throws {
    let (day, _, gym) = try await dayWithGymOnSaturday()
    let viewModel = await day.open()
    viewModel.add.items[1].action.execute()

    let row = try #require(viewModel.addExisting?.sections.first?.rows.first)
    row.pick.action.execute()
    await day.store.settle()

    #expect(row.pick.title == "Add Gym to today")
    #expect(viewModel.addExisting == nil)
    #expect(viewModel.taskItems.map(\.title).contains("Gym"))
    // Today is extra: the gym stays on its usual later day too.
    #expect(day.store.state.planned?.week.days.dropFirst().contains { $0.plan.items.contains { $0.taskID == gym.id } } == true)
}

@MainActor
@Test func closingTheSheetAddsNothing() async throws {
    let (day, _, _) = try await dayWithGymOnSaturday()
    let viewModel = await day.open()
    let before = viewModel.taskItems.map(\.title)
    viewModel.add.items[1].action.execute()

    try #require(viewModel.addExisting).close.action.execute()

    #expect(viewModel.addExisting == nil)
    #expect(viewModel.taskItems.map(\.title) == before)
}

// MARK: Already done?

/// Adds the gym to today from the sheet, and returns its time in the timeline.
@MainActor
private func addGym(_ day: Day, _ viewModel: TodayViewModel) async throws -> String {
    viewModel.add.items[1].action.execute()
    try #require(viewModel.addExisting?.sections.first?.rows.first).pick.action.execute()
    await day.store.settle()
    return try #require(viewModel.taskItems.first { $0.title == "Gym" }?.time)
}

@MainActor
@Test func noQuestionBeforeATaskIsAdded() async throws {
    let (day, _, _) = try await dayWithGymOnSaturday()

    #expect(await day.open().alert == nil)
}

@MainActor
@Test func afterAddingATaskTonyAsksIfItIsAlreadyDone() async throws {
    let (day, _, _) = try await dayWithGymOnSaturday()
    let viewModel = await day.open()

    let time = try await addGym(day, viewModel)

    let question = try #require(viewModel.alert)
    #expect(question.title == "Already done?")
    #expect(question.message == "You added Gym to today, at \(time). Did you already do it?")
    #expect(question.actions.map(\.title) == ["Done"])
    #expect(question.dismiss.title == "Not yet")
}

@MainActor
@Test func theAlreadyDoneQuestionSpeaksFrench() async throws {
    let (day, _, _) = try await dayWithGymOnSaturday()
    let time = try await addGym(day, await day.open())

    let question = try #require(day.viewModel(language: "fr_FR").alert)

    #expect(question.title == "Déjà fait\u{202F}?")
    #expect(question.message == "Tu as ajouté Gym à aujourd’hui, à \(time). L’as-tu déjà fait\u{202F}?")
    #expect(question.actions.map(\.title) == ["Fait"])
    #expect(question.dismiss.title == "Pas encore")
}

@MainActor
@Test func doneCountsTheAddedTaskDoneNowAndTakesItOffThePlan() async throws {
    let (day, _, gym) = try await dayWithGymOnSaturday()
    let viewModel = await day.open()
    _ = try await addGym(day, viewModel)

    try #require(viewModel.alert?.actions.first).action.execute()
    await day.store.settle()

    let now = try Sample.november(10, hour: 8)
    let completions = await day.repository.completions()
    #expect(completions.contains { $0.taskID == gym.id && $0.stepID == nil && $0.outcome == .done && $0.date == now })
    #expect(try day.items().contains { $0.taskID == gym.id } == false)
    #expect(viewModel.alert == nil)
}

@MainActor
@Test func notYetKeepsTheAddedTaskPlanned() async throws {
    let (day, _, gym) = try await dayWithGymOnSaturday()
    let viewModel = await day.open()
    _ = try await addGym(day, viewModel)

    try #require(viewModel.alert).dismiss.action.execute()

    #expect(viewModel.alert == nil)
    #expect(try day.items().contains { $0.taskID == gym.id })
    let today = try Sample.november(10)
    #expect(await day.repository.completions().contains { $0.taskID == gym.id && $0.date >= today } == false)
}

@MainActor
@Test func theQuestionGoesOnceTheAddedTaskIsCheckedInTheTimeline() async throws {
    let (day, _, gym) = try await dayWithGymOnSaturday()
    let viewModel = await day.open()
    _ = try await addGym(day, viewModel)

    let item = try #require(try day.items().first { $0.taskID == gym.id })
    await day.store.check(item)

    #expect(viewModel.alert == nil)
}

// MARK: Next days

extension AgendaItemDataModel {
    /// A row as "title · detail".
    fileprivate var summary: String? {
        switch self {
        case .task(let task): ([task.title] + [task.time, task.reason].compactMap(\.self).filter { !$0.isEmpty }).joined(separator: " · ")
        case .event(let event): "\(event.title) · \(event.time)"
        case .nothingPlanned(let title, let detail): "\(title) · \(detail)"
        default: nil
        }
    }
}

@MainActor
@Test func todayIsDatedOnTheLeftOfItsDayInBothLanguages() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])
    let english = await day.open()
    let french = day.viewModel(language: "fr_FR")

    #expect(english.today == AgendaDateDataModel(weekday: "TUE", day: "10", accessibilityLabel: "Tuesday 10 November"))
    #expect(french.today == AgendaDateDataModel(weekday: "MAR.", day: "10", accessibilityLabel: "mardi 10 novembre"))
}

@MainActor
@Test func nextDaysListTheSixDaysAfterTodayEachTaskWithItsTimeOnly() async throws {
    let (day, _, _) = try await dayWithGymOnSaturday()
    let viewModel = await day.open()

    #expect(viewModel.nextDays.map(\.date.weekday) == ["WED", "THU", "FRI", "SAT", "SUN", "MON"])
    #expect(viewModel.nextDays.map(\.date.day) == ["11", "12", "13", "14", "15", "16"])
    #expect(viewModel.nextDays.map { $0.items.compactMap(\.summary) } == [
        ["Nothing planned · Rest day"],
        ["Nothing planned · Rest day"],
        ["Nothing planned · Rest day"],
        ["Gym · 7:00"],
        ["Plants · 7:00"],
        ["Nothing planned · Rest day"],
    ])
}

@MainActor
@Test func nextDaysSpeakFrench() async throws {
    let (day, _, _) = try await dayWithGymOnSaturday()
    _ = await day.open()

    let french = day.viewModel(language: "fr_FR")

    #expect(french.nextDays.first?.date.weekday == "MER.")
    #expect(french.nextDays.first?.items.compactMap(\.summary) == ["Rien de prévu · Jour de repos"])
    #expect(french.nextDays.dropFirst(3).first?.items.compactMap(\.summary) == ["Gym · 7:00"])
}

@MainActor
@Test func aDayWithSeveralTasksListsEachOnceWithItsTimeAndNoCheck() async throws {
    let plants = try Sample.task(1, "Plants")
    let gym = try Sample.task(2, "Gym")
    let day = try Day(hour: 8, tasks: [plants, gym])
    try await day.repository.save(try Sample.done(plants, day: 9))
    try await day.repository.save(try Sample.done(gym, day: 9))

    let viewModel = await day.open()
    let saturday = try #require(viewModel.nextDays.first { $0.date.weekday == "SAT" })

    #expect(saturday.items.compactMap(\.summary) == ["Plants · 7:00", "Gym · 7:30"])
    #expect(saturday.items.allSatisfy { if case .task(let task) = $0 { task.check == nil && task.time != nil } else { false } })
}

@MainActor
@Test func nextDaysShowTheirMeetingsInTimeOrderAndTodaysBriefingCountsOnlyTodays() async throws {
    let plants = try Sample.task(1, "Plants")
    let blue = CalendarEvent.Colour(red: 0.1, green: 0.7, blue: 0.97)
    let early = CalendarEvent(interval: DateInterval(start: try Sample.november(14, hour: 7), duration: 1800), title: "Early call", calendarColour: blue)
    let late = CalendarEvent(interval: DateInterval(start: try Sample.november(14, hour: 21), duration: 1800), title: "Late call")
    let day = try Day(hour: 8, tasks: [plants], meetings: [late, early])
    try await day.repository.save(try Sample.done(plants, day: 9))

    let viewModel = await day.open()
    let saturday = try #require(viewModel.nextDays.first { $0.date.weekday == "SAT" })

    #expect(saturday.items.compactMap(\.summary) == ["Early call · 7:00 – 7:30", "Plants · 7:30", "Late call · 21:00 – 21:30"])
    let colours = saturday.items.map { item -> CalendarColour? in
        if case .event(let event) = item { event.colour } else { nil }
    }
    #expect(colours == [CalendarColour(red: 0.1, green: 0.7, blue: 0.97), nil, nil])
    #expect(viewModel.events.isEmpty)
    #expect(viewModel.briefingText == "Nothing needs you today. Enjoy it.")
}

@MainActor
@Test func noNextDaysWhileYesterdaysListWaits() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])
    _ = await day.open()
    day.clock.set(try Sample.november(11, hour: 8))

    let viewModel = await day.open()

    #expect(viewModel.yesterday != nil)
    #expect(viewModel.nextDays.isEmpty)
}

// MARK: Charge

@MainActor
@Test func withTheChargeFlagEachTaskShowsItsForecastChargeNextToItsTime() async throws {
    let tasks = [try Sample.task(1, "Plants"), try Sample.task(2, "Gym")]
    let shown = try Day(hour: 8, tasks: tasks, flags: FeatureFlags(showsCharge: true))
    let hidden = try Day(hour: 8, tasks: tasks)

    let withCharge = await shown.open()
    let withoutCharge = await hidden.open()
    let gym = try #require(try shown.items().last?.charge)
    let percent = (gym / 100).formatted(.percent.precision(.fractionLength(0)).locale(Locale(identifier: "en_GB")))

    let time = try #require(withoutCharge.taskItems.last?.time)
    #expect(withCharge.taskItems.last?.time == "\(time) · \(percent)")
    #expect(withCharge.taskItems.first?.time?.hasPrefix("8:00 · ") == true)
    #expect(withCharge.taskItems.first?.time?.hasSuffix("%") == true)
    #expect(withoutCharge.taskItems.first?.time == "8:00")
}

@MainActor
@Test func withTheChargeFlagEachMeetingShowsItsForecastChargeAfterItsTimes() async throws {
    let shown = try Day(hour: 8, tasks: [], meetings: try morningMeetings(), flags: FeatureFlags(showsCharge: true))

    let events = await shown.open().events

    #expect(events.count == 3)
    #expect(events.allSatisfy { $0.hasPrefix("10:") && $0.contains("% ") })
    #expect(events.first?.hasPrefix("10:00 – 10:20 · ") == true)
}

@MainActor
@Test func withTheChargeFlagTheChargeShowsEveryFourWakingHoursWithNothingPlanned() async throws {
    let shown = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")], flags: FeatureFlags(showsCharge: true))
    let hidden = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])

    // Up at 7:00, in bed at 23:00; Plants takes 8:00, so the stretch from 8:00 to 12:00 is not empty.
    #expect(await shown.open().charges == ["12:00", "16:00", "20:00"])
    #expect(await hidden.open().charges.isEmpty)
}

@MainActor
@Test func withTheChargeFlagEachTaskNotOnTodaySaysWhy() async throws {
    let plants = try Sample.task(1, "Plants")
    let gym = try Sample.task(2, "Gym")
    let shown = try Day(hour: 8, tasks: [plants, gym], flags: FeatureFlags(showsCharge: true))
    try await shown.repository.save(try Sample.done(gym, day: 9))
    let hidden = try Day(hour: 8, tasks: [plants, gym])

    let lines = await shown.open().whyNotToday

    #expect(lines == ["Gym: not due today"])
    #expect(await hidden.open().whyNotToday.isEmpty)
}

@MainActor
@Test func withTheChargeFlagEachTaskOnTodaySaysWhyItIsThere() async throws {
    let tasks = [try Sample.task(1, "Plants"), try Sample.task(2, "Vacuum")]
    let shown = try Day(hour: 8, tasks: tasks, flags: FeatureFlags(showsCharge: true))
    let hidden = try Day(hour: 8, tasks: tasks)

    let lines = await shown.open().whyToday

    #expect(lines == ["8:00 Plants: the first moment that fits", "8:30 Vacuum: the first moment that fits"])
    #expect(await hidden.open().whyToday.isEmpty)
}

@Test func theChargeShowsOnlyInDebugBuilds() {
    #if DEBUG
    #expect(FeatureFlags.local.showsCharge)
    #else
    #expect(!FeatureFlags.local.showsCharge)
    #endif
}

// MARK: Day modes

@MainActor
@Test func theDayMenuOffersSkipTodayAndKeepTodayLighterInBothLanguages() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])
    let english = await day.open().dayMenu
    let french = day.viewModel(language: "fr_FR").dayMenu

    #expect(english.title == "Day options")
    #expect(english.items.map(\.button.title) == ["Skip today", "Keep today lighter"])
    #expect(english.items.map(\.button.systemImage) == ["pause", "circle.lefthalf.filled"])
    #expect(english.items.allSatisfy { !$0.isChecked })
    #expect(french.title == "Options de la journée")
    #expect(french.items.map(\.button.title) == ["Sauter la journée", "Alléger la journée"])
}

@MainActor
@Test func noModeLineWhileNoModeIsOn() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])

    #expect(await day.open().modeLine == nil)
}

@MainActor
@Test func skipTodayShowsItsLineAndHeadlineAndUndoBringsThePlanBack() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Vacuum")])
    let viewModel = await day.open()
    let before = viewModel.taskItems.map(\.title)

    viewModel.dayMenu.items[0].button.action.execute()
    await day.store.settle()

    #expect(viewModel.taskItems.isEmpty)
    #expect(String(viewModel.headline.characters) == "A day off")
    #expect(viewModel.modeLine?.text == "Skip today is on.")
    #expect(viewModel.dayMenu.items.map(\.isChecked) == [true, false])
    let undo = try #require(viewModel.modeLine?.undo)
    #expect(undo.title == "Undo")

    undo.action.execute()
    await day.store.settle()

    #expect(viewModel.modeLine == nil)
    #expect(viewModel.taskItems.map(\.title) == before)
}

@MainActor
@Test func keepTodayLighterSpeaksBothLanguages() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])
    let english = await day.open()
    let french = day.viewModel(language: "fr_FR")

    await day.store.setMode(.lighter)

    func emphasised(_ headline: AttributedString) -> [String] {
        headline.runs.filter { $0.inlinePresentationIntent == .emphasized }.map { String(headline[$0.range].characters) }
    }
    #expect(String(english.headline.characters) == "A lighter day")
    #expect(emphasised(english.headline) == ["lighter"])
    #expect(english.modeLine?.text == "Keep today lighter is on.")
    #expect(String(french.headline.characters) == "Une journée plus légère")
    #expect(emphasised(french.headline) == ["plus légère"])
    #expect(french.modeLine?.text == "La journée est allégée.")
    #expect(french.modeLine?.undo.title == "Annuler")
}

@MainActor
@Test func skipTodaySpeaksFrench() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])
    let french = day.viewModel(language: "fr_FR")
    await french.load()

    await day.store.setMode(.skip)

    #expect(String(french.headline.characters) == "Une journée de pause")
    #expect(french.modeLine?.text == "La journée est sautée.")
}

@MainActor
@Test func tappingTheModeThatIsOnUndoesIt() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])
    let viewModel = await day.open()
    await day.store.setMode(.lighter)
    #expect(viewModel.dayMenu.items.map(\.isChecked) == [false, true])

    viewModel.dayMenu.items[1].button.action.execute()
    await day.store.settle()

    #expect(viewModel.modeLine == nil)
    #expect(viewModel.dayMenu.items.allSatisfy { !$0.isChecked })
}

@MainActor
@Test func tappingTheOtherModeSwapsThem() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])
    let viewModel = await day.open()
    await day.store.setMode(.skip)

    viewModel.dayMenu.items[1].button.action.execute()
    await day.store.settle()

    #expect(viewModel.dayMenu.items.map(\.isChecked) == [false, true])
    #expect(viewModel.modeLine?.text == "Keep today lighter is on.")
}

// MARK: Energy in the briefing

/// Meetings back to back from 9:00 to 22:00.
private func heavyMorning() throws -> [CalendarEvent] {
    try (9..<22).map { CalendarEvent(interval: DateInterval(start: try Sample.november(10, hour: $0), duration: 3600), title: "Meeting \($0)") }
}

@MainActor
@Test func theBriefingSaysWhichTaskMovedForEnergyAndToWhichDayInBothLanguages() async throws {
    var vacuum = try Sample.task(1, "Vacuum")
    vacuum.effort = Effort(physical: .hard, mental: .none, feeling: .neutral)
    let day = try Day(hour: 8, tasks: [vacuum], meetings: try heavyMorning())
    let english = await day.open()
    let french = day.viewModel(language: "fr_FR")

    let planned = try #require(day.store.state.planned)
    #expect(planned.plan.movedForEnergy == [vacuum.id])
    let later = try #require(planned.week.days.first { $0.plan.items.contains { $0.taskID == vacuum.id } })
    func weekday(_ language: String) -> String {
        later.date.formatted(Date.FormatStyle(timeZone: Sample.calendar.timeZone).weekday(.wide).locale(Locale(identifier: language)))
    }
    #expect(english.briefingText.hasSuffix("Vacuum moves to \(weekday("en_GB")) to save your energy."))
    #expect(french.briefingText.hasSuffix("Vacuum passe à \(weekday("fr_FR")) pour garder ton énergie."))
}

@MainActor
@Test func theBriefingSaysNothingAboutEnergyWhenItChangedNothing() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])

    let viewModel = await day.open()

    #expect(!viewModel.briefingText.contains("energy"))
}

// MARK: Rest question

/// A floor high enough that the evening task gets a rest proposal before it.
private func tired() throws -> PlannerConfiguration {
    var configuration = try PlannerConfiguration.bundled()
    configuration.energy.minimumChargePercent = 95
    configuration.energy.minimumBedtimeChargePercent = 105
    return configuration
}

/// A task of no effort due today, in the evening.
private func taxReturn() throws -> TonyTask {
    var task = try Sample.task(1, "Tax return", kind: .oneTime, cadence: nil, mustHappenBy: try Sample.november(10))
    task.requirements.windows = [.evening]
    task.effort = Effort(physical: .none, mental: .none, feeling: .neutral)
    return task
}

/// A tired day off work with the tax return in the evening: the time before it is free, so a rest can go there.
@MainActor
private func tiredDayOff(language: String = "en_GB") async throws -> Day {
    let day = try Day(hour: 8, tasks: [try taxReturn()], language: language, configuration: try tired())
    var routine = Routine.standard
    routine.homeDays = []
    try await day.repository.save(routine)
    return day
}

@MainActor
@Test func theRestQuestionShowsWhereTheRestWouldGoInBothLanguages() async throws {
    let day = try await tiredDayOff()
    let english = await day.open()
    let french = day.viewModel(language: "fr_FR")

    #expect(english.outline.suffix(2) == ["?", "Tax return"])
    let question = try #require(english.questions.first)
    #expect(question.text == "A 20 min nap before Tax return? Tony thinks it will feel easier after.")
    #expect(question.answer.title == "Add")
    #expect(question.dismiss.title == "Dismiss")
    let frenchQuestion = try #require(french.questions.first)
    #expect(frenchQuestion.text == "Une sieste de 20 min avant Tax return ? Tony pense que ce sera plus facile après.")
    #expect(frenchQuestion.answer.title == "Ajouter")
    #expect(frenchQuestion.dismiss.title == "Ignorer")
}

@MainActor
@Test func theBriefingNamesTheRestWhenOneIsProposedInBothLanguages() async throws {
    let day = try await tiredDayOff()
    let english = await day.open()
    let french = day.viewModel(language: "fr_FR")

    #expect(english.briefingText.hasSuffix("A short nap before Tax return would save your energy."))
    #expect(french.briefingText.hasSuffix("Une petite sieste avant Tax return garderait ton énergie."))
}

@MainActor
@Test func addPutsANapInTheTimelineInPlaceOfTheQuestion() async throws {
    let day = try await tiredDayOff()
    let viewModel = await day.open()

    try #require(viewModel.questions.first).answer.action.execute()
    await day.store.settle()

    #expect(viewModel.questions.isEmpty)
    #expect(viewModel.outline.suffix(2) == ["Nap", "Tax return"])
}

@MainActor
@Test func theNapIsNamedInTheUsersLanguage() async throws {
    let day = try await tiredDayOff(language: "fr_FR")
    let viewModel = await day.open(language: "fr_FR")

    try #require(viewModel.questions.first).answer.action.execute()
    await day.store.settle()

    #expect(viewModel.taskItems.map(\.title).contains("Sieste"))
}

@MainActor
@Test func dismissingTheRestQuestionHidesItAndKeepsTheTask() async throws {
    let day = try await tiredDayOff()
    let viewModel = await day.open()
    let time = viewModel.taskItems.last?.time

    try #require(viewModel.questions.first).dismiss.action.execute()
    await day.store.settle()

    #expect(viewModel.questions.isEmpty)
    #expect(viewModel.taskItems.map(\.title) == ["Tax return"])
    #expect(viewModel.taskItems.last?.time == time)
}

// MARK: Moving

@MainActor
@Test func eachTaskCanBeMovedEarlierOrLaterInBothLanguages() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])
    let english = await day.open()
    let french = day.viewModel(language: "fr_FR")

    let item = try #require(english.taskItems.first)
    #expect(item.moveEarlier?.title == "Move earlier")
    #expect(item.moveLater?.title == "Move later")
    #expect(french.taskItems.first?.moveEarlier?.title == "Déplacer plus tôt")
    #expect(french.taskItems.first?.moveLater?.title == "Déplacer plus tard")
}

@MainActor
@Test func onlyTasksCanBeMoved() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Vacuum")], meetings: try morningMeetings())
    let viewModel = await day.open()

    #expect(viewModel.timeline.filter(\.isMovable).map(\.id) == viewModel.taskItemIDs)
    #expect(viewModel.timeline.contains { !$0.isMovable })
}

@MainActor
@Test func movingATaskDownStartsItRightAfterTheEntryAboveIt() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Vacuum")], meetings: try morningMeetings())
    let viewModel = await day.open()

    try viewModel.move("Plants", below: "Design review")
    await day.store.settle()

    #expect(viewModel.taskItems.first { $0.title == "Plants" }?.time == "11:00")
    #expect(viewModel.outline.firstIndex(of: "Plants") == (viewModel.outline.firstIndex(of: "Design review") ?? 0) + 1)
}

@MainActor
@Test func movingATaskUpStartsItRightAfterTheEntryAboveIt() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Vacuum")], meetings: try morningMeetings())
    let viewModel = await day.open()
    try viewModel.move("Plants", below: "Design review")
    await day.store.settle()
    let vacuumEnd = try #require(try day.items().first { $0.taskID == (try Sample.identifier(2)) }).interval.end

    try viewModel.move("Plants", below: "Vacuum")
    await day.store.settle()

    #expect(viewModel.taskItems.first { $0.title == "Plants" }?.time == vacuumEnd.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "en_GB"), timeZone: Sample.calendar.timeZone)))
    #expect(viewModel.outline.firstIndex(of: "Plants") == (viewModel.outline.firstIndex(of: "Vacuum") ?? 0) + 1)
}

@MainActor
@Test func movingATaskToTheTopStartsItNow() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")], meetings: try morningMeetings())
    let viewModel = await day.open()
    try viewModel.move("Plants", below: "Design review")
    await day.store.settle()

    try viewModel.startDragging("Plants")
    try #require(viewModel.dropSpots.first).drop.execute()
    await day.store.settle()

    #expect(viewModel.taskItems.first?.state == .now)
    #expect(viewModel.taskItems.first?.time == "8:00")
}

@MainActor
@Test func moveLaterMovesTheTaskToTheNextFreeSlot() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])
    let viewModel = await day.open()
    let before = viewModel.taskItems.first?.state

    try #require(viewModel.taskItems.first?.moveLater).action.execute()
    await day.store.settle()

    #expect(viewModel.taskItems.first?.state == .neglected)
    #expect(viewModel.taskItems.first?.time == "8:30")
    #expect(before == .now)
}

// MARK: Planning ahead

extension TodayViewModel {
    fileprivate func nextDay(_ weekday: String) throws -> NextDay {
        try #require(nextDays.first { $0.date.weekday == weekday })
    }

    fileprivate func laterTask(_ title: String, on weekday: String) throws -> AgendaItemDataModel.TaskItem {
        let tasks = try nextDay(weekday).items.compactMap { item in
            if case .task(let task) = item { task } else { nil }
        }
        return try #require(tasks.first { $0.title == title })
    }

    /// A day's entries in order: a task by its title, a meeting by its title, a drop spot as "spot", now as "now".
    fileprivate static func outline(_ entries: [TimelineEntry]) -> [String] {
        entries.compactMap { entry in
            switch entry.item {
            case .task(let item): item.title
            case .event(let event): event.title
            case .now: "now"
            case .nothingPlanned(let title, _): title
            case .dropSpot: "spot"
            default: nil
            }
        }
    }

    fileprivate func outline(of weekday: String) throws -> [String] {
        Self.outline(try nextDay(weekday).entries)
    }

    fileprivate var todayOutline: [String] {
        Self.outline(timeline)
    }

    /// Every drop spot on today and the next days.
    fileprivate var dropSpots: [DropSpotDataModel] {
        (timeline + nextDays.flatMap(\.entries)).compactMap { entry in
            if case .dropSpot(let spot) = entry.item { spot } else { nil }
        }
    }

    /// Starts dragging the task with this title, on today or, with `weekday`, on that later day.
    fileprivate func startDragging(_ title: String, on weekday: String? = nil) throws {
        let entries = try weekday.map { try nextDay($0).entries } ?? timeline
        let entry = try #require(entries.first { if case .task(let item) = $0.item { item.title == title } else { false } })
        startDrag.execute(entry.id)
    }

    /// Drops the dragged task on the spot just below the entry named `above`, on today or, with `weekday`, on that later day.
    fileprivate func drop(below above: String, on weekday: String? = nil) throws {
        let names = try weekday.map { try outline(of: $0) } ?? todayOutline
        let entries = try weekday.map { try nextDay($0).entries.filter { Self.outline([$0]).count == 1 } } ?? timeline.filter { Self.outline([$0]).count == 1 }
        let index = try #require(names.firstIndex(of: above))
        try #require(names.indices.contains(index + 1) && names[index + 1] == "spot")
        guard case .dropSpot(let spot) = entries[index + 1].item else { return }
        spot.drop.execute()
    }
}

private func time(_ date: Date, language: String = "en_GB") -> String {
    date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: language), timeZone: Sample.calendar.timeZone))
}

@MainActor
@Test func eachTaskOnALaterDayShowsItsPlannedTimeInBothLanguages() async throws {
    let (day, _, gym) = try await dayWithGymOnSaturday()
    let english = await day.open()
    let french = day.viewModel(language: "fr_FR")
    let saturday = try #require(day.store.state.planned).week.days[4]
    let start = try #require(saturday.plan.items.first { $0.taskID == gym.id }).interval.start

    #expect(try english.laterTask("Gym", on: "SAT").time == time(start))
    #expect(try french.laterTask("Gym", on: "SAM.").time == time(start, language: "fr_FR"))
}

@MainActor
@Test func aLaterDayTaskOffersNotThatDayInBothLanguages() async throws {
    let (day, _, _) = try await dayWithGymOnSaturday()
    let english = await day.open()
    let french = day.viewModel(language: "fr_FR")

    #expect(try english.laterTask("Gym", on: "SAT").actions.map(\.title) == ["Not that day"])
    #expect(try french.laterTask("Gym", on: "SAM.").actions.map(\.title) == ["Pas ce jour-là"])
}

@MainActor
@Test func aLaterDayTaskWithADeadlineOffersNoNotThatDay() async throws {
    let passport = try Sample.task(1, "Passport", kind: .oneTime, cadence: nil, mustHappenBy: try Sample.november(14))
    let day = try Day(hour: 8, tasks: [passport])
    let viewModel = await day.open()
    let item = try #require(try day.items().first { $0.taskID == passport.id })
    await day.store.move(item, to: try Sample.november(12, hour: 18))

    #expect(try viewModel.laterTask("Passport", on: "THU").actions.isEmpty)
}

@MainActor
@Test func notThatDayMovesTheTaskToItsNextGoodDay() async throws {
    let (day, _, _) = try await dayWithGymOnSaturday()
    let viewModel = await day.open()

    try #require(try viewModel.laterTask("Gym", on: "SAT").actions.first).action.execute()
    await day.store.settle()

    #expect(try !viewModel.outline(of: "SAT").contains("Gym"))
    #expect(try viewModel.outline(of: "SUN").contains("Gym"))
}

@MainActor
@Test func aLaterDayTaskCanBeMovedEarlierOrLaterInBothLanguages() async throws {
    let (day, _, _) = try await dayWithGymOnSaturday()
    let english = await day.open()
    let french = day.viewModel(language: "fr_FR")

    #expect(try english.laterTask("Gym", on: "SAT").moveEarlier?.title == "Move earlier")
    #expect(try english.laterTask("Gym", on: "SAT").moveLater?.title == "Move later")
    #expect(try french.laterTask("Gym", on: "SAM.").moveEarlier?.title == "Déplacer plus tôt")
    #expect(try french.laterTask("Gym", on: "SAM.").moveLater?.title == "Déplacer plus tard")
}

@MainActor
@Test func moveLaterOnALaterDayMovesTheTaskToTheNextFreeSlotThatDay() async throws {
    let (day, _, _) = try await dayWithGymOnSaturday()
    let viewModel = await day.open()
    let before = try #require(try viewModel.laterTask("Gym", on: "SAT").time)

    try #require(try viewModel.laterTask("Gym", on: "SAT").moveLater).action.execute()
    await day.store.settle()

    #expect(try viewModel.laterTask("Gym", on: "SAT").time != before)
    #expect(try viewModel.laterTask("Gym", on: "SAT").time == "7:30")
}

@MainActor
@Test func noDropSpotsWhileNothingIsDragged() async throws {
    let (day, _, _) = try await dayWithGymOnSaturday()
    let viewModel = await day.open()

    #expect(viewModel.dropSpots.isEmpty)
}

@MainActor
@Test func draggingATaskShowsADropSpotWhereverItCanGoOnTodayAndTheNextDays() async throws {
    let gym = try Sample.task(2, "Gym")
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), gym], meetings: try morningMeetings())
    try await day.repository.save(try Sample.done(gym, day: 9))
    let viewModel = await day.open()

    try viewModel.startDragging("Plants")

    // Not on the meetings back to back, not next to the dragged task, where nothing would change, not on another task.
    #expect(viewModel.todayOutline == ["Plants", "Daily scrum", "Weekly sync", "Design review", "spot"])
    #expect(try viewModel.outline(of: "WED") == ["spot", "Nothing planned"])
    #expect(try viewModel.outline(of: "SAT") == ["Gym", "spot"])
}

@MainActor
@Test func noDropSpotAboveNow() async throws {
    let day = try Day(hour: 12, tasks: [try Sample.task(1, "Plants")], meetings: try morningMeetings())
    let viewModel = await day.open()

    try viewModel.startDragging("Plants")

    let now = try #require(viewModel.todayOutline.firstIndex { $0 == "now" || $0 == "Plants" })
    #expect(!viewModel.todayOutline[..<now].contains("spot"))
}

@MainActor
@Test func endingADragWithoutADropHidesTheDropSpots() async throws {
    let (day, _, _) = try await dayWithGymOnSaturday()
    let viewModel = await day.open()
    try viewModel.startDragging("Plants")
    #expect(!viewModel.dropSpots.isEmpty)

    viewModel.endDrag.execute()

    #expect(viewModel.dropSpots.isEmpty)
}

@MainActor
@Test func droppingATodayTaskOnALaterDayMovesItThereRightAfterTheEntryAbove() async throws {
    let (day, _, gym) = try await dayWithGymOnSaturday()
    let viewModel = await day.open()
    let saturday = try #require(day.store.state.planned).week.days[4]
    let gymEnd = try #require(saturday.plan.items.first { $0.taskID == gym.id }).interval.end

    try viewModel.startDragging("Plants")
    try viewModel.drop(below: "Gym", on: "SAT")
    await day.store.settle()

    #expect(!viewModel.taskItems.contains { $0.title == "Plants" })
    #expect(try viewModel.outline(of: "SAT") == ["Gym", "Plants"])
    #expect(try viewModel.laterTask("Plants", on: "SAT").time == time(gymEnd))
    #expect(viewModel.dropSpots.isEmpty)
}

@MainActor
@Test func droppingALaterDayTaskOnTodayMovesItThereRightAfterTheEntryAbove() async throws {
    let gym = try Sample.task(2, "Gym")
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), gym], meetings: try morningMeetings())
    try await day.repository.save(try Sample.done(gym, day: 9))
    let viewModel = await day.open()

    try viewModel.startDragging("Gym", on: "SAT")
    try viewModel.drop(below: "Design review")
    await day.store.settle()

    #expect(viewModel.taskItems.first { $0.title == "Gym" }?.time == "11:00")
    #expect(try !viewModel.outline(of: "SAT").contains("Gym"))
}

@MainActor
@Test func droppingATaskOnAnotherSpotOfItsLaterDayMovesItThere() async throws {
    let plants = try Sample.task(1, "Plants")
    let gym = try Sample.task(2, "Gym")
    let day = try Day(hour: 8, tasks: [plants, gym])
    try await day.repository.save(try Sample.done(plants, day: 9))
    try await day.repository.save(try Sample.done(gym, day: 9))
    let viewModel = await day.open()
    #expect(try viewModel.outline(of: "SAT") == ["Plants", "Gym"])

    try viewModel.startDragging("Plants", on: "SAT")
    try viewModel.drop(below: "Gym", on: "SAT")
    await day.store.settle()

    #expect(try viewModel.outline(of: "SAT") == ["Gym", "Plants"])
}

@MainActor
@Test func whileATaskIsDraggedEveryOtherTaskToComeIsASwapTarget() async throws {
    let gym = try Sample.task(2, "Gym")
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), gym, try Sample.task(3, "Vacuum")], meetings: try morningMeetings())
    try await day.repository.save(try Sample.done(gym, day: 9))
    let viewModel = await day.open()
    #expect(viewModel.taskItems.allSatisfy { $0.swap == nil })

    try viewModel.startDragging("Plants")

    #expect(viewModel.taskItems.filter { $0.swap != nil }.map(\.title) == ["Vacuum"])
    #expect(try viewModel.laterTask("Gym", on: "SAT").swap != nil)
}

@MainActor
@Test func droppingATaskOnAnotherTaskSwapsThemAcrossDays() async throws {
    let gym = try Sample.task(2, "Gym")
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), gym])
    try await day.repository.save(try Sample.done(gym, day: 9))
    let viewModel = await day.open()
    let plantsTime = try #require(viewModel.taskItems.first { $0.title == "Plants" }?.time)
    let gymTime = try #require(try viewModel.laterTask("Gym", on: "SAT").time)

    try viewModel.startDragging("Plants")
    try #require(try viewModel.laterTask("Gym", on: "SAT").swap).drop.execute()
    await day.store.settle()

    #expect(viewModel.taskItems.first { $0.title == "Gym" }?.time == plantsTime)
    #expect(try viewModel.laterTask("Plants", on: "SAT").time == gymTime)
    #expect(viewModel.dropSpots.isEmpty)
}
