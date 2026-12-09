import Foundation
import TonyCore

extension EvaluationCase {
    private typealias Header = (state: HeaderState, load: HeaderLoad, task: Int?)

    /// Every state with three loads and tasks, so each prompt shape is seen.
    private static let headers: [Header] = [
        (.dayStart, .light, nil), (.dayStart, .normal, nil), (.dayStart, .full, nil),
        (.completed, .light, 0), (.completed, .normal, 1), (.completed, .full, 2),
        (.slipping, .light, nil), (.slipping, .normal, 0), (.slipping, .full, nil),
        (.busyMorning, .light, nil), (.busyMorning, .normal, nil), (.busyMorning, .full, 0),
        (.allDone, .light, 0), (.allDone, .light, 1), (.allDone, .light, 2)
    ]

    private static let titles = [
        "en": ["Workout", "Water the plants", "Clean the stairs"],
        "fr": ["Sport", "Arroser les plantes", "Nettoyer l'escalier"]
    ]

    static func headers(_ language: String) -> [EvaluationCase] {
        let locale = Locale(identifier: language)
        let titles = titles[language] ?? []
        return headers.enumerated().map { index, header in
            let request = HeaderRequest(
                instructions: ModelInstructions.header(locale),
                state: header.state,
                load: header.load,
                task: header.task.map { titles[$0] },
                titlesToday: titles
            )
            return EvaluationCase(id: "H\(index + 1) \(language)", languageCode: language, kind: .header(request))
        }
    }
}
