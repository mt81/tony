import Foundation
import TonyCore

/// What the user does to the day's plan: answers, moves and day modes.
extension TodayStore {
    func check(_ item: DayPlan.Item) async {
        await record(.done, on: item)
    }

    func uncheck(_ completion: Completion) async {
        do {
            try await coordinator.uncheck(completion)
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

    /// Answers yesterday's list with the ticked tasks, and has today planned.
    func planToday() async {
        do {
            try await coordinator.answerYesterday(done: state.ticked)
        } catch {
            state.failure = .answer
            return
        }
        state.ticked = []
        await show(await coordinator.current)
    }

    /// Turns a day mode on in place of the one on; nil undoes it.
    func setMode(_ mode: DayMode?) async {
        await coordinator.setMode(mode)
        await show(await coordinator.current)
    }

    /// The rest question's Add: a nap, named in the user's language, joins today at the rest's time.
    func acceptRest(_ rest: DayPlan.Rest) async {
        do {
            try await coordinator.acceptRest(rest, named: localized("Nap", locale))
        } catch {
            state.failure = .task
            return
        }
        await show(await coordinator.current)
    }

    /// The rest question's ✕.
    func dismissRest(_ rest: DayPlan.Rest) async {
        await coordinator.dismissRest(rest)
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
