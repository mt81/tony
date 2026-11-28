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
        meetings: [CalendarEvent] = [],
        calendarAccess: FakePermissionProvider = FakePermissionProvider(status: .granted),
        languageService: (any LanguageService)? = nil,
        language: String = "en_GB",
        flags: FeatureFlags = FeatureFlags(showsCharge: false)
    ) throws {
        let clock = TestClock(try Sample.november(10, hour: hour))
        self.clock = clock
        repository = FakeRepository(tasks: tasks)
        let coordinator = PlanCoordinator(
            repository: repository,
            calendarSource: FakeCalendarSource(events: meetings),
            weatherSource: FakeWeatherSource(),
            calendar: Sample.calendar
        ) { clock.now }
        let permissions = PermissionStore.fake(calendarAccess)
        self.permissions = permissions
        store = TodayStore(
            coordinator: coordinator,
            permissions: permissions,
            briefingWriter: BriefingWriter(service: languageService),
            repository: repository,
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

    fileprivate var taskItems: [TimelineItemDataModel.TaskItem] {
        timeline.compactMap { entry in
            if case .task(let item, _) = entry.item { item } else { nil }
        }
    }

    fileprivate var taskItemIDs: [String] {
        timeline.compactMap { entry in
            if case .task = entry.item { entry.id } else { nil }
        }
    }

    fileprivate var meetings: [String] {
        timeline.compactMap { entry in
            if case .meetings(let time, let title, let detail) = entry.item { "\(time) \(title) \(detail)" } else { nil }
        }
    }

    fileprivate var past: [TimelineItemDataModel.PastItem] {
        timeline.compactMap { entry in
            if case .past(let item) = entry.item { item } else { nil }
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
@Test func openingLaterKeepsTheMorningsPlanAndDimsTheMeetingsThatAreOver() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Vacuum")], meetings: try morningMeetings())

    let morning = await day.open()
    let morningItems = morning.taskItems
    let morningMeetings = morning.meetings
    day.clock.set(try Sample.november(10, hour: 14))
    let afternoon = await day.open()

    // Both fit before work: at a good charge, tasks keep their length.
    #expect(morningItems.map(\.time) == ["8:00", "8:30"])
    #expect(morningItems.map(\.now) == ["8:00 · a good moment to start", nil])
    #expect(morningMeetings == ["10:00 Daily scrum · Weekly sync · 1 more until 11:00"])
    // The morning's tasks, not done, wait without a time after the meetings that are over, just before now.
    #expect(afternoon.taskItems.map(\.title) == ["Plants", "Vacuum"])
    #expect(afternoon.taskItems.map(\.time) == [nil, nil])
    #expect(afternoon.taskItems.allSatisfy { $0.now == nil })
    #expect(afternoon.meetings.isEmpty)
    #expect(afternoon.past.map { "\($0.time) \($0.title)" } == ["10:00 Daily scrum", "10:20 Weekly sync", "10:40 Design review"])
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
    #expect(viewModel.taskItems.map(\.now) == [nil, "8:30 · a good moment to start"])
    #expect(viewModel.timeline.map(\.id) == viewModel.taskItemIDs)
}

@MainActor
@Test func aSingleMeetingShowsHowLongItLasts() async throws {
    let review = CalendarEvent(interval: DateInterval(start: try Sample.november(10, hour: 13), duration: 3600), title: "Planning review")
    let day = try Day(hour: 8, tasks: [], meetings: [review])

    #expect(await day.open().meetings == ["13:00 Planning review 1 hr"])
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
    #expect(viewModel.past.map(\.accessibilityLabel) == ["8:00, Plants, done"])
    #expect(day.viewModel(language: "fr_FR").past.map(\.accessibilityLabel) == ["8:00, Plants, fait"])
    #expect(await day.repository.completions().map(\.outcome) == [.done, .done])
}

@MainActor
@Test func theCheckButtonChecksItsItem() async throws {
    let day = try Day(hour: 8, tasks: [try Sample.task(1, "Plants")])
    let viewModel = await day.open()

    viewModel.taskItems[0].check.action.execute()
    // The button starts the store's work without waiting for it; sleeping lets that work run.
    while await day.repository.completions().count < 2 {
        try await Task.sleep(for: .milliseconds(10))
    }

    #expect(await day.repository.completions().map(\.outcome) == [.done, .done])
}

@MainActor
@Test func tilesTakeTheAreaColoursInTheOrderOfTheTasks() async throws {
    let tasks = try (1...7).map { try Sample.task($0, "Task \($0)") }
    let day = try Day(hour: 8, tasks: tasks)

    let viewModel = await day.open()

    #expect(viewModel.tiles.map(\.tile.colour) == [.yellow, .green, .blue, .orange, .teal, .indigo])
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
        8:00 Plants. The first moment that fits.
        8:30 Vacuum. The first moment that fits.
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
    #expect(service.requests.first?.plan == "mardi 10 novembre\n8:00 Plants. Le premier moment qui convient.\n8:30 Vacuum. Le premier moment qui convient.")
    #expect(service.requests.last?.plan == "mardi 10 novembre\n8:30 Vacuum. Le premier moment qui convient.")
    #expect(day.viewModel(language: "fr_FR").briefingText == "Une chose serait bien aujourd'hui : Vacuum.")
    #expect(service.requests.first?.instructions.contains("Write in French") == true)
}

// MARK: Calendar

@MainActor
@Test func withoutCalendarAccessTodayOffersToPlanAroundEvents() async throws {
    let undecided = try Day(hour: 8, tasks: [], calendarAccess: FakePermissionProvider(status: .notDetermined))
    let refused = try Day(hour: 8, tasks: [], calendarAccess: FakePermissionProvider(status: .denied))
    let granted = try Day(hour: 8, tasks: [])

    let card = try #require(await undecided.open().calendar)
    let french = undecided.viewModel(language: "fr").calendar

    #expect(card.allow?.title == "Plan around my events")
    #expect(card.text == "Tony doesn’t see your calendar yet, so he can’t plan around your meetings.")
    #expect(french?.allow?.title == "Planifier autour de mes événements")
    #expect(await refused.open().calendar?.allow != nil)
    #expect(await granted.open().calendar == nil)
}

@MainActor
@Test func planAroundMyEventsAsksThroughThePermissionSheetAndTheCardGoesOnceGranted() async throws {
    let calendar = FakePermissionProvider(status: .notDetermined, answer: .granted)
    let day = try Day(hour: 8, tasks: [], calendarAccess: calendar)
    let viewModel = await day.open()

    #expect(viewModel.calendar?.allow != nil)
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
@Test func closingThePermissionSheetKeepsTheCard() async throws {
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
    #expect(await day.repository.savedTasks.first?.steps.map(\.name) == ["Load", "Wash"])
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
    #expect(english.taskItems[0].now == "8:00 · a good moment to start")
    #expect(english.taskItems[0].reason == "The first moment that fits.")
    #expect(english.taskItems[0].check.title == "Mark Plants as done")
    #expect(french.date == "mardi 10 novembre")
    #expect(String(french.headline.characters) == "Une journée légère")
    #expect(french.briefingText == "2 choses seraient bien aujourd'hui : Plants et Vacuum. Il te reste 3 réunions aujourd'hui, la prochaine à 10:00.")
    #expect(french.meetings == ["10:00 Daily scrum · Weekly sync · 1 de plus jusqu'à 11:00"])
    #expect(french.taskItems[0].now == "8:00 · un bon moment pour commencer")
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
@Test func aNeglectedTaskSaysHowLongAndComesFirstInTheTiles() async throws {
    let plants = try Sample.task(1, "Plants")
    let vacuum = try Sample.task(2, "Vacuum")
    let gym = try Sample.task(3, "Gym", kind: .goal, cadence: .timesPerWeek(4))
    let day = try Day(hour: 8, tasks: [plants, vacuum, gym])
    try await day.repository.save(try Sample.done(vacuum, day: 2))
    try await day.repository.save(try Sample.done(plants, day: 9))

    let viewModel = await day.open()
    let item = try #require(viewModel.taskItems.first { $0.title == "Vacuum" })

    #expect(item.reason == "8 days since last time")
    #expect(item.isNeglected)
    #expect(viewModel.tiles.map(\.tile.title) == ["Vacuum", "Gym", "Plants"])
    #expect(viewModel.tiles.map(\.tile.detail) == ["8 days since last time", "0 of 4 this week", "In 4 days"])
    #expect(viewModel.tiles.map(\.tile.isNeglected) == [true, true, false])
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
    #expect(day.store.state.planned?.week.days.dropFirst().contains { $0.plan.items.contains { $0.taskID == gym.id } } == false)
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

extension TodayViewModel {
    fileprivate var days: [(time: String, title: String)] {
        nextDays.compactMap { entry in
            if case .day(let time, let title, _) = entry.item { (time, title) } else { nil }
        }
    }
}

@MainActor
@Test func nextDaysListTheSixDaysAfterTodayWithTheirTasks() async throws {
    let (day, _, _) = try await dayWithGymOnSaturday()
    let viewModel = await day.open()

    #expect(viewModel.nextDaysTitle == "Next days")
    #expect(viewModel.days.map(\.time) == ["Wednesday", "Thursday", "Friday", "Saturday", "Sunday", "Monday"])
    #expect(viewModel.days.map(\.title) == ["Nothing planned", "Nothing planned", "Nothing planned", "Gym", "Plants", "Nothing planned"])
    #expect(viewModel.nextDays.last.map { if case .day(_, _, let isLast) = $0.item { isLast } else { false } } == true)
}

@MainActor
@Test func nextDaysSpeakFrench() async throws {
    let (day, _, _) = try await dayWithGymOnSaturday()
    _ = await day.open()

    let french = day.viewModel(language: "fr_FR")

    #expect(french.nextDaysTitle == "Les jours suivants")
    #expect(french.days.first?.time == "mercredi")
    #expect(french.days.first?.title == "Rien de prévu")
}

@MainActor
@Test func aDayWithSeveralTasksJoinsTheirNames() async throws {
    let plants = try Sample.task(1, "Plants")
    let gym = try Sample.task(2, "Gym")
    let day = try Day(hour: 8, tasks: [plants, gym])
    try await day.repository.save(try Sample.done(plants, day: 9))
    try await day.repository.save(try Sample.done(gym, day: 9))

    let viewModel = await day.open()

    #expect(viewModel.days.first { $0.time == "Saturday" }?.title == "Plants · Gym")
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
    #expect(withCharge.taskItems.first?.now?.hasPrefix("8:00 · ") == true)
    #expect(withCharge.taskItems.first?.now?.hasSuffix("% · a good moment to start") == true)
    #expect(withoutCharge.taskItems.first?.now == "8:00 · a good moment to start")
}

@Test func theChargeShowsOnlyInDebugBuilds() {
    #if DEBUG
    #expect(FeatureFlags.local.showsCharge)
    #else
    #expect(!FeatureFlags.local.showsCharge)
    #endif
}
