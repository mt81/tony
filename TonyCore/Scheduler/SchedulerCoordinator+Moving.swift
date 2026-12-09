import Foundation
import TonyLog

extension SchedulerCoordinator {
    /// Moves the task to start exactly at `start`, even in the past, on a meeting or on another task.
    /// The later tasks of its set shift by as much, keeping their order and waits.
    public func move(_ item: DayPlan.Item, to start: Date) async {
        await edit(item) { agenda, task in agenda.moved(task, to: start) }
    }

    /// Not that day: the set goes to the next day that fits, at its earliest fitting time. A set that must happen by the
    /// end of that day, or at a set time, stays.
    public func notThatDay(_ item: DayPlan.Item) async {
        await refuse(item)
    }

    func refuse(_ item: DayPlan.Item) async {
        guard
            let agenda = await agenda(),
            let task = agenda.sets.tasks.first(where: { $0.id == item.schedulerTaskID }),
            let set = agenda.sets.set(containing: task.id),
            let index = agenda.days.firstIndex(where: { $0.interval.holds(task.scheduledAt) }),
            index + 1 < agenda.days.count,
            case .flexible(_, let by) = task.timing,
            by.map({ $0 >= agenda.days[index + 1].interval.start }) ?? true
        else { return }
        let log = (try? await repository.taskLog()) ?? []
        let notBefore = max(now(), Scheduler.waitAfterDone(task.setID, in: log) ?? .distantPast)
        let sent = await sentToNextDay(set, after: index, notBefore: notBefore, in: agenda)
        await keep(sent, in: agenda.sets)
    }

    /// The set sent to the next day that fits. While none of the days read fits it, and more days could, one more week is read.
    private func sentToNextDay(_ set: [SchedulerTask], after index: Int, notBefore: Date, in agenda: Agenda) async -> [SchedulerTask] {
        var agenda = agenda
        let end = set.compactMap(\.end).min()
        while true {
            let sent = agenda.sentToNextDay(set, after: index, notBefore: notBefore)
            let reachesPastDaysRead = end.map { $0 >= (agenda.days.last?.interval.end ?? .distantPast) } ?? true
            guard
                sent.isEmpty, reachesPastDaysRead, !agenda.days.lastWeekIsEmpty(of: agenda.sets.tasks),
                let inputs = latestInputs
            else { return sent }
            let more = await inputs.extended(to: agenda.days.count + Self.extraDayCount, from: sources)
            Logger.shared.log(.info, [.plan], "\(agenda.days.count) days read hold no day for \(set[0].name): reading \(more.days.count)")
            agenda = Agenda(days: more.days, sets: agenda.sets, now: agenda.now, calendar: calendar)
        }
    }

    /// The change an action makes to the task of the item, written into the list, then a new run.
    func edit(_ item: DayPlan.Item, _ change: (Agenda, SchedulerTask) -> [SchedulerTask]) async {
        guard let agenda = await agenda(), let task = agenda.sets.tasks.first(where: { $0.id == item.schedulerTaskID }) else { return }
        await keep(change(agenda, task), in: agenda.sets)
    }

    /// The days as shown, and the list as kept.
    private func agenda() async -> Agenda? {
        guard let current, let heads = try? await repository.schedulerTasks() else { return nil }
        return Agenda(days: current.contexts, sets: TaskSets(heads: heads), now: now(), calendar: calendar)
    }

    /// The changed tasks written into the list, then a new run.
    func keep(_ changed: [SchedulerTask], in sets: TaskSets) async {
        var sets = sets
        sets.replace(changed)
        if !changed.isEmpty {
            await changing { try? await repository.save(sets.heads) }
        }
        await update()
    }
}
