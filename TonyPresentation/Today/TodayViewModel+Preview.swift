#if DEBUG
import Foundation
import TonyCore

extension TodayViewModel {
    /// A Today tab on in-memory sources at 8:00 today, for previews. The screen plans it when it appears.
    /// `justAdded` asks if the plants, as if just added, are already done.
    public static func preview(hasTasks: Bool = true, canAllowCalendar: Bool = false, canAllowHealth: Bool = false, failure: Bool = false, justAdded: Bool = false, isLighter: Bool = false) -> TodayViewModel {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        func time(_ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: today) ?? today
        }
        func step(_ name: String, minutes: Int, waitMinutes: Int = 0) -> Subtask {
            Subtask(id: UUID(), name: name, duration: TimeInterval(minutes * 60), minimumGapToNextStep: TimeInterval(waitMinutes * 60))
        }
        let created = calendar.date(byAdding: .day, value: -30, to: today) ?? today
        let plants = TonyTask(id: UUID(), name: "Water the plants", icon: "🪴", schedule: .repeating(.every(5, .day)), rank: 0, steps: [step("Water the plants", minutes: 15)], createdAt: created)
        let laundry = TonyTask(
            id: UUID(),
            name: "Laundry",
            icon: "🧺",
            schedule: .repeating(.every(1, .week)),
            rank: 1,
            steps: [step("Load", minutes: 10, waitMinutes: 45), step("Fold", minutes: 20)],
            createdAt: created
        )
        let gym = TonyTask(
            id: UUID(),
            name: "Gym",
            icon: "🏋️",
            schedule: .repeating(.every(1, .week)),
            rank: 2,
            requirements: Requirements(windows: [.evening]),
            steps: [step("Gym", minutes: 60)],
            createdAt: created
        )
        let lastWatered = calendar.date(byAdding: .day, value: -8, to: today) ?? today
        let wateredPlants = SchedulerTask(
            id: UUID(),
            taskID: plants.id,
            subtaskID: plants.steps[0].id,
            setID: UUID(),
            name: plants.name,
            icon: plants.icon,
            duration: plants.steps[0].duration,
            minimumGapToNextStep: 0,
            requirements: plants.requirements,
            effort: plants.effort,
            timing: .flexible(notBefore: nil, by: nil),
            scheduledAt: lastWatered,
            completedAt: lastWatered
        )
        let repository = PreviewRepository(
            tasks: hasTasks ? [plants, laundry, gym] : [],
            log: hasTasks ? [wateredPlants] : [],
            preferences: [Preference(key: Preference.userNameKey, value: "Matteo", sourceSentence: "", date: .now)]
        )
        let meetings = [(0, "Daily scrum"), (20, "Weekly sync"), (40, "Design review")].map { minute, title in
            CalendarEvent(interval: DateInterval(start: time(10, minute), duration: 20 * 60), title: title)
        }
        let now = time(8)
        let coordinator = SchedulerCoordinator(
            repository: repository,
            calendarSource: PreviewCalendarSource(events: meetings),
            weatherSource: PreviewWeatherSource(),
            healthSource: PreviewHealthSource(),
            calendar: calendar
        ) { now }
        let access: PermissionStatus = canAllowCalendar ? .notDetermined : .granted
        let store = TodayStore(
            coordinator: coordinator,
            permissions: PermissionStore(providers: [
                PreviewPermissionProvider(fixedStatus: access),
                PreviewPermissionProvider(permission: .health, fixedStatus: canAllowHealth ? .notDetermined : .granted),
                PreviewPermissionProvider(permission: .notifications, fixedStatus: .granted)
            ]) {},
            briefingWriter: BriefingWriter(service: nil),
            repository: repository,
            catalog: nil,
            calendar: calendar,
            locale: .current
        )
        if failure {
            store.state.failure = .answer
        }
        if justAdded {
            store.state.addedTaskID = plants.id
        }
        if isLighter {
            Task {
                await store.load()
                await store.setMode(.lighter)
            }
        }
        return TodayViewModel(store: store, context: PresentationContext(now: now, calendar: calendar, locale: .current))
    }
}
#endif
