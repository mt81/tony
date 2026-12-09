import Foundation
import Testing
import TonyCore
@testable import TonyPresentation

struct EvaluationSetTests {
    private func expectations(in language: String) -> [TaskDraft] {
        EvaluationCase.all.filter { $0.languageCode == language }.compactMap {
            guard case .task(_, _, let expected, _) = $0.kind else { return nil }
            return expected
        }
    }

    @Test(arguments: ["en", "fr"])
    func theSentencesCoverAWeeklyTimesADayWithDaysAndARepeatWithDays(language: String) {
        let drafts = expectations(in: language)

        #expect(drafts.contains { $0.cadence?.interval == Cadence.Interval(count: 1, unit: .week) && !$0.requirements.weekdays.isEmpty })
        #expect(drafts.contains { $0.cadence?.interval == Cadence.Interval(count: 2, unit: .week) && !$0.requirements.weekdays.isEmpty })
    }
}
