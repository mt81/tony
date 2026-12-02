import Foundation
import Testing
@testable import TonyPresentation

@Test(arguments: [
    (NotificationAction.doingItNow, "en", "Doing it now"),
    (.remindMeLater, "en", "Remind me later"),
    (.notToday, "en", "Not today"),
    (.doingItNow, "fr", "J’y vais"),
    (.remindMeLater, "fr", "Plus tard"),
    (.notToday, "fr", "Pas aujourd’hui"),
])
func eachActionIsTitledInTheLanguageOfTheLocale(action: NotificationAction, language: String, title: String) {
    #expect(action.title(locale: Locale(identifier: language)) == title)
}
