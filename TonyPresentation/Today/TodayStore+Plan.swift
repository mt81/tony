import Foundation
import TonyCore

/// What the user does to the day's plan: answers, moves and day modes.
extension TodayStore {
    func check(_ item: DayPlan.Item) async {
        await record(.done, on: item)
    }

    func uncheck(_ item: DayPlan.Item) async {
        guard let entry = state.planned?.log.first(where: { $0.id == item.schedulerTaskID }) else { return }
        do {
            try await coordinator.uncheck(entry)
        } catch {
            state.failure = .answer
            return
        }
        await show(await coordinator.current)
    }

    func postpone(_ item: DayPlan.Item) async {
        await record(.later, on: item)
    }

    func refuse(_ item: DayPlan.Item) async {
        await record(.notToday, on: item)
    }

    /// Turns a day mode on in place of the one on; nil undoes it.
    func setMode(_ mode: DayMode?) async {
        await coordinator.setMode(mode)
        await show(await coordinator.current)
    }

    func move(_ item: DayPlan.Item, to start: Date) async {
        await coordinator.move(item, to: start)
        await show(await coordinator.current)
    }

    /// Not that day: the task goes to its next good day.
    func notThatDay(_ item: DayPlan.Item) async {
        await coordinator.notThatDay(item)
        await show(await coordinator.current)
    }

    func moveEarlier(_ item: DayPlan.Item) async {
        await coordinator.moveEarlier(item)
        await show(await coordinator.current)
    }

    func moveLater(_ item: DayPlan.Item) async {
        await coordinator.moveLater(item)
        await show(await coordinator.current)
    }

    func addToToday(_ taskID: UUID) async {
        await coordinator.addToToday(taskID)
        state.addedTaskID = taskID
        await show(await coordinator.current)
    }

    func markDone(_ taskID: UUID) async {
        do {
            try await coordinator.markDone(taskID)
        } catch {
            state.failure = .answer
            return
        }
        await show(await coordinator.current)
    }

    private func record(_ action: PlanAction, on item: DayPlan.Item) async {
        do {
            try await coordinator.record(action, on: item)
        } catch {
            state.failure = .answer
            return
        }
        await show(await coordinator.current)
    }
}
