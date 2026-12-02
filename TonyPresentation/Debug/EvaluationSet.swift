import Foundation
import TonyCore

extension EvaluationCase {
    /// 29 cases per language: 10 plans to word, 15 sentences to read as tasks, 4 descriptions of a week.
    public static let all: [EvaluationCase] = ["en", "fr"].flatMap { language in
        plans(language) + sentences(language) + routines(language)
    }

    private typealias Plan = (day: String, items: [BriefingRequest.Item], overdue: [String], busy: [(start: String, end: String)], others: [String])

    private static func plans(_ language: String) -> [EvaluationCase] {
        let locale = Locale(identifier: language)
        let plans: [Plan] = language == "fr" ? frenchPlans : englishPlans
        return plans.enumerated().map { index, plan in
            var footer = plan.busy.map { localized("Busy from \($0.start) to \($0.end)", locale) }
            if plan.items.isEmpty {
                footer.append(localized("Nothing is planned today.", locale))
            }
            footer += plan.overdue.map { localized("\($0) is a good one for today.", locale) }
            let times = plan.items.map(\.time) + plan.busy.flatMap { [$0.start, $0.end] }
            let request = BriefingRequest(
                instructions: ModelInstructions.briefing(locale),
                header: [plan.day],
                items: plan.items,
                footer: footer,
                allowedMinutes: BriefingValidator.minutesOfDay(in: times.joined(separator: " ")),
                otherTaskNames: plan.others
            )
            return EvaluationCase(id: "B\(index + 1) \(language)", languageCode: language, kind: .briefing(request))
        }
    }

    private static func sentences(_ language: String) -> [EvaluationCase] {
        let sentences = language == "fr" ? frenchSentences : englishSentences
        return sentences.enumerated().map { index, sentence in
            EvaluationCase(
                id: "T\(index + 1) \(language)",
                languageCode: language,
                kind: .task(sentence: sentence.0, nameKeyword: sentence.1, expected: sentence.2, effort: sentence.3)
            )
        }
    }

    private static func routines(_ language: String) -> [EvaluationCase] {
        let routines = language == "fr" ? frenchRoutines : englishRoutines
        return routines.enumerated().map { index, routine in
            EvaluationCase(id: "R\(index + 1) \(language)", languageCode: language, kind: .routine(description: routine.0, expected: routine.1))
        }
    }

    private static let englishPlans: [Plan] = [
        (
            day: "Tuesday 10 November",
            items: [
                .init(time: "08:00", title: "Water the plants"),
                .init(time: "12:30", title: "Laundry · Start the wash"),
                .init(time: "18:00", title: "Gym"),
            ],
            overdue: [],
            busy: [("14:00", "15:30")],
            others: ["Vacuum", "Meal prep"]
        ),
        (
            day: "Saturday 14 November",
            items: [
                .init(time: "10:00", title: "Vacuum"),
            ],
            overdue: ["Vacuum"],
            busy: [],
            others: ["Laundry", "Gym"]
        ),
        (
            day: "Wednesday 11 November",
            items: [],
            overdue: [],
            busy: [("09:00", "12:00")],
            others: ["Water the plants", "Gym"]
        ),
        (
            day: "Monday 9 November",
            items: [
                .init(time: "07:30", title: "Supplements"),
                .init(time: "19:00", title: "Meal prep"),
            ],
            overdue: [],
            busy: [("10:00", "11:00"), ("13:00", "14:30")],
            others: ["Run"]
        ),
        (
            day: "Thursday 12 November",
            items: [
                .init(time: "08:00", title: "Take out the trash"),
                .init(time: "08:15", title: "Water the plants"),
                .init(time: "12:00", title: "Laundry · Start the wash"),
                .init(time: "20:00", title: "Laundry · Fold"),
            ],
            overdue: [],
            busy: [],
            others: ["Gym", "Vacuum"]
        ),
        (
            day: "Friday 13 November",
            items: [
                .init(time: "17:30", title: "Run"),
            ],
            overdue: [],
            busy: [("15:00", "17:30")],
            others: ["Gym", "Meal prep"]
        ),
        (
            day: "Sunday 15 November",
            items: [
                .init(time: "09:00", title: "Change bed sheets"),
                .init(time: "11:00", title: "Meal prep"),
            ],
            overdue: ["Change bed sheets"],
            busy: [],
            others: ["Vacuum"]
        ),
        (
            day: "Tuesday 17 November",
            items: [
                .init(time: "18:30", title: "Renew the passport"),
            ],
            overdue: [],
            busy: [("09:00", "18:00")],
            others: ["Gym", "Laundry"]
        ),
        (
            day: "Wednesday 18 November",
            items: [
                .init(time: "08:00", title: "Gym"),
                .init(time: "13:00", title: "Laundry · Move to the dryer"),
                .init(time: "21:00", title: "Laundry · Fold"),
            ],
            overdue: [],
            busy: [],
            others: ["Run", "Supplements"]
        ),
        (
            day: "Monday 16 November",
            items: [
                .init(time: "12:15", title: "Call the dentist"),
            ],
            overdue: [],
            busy: [("13:00", "14:00")],
            others: ["Gym", "Run", "Vacuum"]
        ),
    ]

    private static let frenchPlans: [Plan] = [
        (
            day: "mardi 10 novembre",
            items: [
                .init(time: "08:00", title: "Arroser les plantes"),
                .init(time: "12:30", title: "Lessive · Lancer la machine"),
                .init(time: "18:00", title: "Sport"),
            ],
            overdue: [],
            busy: [("14:00", "15:30")],
            others: ["Aspirateur", "Préparer les repas"]
        ),
        (
            day: "samedi 14 novembre",
            items: [
                .init(time: "10:00", title: "Aspirateur"),
            ],
            overdue: ["Aspirateur"],
            busy: [],
            others: ["Lessive", "Sport"]
        ),
        (
            day: "mercredi 11 novembre",
            items: [],
            overdue: [],
            busy: [("09:00", "12:00")],
            others: ["Arroser les plantes", "Sport"]
        ),
        (
            day: "lundi 9 novembre",
            items: [
                .init(time: "07:30", title: "Compléments"),
                .init(time: "19:00", title: "Préparer les repas"),
            ],
            overdue: [],
            busy: [("10:00", "11:00"), ("13:00", "14:30")],
            others: ["Courir"]
        ),
        (
            day: "jeudi 12 novembre",
            items: [
                .init(time: "08:00", title: "Sortir les poubelles"),
                .init(time: "08:15", title: "Arroser les plantes"),
                .init(time: "12:00", title: "Lessive · Lancer la machine"),
                .init(time: "20:00", title: "Lessive · Plier"),
            ],
            overdue: [],
            busy: [],
            others: ["Sport", "Aspirateur"]
        ),
        (
            day: "vendredi 13 novembre",
            items: [
                .init(time: "17:30", title: "Courir"),
            ],
            overdue: [],
            busy: [("15:00", "17:30")],
            others: ["Sport", "Préparer les repas"]
        ),
        (
            day: "dimanche 15 novembre",
            items: [
                .init(time: "09:00", title: "Changer les draps"),
                .init(time: "11:00", title: "Préparer les repas"),
            ],
            overdue: ["Changer les draps"],
            busy: [],
            others: ["Aspirateur"]
        ),
        (
            day: "mardi 17 novembre",
            items: [
                .init(time: "18:30", title: "Renouveler le passeport"),
            ],
            overdue: [],
            busy: [("09:00", "18:00")],
            others: ["Sport", "Lessive"]
        ),
        (
            day: "mercredi 18 novembre",
            items: [
                .init(time: "08:00", title: "Sport"),
                .init(time: "13:00", title: "Lessive · Passer au sèche-linge"),
                .init(time: "21:00", title: "Lessive · Plier"),
            ],
            overdue: [],
            busy: [],
            others: ["Courir", "Compléments"]
        ),
        (
            day: "lundi 16 novembre",
            items: [
                .init(time: "12:15", title: "Appeler le dentiste"),
            ],
            overdue: [],
            busy: [("13:00", "14:00")],
            others: ["Sport", "Courir", "Aspirateur"]
        ),
    ]

    private static let englishSentences: [(String, String, TaskDraft, EffortReading)] = [
        ("Water the plants every 5 days", "plants", TaskDraft(name: "", cadence: .every(5, .day)), EffortReading()),
        ("Take out the trash every Tuesday", "trash", TaskDraft(name: "", cadence: .every(1, .day), requirements: Requirements(weekdays: [.tuesday])), EffortReading()),
        ("Go to the gym 3 times a week", "gym", TaskDraft(name: "", cadence: nil, goal: Goal(target: 3, period: .week)), EffortReading()),
        ("Renew my passport", "passport", TaskDraft(name: "", cadence: nil), EffortReading()),
        ("Change the bed sheets every two weeks on Sunday", "sheets", TaskDraft(name: "", cadence: .every(2, .week), requirements: Requirements(weekdays: [.sunday])), EffortReading()),
        ("Meal prep on Sundays and Wednesdays", "meal", TaskDraft(name: "", cadence: .every(1, .day), requirements: Requirements(weekdays: [.sunday, .wednesday])), EffortReading()),
        ("Take my supplements every morning", "supplements", TaskDraft(name: "", cadence: .every(1, .day)), EffortReading()),
        ("Run twice a week on Tuesdays and Thursdays", "run", TaskDraft(name: "", cadence: nil, goal: Goal(target: 2, period: .week), requirements: Requirements(weekdays: [.tuesday, .thursday])), EffortReading()),
        ("Call the dentist", "dentist", TaskDraft(name: "", cadence: nil), EffortReading()),
        ("Clean the bathroom once every ten days", "bathroom", TaskDraft(name: "", cadence: .every(10, .day)), EffortReading()),
        ("Water the garden every other day", "garden", TaskDraft(name: "", cadence: .every(2, .day)), EffortReading()),
        ("Yoga on Mondays, Wednesdays and Fridays", "yoga", TaskDraft(name: "", cadence: .every(1, .day), requirements: Requirements(weekdays: [.monday, .wednesday, .friday])), EffortReading()),
        ("Clean out the garage, it's exhausting", "garage", TaskDraft(name: "", cadence: nil), EffortReading(physical: .hard)),
        ("Do my tax return by April 30, it stresses me out", "tax", TaskDraft(name: "", cadence: nil), EffortReading(feeling: .stressful)),
        ("Play the piano 3 times a week, I love it", "piano", TaskDraft(name: "", cadence: nil, goal: Goal(target: 3, period: .week)), EffortReading(feeling: .enjoyable)),
    ]

    private static let frenchSentences: [(String, String, TaskDraft, EffortReading)] = [
        ("Arroser les plantes tous les 5 jours", "plantes", TaskDraft(name: "", cadence: .every(5, .day)), EffortReading()),
        ("Sortir les poubelles chaque mardi", "poubelles", TaskDraft(name: "", cadence: .every(1, .day), requirements: Requirements(weekdays: [.tuesday])), EffortReading()),
        ("Aller à la salle de sport 3 fois par semaine", "sport", TaskDraft(name: "", cadence: nil, goal: Goal(target: 3, period: .week)), EffortReading()),
        ("Renouveler mon passeport", "passeport", TaskDraft(name: "", cadence: nil), EffortReading()),
        ("Changer les draps toutes les deux semaines le dimanche", "draps", TaskDraft(name: "", cadence: .every(2, .week), requirements: Requirements(weekdays: [.sunday])), EffortReading()),
        ("Préparer les repas le dimanche et le mercredi", "repas", TaskDraft(name: "", cadence: .every(1, .day), requirements: Requirements(weekdays: [.sunday, .wednesday])), EffortReading()),
        ("Prendre mes compléments chaque matin", "compléments", TaskDraft(name: "", cadence: .every(1, .day)), EffortReading()),
        ("Courir deux fois par semaine le mardi et le jeudi", "courir", TaskDraft(name: "", cadence: nil, goal: Goal(target: 2, period: .week), requirements: Requirements(weekdays: [.tuesday, .thursday])), EffortReading()),
        ("Appeler le dentiste", "dentiste", TaskDraft(name: "", cadence: nil), EffortReading()),
        ("Nettoyer la salle de bain une fois tous les dix jours", "salle de bain", TaskDraft(name: "", cadence: .every(10, .day)), EffortReading()),
        ("Arroser le jardin un jour sur deux", "jardin", TaskDraft(name: "", cadence: .every(2, .day)), EffortReading()),
        ("Yoga le lundi, le mercredi et le vendredi", "yoga", TaskDraft(name: "", cadence: .every(1, .day), requirements: Requirements(weekdays: [.monday, .wednesday, .friday])), EffortReading()),
        ("Vider le garage, c'est épuisant", "garage", TaskDraft(name: "", cadence: nil), EffortReading(physical: .hard)),
        ("Faire ma déclaration d'impôts avant le 30 avril, ça me stresse", "impôts", TaskDraft(name: "", cadence: nil), EffortReading(feeling: .stressful)),
        ("Jouer du piano 3 fois par semaine, j'adore ça", "piano", TaskDraft(name: "", cadence: nil, goal: Goal(target: 3, period: .week)), EffortReading(feeling: .enjoyable)),
    ]

    private static let englishRoutines: [(String, RoutineExpectation)] = [
        ("I work at the office on Tuesdays and Thursdays, at home the other weekdays", RoutineExpectation(homeDays: [.monday, .wednesday, .friday], officeDays: [.tuesday, .thursday])),
        ("I work from 8:30 to 5 pm", RoutineExpectation(workStart: DateComponents(hour: 8, minute: 30), workEnd: DateComponents(hour: 17, minute: 0))),
        ("I get up at 6:30 and go to bed around 10:30 pm", RoutineExpectation(wakeTime: DateComponents(hour: 6, minute: 30), bedtime: DateComponents(hour: 22, minute: 30))),
        ("I do not work on Fridays", RoutineExpectation(homeDays: [.monday, .tuesday, .wednesday, .thursday], officeDays: [])),
    ]

    private static let frenchRoutines: [(String, RoutineExpectation)] = [
        ("Je travaille au bureau le mardi et le jeudi, à la maison les autres jours de la semaine", RoutineExpectation(homeDays: [.monday, .wednesday, .friday], officeDays: [.tuesday, .thursday])),
        ("Je travaille de 8 h 30 à 17 h", RoutineExpectation(workStart: DateComponents(hour: 8, minute: 30), workEnd: DateComponents(hour: 17, minute: 0))),
        ("Je me lève à 6 h 30 et je me couche vers 22 h 30", RoutineExpectation(wakeTime: DateComponents(hour: 6, minute: 30), bedtime: DateComponents(hour: 22, minute: 30))),
        ("Je ne travaille pas le vendredi", RoutineExpectation(homeDays: [.monday, .tuesday, .wednesday, .thursday], officeDays: [])),
    ]
}
