import Foundation
import Testing
import TonyCore
import TonyUIModels
@testable import TonyPresentation

@MainActor
private func viewModel(_ store: PermissionStore, language: String = "en") throws -> PermissionViewModel {
    PermissionViewModel(store: store, context: try Sample.context(language: language))
}

@MainActor
@Test func continueShowsTheSystemPromptAndReturnsItsAnswerOnceTheSheetCloses() async throws {
    let calendar = FakePermissionProvider(status: .notDetermined, answer: .granted)
    let store = PermissionStore.fake(calendar)

    let asking = Task { await store.request(.calendar) }
    try await store.untilAsking()
    let sheet = try viewModel(store)
    let shown = (sheet.isPresented, sheet.title, sheet.grant.title, sheet.close.title, sheet.illustration)
    let promptsBeforeTapping = await calendar.requestCount
    sheet.grant.action.execute()
    let answer = await asking.value

    #expect(shown == (true, "Plan around your events", "Continue", "Close", .tony))
    #expect(sheet.explanation.hasPrefix("Tony reads when you’re busy, never what your events are about"))
    #expect(promptsBeforeTapping == 0)
    #expect(answer == .granted)
    #expect(await calendar.requestCount == 1)
    #expect(try viewModel(store).isPresented == false)
}

@MainActor
@Test func closingTheSheetAsksNothing() async throws {
    let calendar = FakePermissionProvider(status: .notDetermined)
    let store = PermissionStore.fake(calendar)

    let asking = Task { await store.request(.calendar) }
    try await store.untilAsking()
    try viewModel(store).dismiss.execute()

    #expect(await asking.value == .notDetermined)
    #expect(await calendar.requestCount == 0)
    #expect(try viewModel(store).isPresented == false)
}

@MainActor
@Test func aGrantedPermissionReturnsAtOnceWithoutTheSheet() async throws {
    let calendar = FakePermissionProvider(status: .granted)
    let store = PermissionStore.fake(calendar)

    #expect(await store.request(.calendar) == .granted)
    #expect(store.state.isAsking == false)
    #expect(await calendar.requestCount == 0)
}

@MainActor
@Test func aRefusedPermissionOpensSettingsInsteadOfThePrompt() async throws {
    let calendar = FakePermissionProvider(status: .denied)
    var settingsOpened = 0
    let store = PermissionStore(providers: [calendar]) { settingsOpened += 1 }

    let asking = Task { await store.request(.calendar) }
    try await store.untilAsking()
    let sheet = try viewModel(store)
    let french = try viewModel(store, language: "fr")
    let titles = (sheet.grant.title, french.grant.title)
    let explanation = sheet.explanation
    await store.grant()

    #expect(titles == ("Open Settings", "Ouvrir Réglages"))
    #expect(explanation == "Calendar access is off. Turn it on in Settings and Tony will plan around your events.")
    #expect(await asking.value == .denied)
    #expect(settingsOpened == 1)
    #expect(await calendar.requestCount == 0)
}

@MainActor
@Test func theSheetIsWordedInFrench() async throws {
    let store = PermissionStore.fake(FakePermissionProvider(status: .notDetermined))

    let asking = Task { await store.request(.calendar) }
    try await store.untilAsking()
    let sheet = try viewModel(store, language: "fr")
    let words = (sheet.title, sheet.grant.title, sheet.close.title)
    store.notNow()
    _ = await asking.value

    #expect(words == ("Planifier autour de tes événements", "Continuer", "Fermer"))
}

@MainActor
@Test func theHealthSheetSaysWhatTonyReadsInBothLanguages() async throws {
    let health = FakePermissionProvider(.health, status: .notDetermined)
    let store = PermissionStore.fake(FakePermissionProvider(status: .granted), health)

    let asking = Task { await store.request(.health) }
    try await store.untilAsking()
    let sheet = try viewModel(store)
    let french = try viewModel(store, language: "fr")
    let shown = (sheet.title, sheet.explanation, sheet.grant.title, sheet.illustration)
    let frenchWords = (french.title, french.explanation, french.grant.title)
    sheet.grant.action.execute()

    #expect(shown == (
        "Plan around your energy",
        "Tony reads how long you slept, your workouts, your heart rate at night and your steps. He keeps only daily totals, and nothing leaves your iPhone.",
        "Continue",
        .tony
    ))
    #expect(frenchWords == (
        "Planifier autour de ton énergie",
        "Tony lit combien de temps tu as dormi, tes entraînements, ton rythme cardiaque la nuit et tes pas. Il ne garde que des totaux par jour, et rien ne quitte ton iPhone.",
        "Continuer"
    ))
    #expect(await asking.value == .granted)
    #expect(await health.requestCount == 1)
}

@MainActor
@Test func theNotificationsSheetIsWordedInBothLanguagesAndSendsARefusalToSettings() async throws {
    let undecided = PermissionStore.fake(FakePermissionProvider(.notifications, status: .notDetermined))
    let asking = Task { await undecided.request(.notifications) }
    try await undecided.untilAsking()
    let sheet = try viewModel(undecided)
    let french = try viewModel(undecided, language: "fr")
    let shown = (sheet.title, sheet.explanation, sheet.grant.title)
    let frenchWords = (french.title, french.explanation, french.grant.title)
    undecided.notNow()
    _ = await asking.value

    let refused = PermissionStore.fake(FakePermissionProvider(.notifications, status: .denied))
    let refusing = Task { await refused.request(.notifications) }
    try await refused.untilAsking()
    let refusedShown = (try viewModel(refused).explanation, try viewModel(refused).grant.title)
    let refusedFrench = (try viewModel(refused, language: "fr").explanation, try viewModel(refused, language: "fr").grant.title)
    refused.notNow()
    _ = await refusing.value

    #expect(shown == (
        "Get reminders",
        "Tony reminds you when a task is due and sums up your plan each morning. Nothing leaves your iPhone.",
        "Continue"
    ))
    #expect(frenchWords == (
        "Recevoir des rappels",
        "Tony te rappelle quand une tâche est à faire et résume ton plan chaque matin. Rien ne quitte ton iPhone.",
        "Continuer"
    ))
    #expect(refusedShown == ("Notifications are off. Turn them on in Settings and Tony will remind you when a task is due.", "Open Settings"))
    #expect(refusedFrench == ("Les notifications sont désactivées. Active-les dans Réglages et Tony te rappellera quand une tâche est à faire.", "Ouvrir Réglages"))
}

@MainActor
@Test(arguments: [(answer: PermissionStatus.granted, granted: [Permission.health]), (answer: .denied, granted: [])])
func theStoreSaysWhichPermissionTheUserJustGranted(answer: PermissionStatus, granted: [Permission]) async throws {
    let health = FakePermissionProvider(.health, status: .notDetermined, answer: answer)
    let store = PermissionStore.fake(health)
    var didGrant: [Permission] = []
    store.didGrant = { didGrant.append($0) }

    let asking = Task { await store.request(.health) }
    try await store.untilAsking()
    try viewModel(store).grant.action.execute()
    _ = await asking.value

    #expect(didGrant == granted)
}
