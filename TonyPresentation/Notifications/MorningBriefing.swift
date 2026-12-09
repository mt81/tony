import Foundation
import TonyCore

/// The request for the briefing a morning notification carries: that day's plan as of the time of the notification,
/// with the time now and what is already done, so the model can tell past from future.
enum MorningBriefing {
    static func request(for planned: PlannedDay, dayOffset: Int, at notificationDate: Date, calendar: Calendar, locale: Locale) -> BriefingRequest {
        let context = PresentationContext(now: notificationDate, calendar: calendar, locale: locale)
        let wording = TodayWording(planned: planned, userName: nil, context: context)
        let timeStyle = context.timeStyle
        let items = planned.week.days.indices.contains(dayOffset) ? planned.week.days[dayOffset].plan.items : []
        let undone = items.filter { !$0.isDone }
        let done = items.filter { $0.completedAt.map { $0 <= notificationDate } ?? false }
        let busyBlocks = (planned.contexts.indices.contains(dayOffset) ? planned.contexts[dayOffset] : planned.context).busyBlocks(after: notificationDate)

        let doneText = done.map { "\($0.completedAt?.formatted(timeStyle) ?? "") \(wording.title(of: $0))" }.joined(separator: ", ")
        var footer = busyBlocks.map { block in
            localized("Busy from \(block.interval.start.formatted(timeStyle)) to \(block.interval.end.formatted(timeStyle))", locale)
        }
        if undone.isEmpty {
            footer.append(localized("Nothing is planned today.", locale))
        }
        footer += overdueSentences(planned, plannedIDs: undone.map(\.taskID), at: notificationDate, calendar: calendar, locale: locale)
        let plannedIDs = Set(undone.map(\.taskID))

        return BriefingRequest(
            instructions: ModelInstructions.briefing(locale),
            header: [notificationDate.formatted(context.dayStyle), "NOW: \(notificationDate.formatted(timeStyle))", "DONE: \(doneText.isEmpty ? "none" : doneText)"],
            items: undone.map { BriefingRequest.Item(time: $0.interval.start.formatted(timeStyle), title: wording.title(of: $0)) },
            footer: footer,
            allowedMinutes: Set(
                (undone.map(\.interval.start) + done.compactMap(\.completedAt) + busyBlocks.flatMap { [$0.interval.start, $0.interval.end] })
                    .map { minutes(of: $0, calendar: calendar) }
            ),
            otherTaskNames: planned.tasks.filter { !plannedIDs.contains($0.id) }.map(\.name)
        )
    }

    private static func minutes(of date: Date, calendar: Calendar) -> Int {
        let time = calendar.dateComponents([.hour, .minute], from: date)
        return (time.hour ?? 0) * 60 + (time.minute ?? 0)
    }

    /// The overdue tasks planned that day, suggested without guilt; when other tasks are overdue too, that a few more bring the rhythm back.
    private static func overdueSentences(_ planned: PlannedDay, plannedIDs: [UUID], at date: Date, calendar: Calendar, locale: Locale) -> [String] {
        let history = TaskHistory(log: planned.log, scheduled: planned.scheduled)
        let isOverdue = { (task: TonyTask) in task.isOverdue(history: history, on: date, calendar: calendar) }
        let tasks = Dictionary(planned.tasks.map { ($0.id, $0) }) { first, _ in first }
        var seen: Set<UUID> = []
        let overduePlanned = plannedIDs.filter { seen.insert($0).inserted }.compactMap { tasks[$0] }.filter(isOverdue)
        guard !overduePlanned.isEmpty else { return [] }
        let names = overduePlanned.map(\.name).formatted(.list(type: .and).locale(locale))
        var sentences = [
            overduePlanned.count == 1
                ? localized("\(names) is a good one for today.", locale)
                : localized("\(names) are good ones for today.", locale)
        ]
        if planned.tasks.contains(where: { !seen.contains($0.id) && isOverdue($0) }) {
            sentences.append(localized("A few more like it and you're back in rhythm.", locale))
        }
        return sentences
    }
}
