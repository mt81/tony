import Foundation
import TonyCore
import TonyUIModels

extension TodayViewModel {
    /// Each mode turns on, in place of the other; the one on is checked and turns off.
    static func dayMenu(_ state: TodayState, context: PresentationContext, store: TodayStore) -> MenuDataModel {
        let locale = context.locale
        let current = state.planned?.mode
        let isPlanned = state.planned.map { $0.unchecked.isEmpty } ?? false
        func item(_ mode: DayMode, title: String, systemImage: String) -> MenuDataModel.Item {
            let isChecked = current == mode
            return MenuDataModel.Item(
                button: ButtonDataModel(
                    title: title,
                    systemImage: systemImage,
                    isEnabled: isPlanned,
                    accessibilityIdentifier: "dayMode-\(mode.rawValue)",
                    action: setMode(isChecked ? nil : mode, store: store)
                ),
                isChecked: isChecked
            )
        }
        return MenuDataModel(
            title: localized("Day options", locale),
            systemImage: "ellipsis",
            items: [
                item(.skip, title: localized("Skip today", locale), systemImage: "pause"),
                item(.lighter, title: localized("Keep today lighter", locale), systemImage: "circle.lefthalf.filled"),
            ],
            accessibilityIdentifier: "dayMenu"
        )
    }

    static func modeLine(_ state: TodayState, context: PresentationContext, store: TodayStore) -> NoticeLineDataModel? {
        guard let mode = state.planned?.mode else { return nil }
        let locale = context.locale
        let text =
            switch mode {
            case .skip: localized("Skip today is on.", locale)
            case .lighter: localized("Keep today lighter is on.", locale)
            }
        return NoticeLineDataModel(
            text: text,
            undo: ButtonDataModel(title: localized("Undo", locale), accessibilityIdentifier: "undoDayMode", action: setMode(nil, store: store))
        )
    }

    private static func setMode(_ mode: DayMode?, store: TodayStore) -> some Executable<Void> {
        Action(id: "set_mode", parameters: mode) { mode, _ in store.perform { await $0.setMode(mode) } }
    }

    static func calendar(_ state: TodayState, context: PresentationContext, store: TodayStore) -> QuestionDataModel? {
        guard let access = state.calendarAccess, access != .granted else { return nil }
        guard !isHidden(dismissedAt: state.calendarQuestionDismissed, context: context) else { return nil }
        let locale = context.locale
        return question(
            text: localized("Tony doesn’t see your calendar yet, so he can’t plan around your meetings.", locale),
            answerTitle: localized("Connect calendar", locale),
            answerIdentifier: "planAroundEvents",
            answer: Action(id: "plan_around_events") { _ in Task { await store.planAroundEvents() } },
            dismissIdentifier: "dismissCalendarQuestion",
            dismiss: Action(id: "dismiss_calendar_question", parameters: context.now) { now, _ in
                store.perform { await $0.dismissCalendarQuestion(at: now) }
            },
            locale: locale
        )
    }

    static func notifications(_ state: TodayState, context: PresentationContext, store: TodayStore) -> QuestionDataModel? {
        guard let access = state.notificationsAccess, access != .granted else { return nil }
        guard !isHidden(dismissedAt: state.notificationsQuestionDismissed, context: context) else { return nil }
        let locale = context.locale
        return question(
            text: localized("Tony can remind you when it’s time for a task.", locale),
            answerTitle: localized("Turn on notifications", locale),
            answerIdentifier: "turnOnNotifications",
            answer: Action(id: "turn_on_notifications") { _ in Task { await store.turnOnNotifications() } },
            dismissIdentifier: "dismissNotificationsQuestion",
            dismiss: Action(id: "dismiss_notifications_question", parameters: context.now) { now, _ in
                store.perform { await $0.dismissNotificationsQuestion(at: now) }
            },
            locale: locale
        )
    }

    private static func isHidden(dismissedAt dismissed: Date?, context: PresentationContext) -> Bool {
        Preference.isQuestionHidden(dismissedAt: dismissed, now: context.now, calendar: context.calendar)
    }

    private static func question(
        text: String,
        answerTitle: String,
        answerIdentifier: String,
        answer: some Executable<Void>,
        dismissIdentifier: String,
        dismiss: some Executable<Void>,
        locale: Locale
    ) -> QuestionDataModel {
        QuestionDataModel(
            text: text,
            answer: ButtonDataModel(title: answerTitle, accessibilityIdentifier: answerIdentifier, action: answer),
            dismiss: ButtonDataModel(title: localized("Dismiss", locale), accessibilityIdentifier: dismissIdentifier, action: dismiss)
        )
    }

    static func health(_ state: TodayState, context: PresentationContext, store: TodayStore) -> AccessCardDataModel? {
        guard state.healthAccess == .notDetermined, !state.isHealthCardClosed else { return nil }
        let locale = context.locale
        return AccessCardDataModel(
            title: localized("Your energy", locale),
            text: localized("Tony can plan around how you slept and how your days go. He reads sleep, workouts, heart rate at night and steps.", locale),
            allow: ButtonDataModel(
                title: localized("Plan with your sleep", locale),
                accessibilityIdentifier: "planWithSleep",
                action: Action(id: "plan_with_sleep") { _ in Task { await store.planWithSleep() } }
            ),
            close: ButtonDataModel(
                title: localized("Close", locale),
                systemImage: "xmark",
                accessibilityIdentifier: "closeHealthCard",
                action: Action(id: "close_health_card", parameters: context.now) { now, _ in
                    store.perform { await $0.closeHealthCard(at: now) }
                }
            )
        )
    }

    /// Yesterday's tasks to tick before today is planned; nil once there are none.
    static func yesterday(_ state: TodayState, context: PresentationContext, store: TodayStore) -> YesterdayCardDataModel? {
        let unchecked = state.planned?.unchecked ?? []
        guard !unchecked.isEmpty else { return nil }
        let locale = context.locale
        return YesterdayCardDataModel(
            title: localized("Yesterday", locale),
            text: localized("Tick what got done.", locale),
            items: unchecked.map { task in
                ToggleDataModel(
                    id: task.id.uuidString,
                    title: task.name,
                    isOn: state.ticked.contains(task.id),
                    onChange: Action(id: "tick_yesterday", parameters: task.id) { taskID, isDone in store.tickYesterday(taskID, isDone: isDone) }
                )
            },
            plan: ButtonDataModel(
                title: localized("Plan today", locale),
                accessibilityIdentifier: "planToday",
                action: Action(id: "plan_today") { _ in Task { await store.planToday() } }
            )
        )
    }
}
