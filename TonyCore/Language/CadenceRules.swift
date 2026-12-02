import Foundation

/// Reads how a task repeats, its goal and its allowed days from a sentence, with rules, in English and French:
/// "every 5 days", "3 times a week", "once a day", "every Tuesday", "every 2 weeks on Saturday", "tous les 5 jours", "3 fois par semaine".
/// Each is cut from the sentence in turn; what is left is the task's name.
public enum CadenceRules {
    public static func draft(from sentence: String, locale: Locale) -> TaskDraft {
        var reader = Reader(sentence: sentence, locale: locale)
        let language = Language(locale: locale)
        var draft = TaskDraft(name: "", cadence: nil)

        draft.goal = reader.takeGoal(from: language.goals)
        if let days = reader.takeDays(from: language.days) {
            draft.requirements.weekdays = days
        }
        if draft.goal == nil {
            draft.cadence = reader.takeCadence(from: language.cadences)
        }
        if draft.goal == nil, draft.cadence == nil, !draft.requirements.weekdays.isEmpty {
            draft.cadence = .every(1, .day)
        }
        draft.goal = draft.goal?.lowered(toFit: draft.requirements.weekdays)
        draft.name = name(reader.sentence, locale: locale)
        return draft
    }

    /// The sentence without what was read; matching ignores case and accents.
    private struct Reader {
        var sentence: String
        let locale: Locale

        /// Folding keeps one character per character, so the ranges carry over to the sentence.
        private var folded: String {
            String(sentence.map { Character(String($0).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: locale)) })
        }

        mutating func takeGoal(from rules: [Rule<Goal>]) -> Goal? {
            take(rules) { $0.isSensible }
        }

        mutating func takeCadence(from rules: [Rule<Cadence>]) -> Cadence? {
            take(rules) { $0.isSensible }
        }

        mutating func takeDays(from rules: [Rule<Set<Locale.Weekday>>]) -> Set<Locale.Weekday>? {
            take(rules) { !$0.isEmpty }
        }

        private mutating func take<Value>(_ rules: [Rule<Value>], where isSensible: (Value) -> Bool) -> Value? {
            let folded = self.folded
            for rule in rules {
                guard
                    let regex = try? Regex("\\b" + rule.pattern + "\\b"),
                    let match = folded.firstMatch(of: regex),
                    let value = rule.value(match.output.dropFirst().compactMap { $0.substring }.first, folded[match.range]),
                    isSensible(value)
                else { continue }
                let start = folded.distance(from: folded.startIndex, to: match.range.lowerBound)
                let end = folded.distance(from: folded.startIndex, to: match.range.upperBound)
                let characters = Array(sentence)
                sentence = String(characters[..<start]) + " " + String(characters[end...])
                return value
            }
            return nil
        }
    }

    /// A pattern, and the value it reads from its captured number and the text it matched.
    private struct Rule<Value> {
        let pattern: String
        let value: (_ number: Substring?, _ text: Substring) -> Value?
    }

    private struct Language {
        let goals: [Rule<Goal>]
        let cadences: [Rule<Cadence>]
        let days: [Rule<Set<Locale.Weekday>>]

        init(locale: Locale) {
            let isFrench = locale.language.languageCode == .french
            let numbers = isFrench ? CadenceRules.frenchNumbers : CadenceRules.englishNumbers
            let number = "(\\d+|" + numbers.keys.sorted().joined(separator: "|") + ")"
            let names = CadenceRules.weekdayNames(locale: locale)
            let day = "(?:" + names.keys.sorted { $0.count > $1.count }.joined(separator: "|") + ")s?"

            func count(_ text: Substring?) -> Int? {
                text.flatMap { Int($0) ?? numbers[String($0)] }
            }
            func goal(_ pattern: String, _ period: Goal.Period) -> Rule<Goal> {
                Rule(pattern: pattern) { number, _ in count(number).map { Goal(target: $0, period: period) } }
            }
            func fixedGoal(_ pattern: String, _ target: Int, _ period: Goal.Period) -> Rule<Goal> {
                Rule(pattern: pattern) { _, _ in Goal(target: target, period: period) }
            }
            func every(_ pattern: String, _ unit: Cadence.Interval.Unit) -> Rule<Cadence> {
                Rule(pattern: pattern) { number, _ in count(number).map { .every($0, unit) } }
            }
            func fixed(_ pattern: String, _ count: Int, _ unit: Cadence.Interval.Unit) -> Rule<Cadence> {
                Rule(pattern: pattern) { _, _ in .every(count, unit) }
            }
            func named(_ pattern: String) -> Rule<Set<Locale.Weekday>> {
                Rule(pattern: pattern) { _, text in
                    let found = names.filter { text.contains($0.key) }.map(\.value)
                    return found.isEmpty ? nil : Set(found)
                }
            }
            let workweekRule = { (pattern: String) in Rule<Set<Locale.Weekday>>(pattern: pattern) { _, _ in CadenceRules.workweek } }

            if isFrench {
                goals = [
                    goal(number + " fois par semaine", .week),
                    fixedGoal("une fois par jour", 1, .day),
                ]
                cadences = [
                    every("tou(?:s|tes) les " + number + " jours", .day),
                    every("toutes les " + number + " semaines", .week),
                    every("tous les " + number + " mois", .month),
                    every("tous les " + number + " ans", .year),
                    fixed("(?:tous les jours|chaque jour)", 1, .day),
                    fixed("(?:chaque semaine|toutes les semaines)", 1, .week),
                    fixed("(?:chaque mois|tous les mois)", 1, .month),
                    fixed("(?:chaque annee|tous les ans)", 1, .year),
                ]
                days = [
                    workweekRule("(?:en semaine|chaque jour de (?:la )?semaine|du lundi au vendredi)"),
                    named("(?:chaque|tous les|les|le) " + day + "(?:(?:,| et|, et) (?:le |les )?" + day + ")*"),
                ]
            } else {
                goals = [
                    goal(number + " times (?:a|per) week", .week),
                    fixedGoal("once (?:a|per) week", 1, .week),
                    fixedGoal("twice (?:a|per) week", 2, .week),
                    fixedGoal("once (?:a|per) day", 1, .day),
                ]
                cadences = [
                    every("every " + number + " days", .day),
                    every("every " + number + " weeks", .week),
                    every("every " + number + " months", .month),
                    every("every " + number + " years", .year),
                    fixed("every other day", 2, .day),
                    fixed("every other week", 2, .week),
                    fixed("(?:every day|each day|daily)", 1, .day),
                    fixed("(?:every week|each week|weekly)", 1, .week),
                    fixed("(?:every month|each month|monthly)", 1, .month),
                    fixed("(?:every year|each year|yearly|annually)", 1, .year),
                ]
                days = [
                    workweekRule("(?:every weekday|on weekdays|weekdays)"),
                    named("(?:every|each|on) " + day + "(?:(?:,| and|, and) " + day + ")*"),
                ]
            }
        }
    }

    private static let workweek: Set<Locale.Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]

    private static let englishNumbers = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7]
    private static let frenchNumbers = ["un": 1, "une": 1, "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "six": 6, "sept": 7]

    /// The weekday names of the locale's language, lower case and without accents.
    private static func weekdayNames(locale: Locale) -> [String: Locale.Weekday] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let weekdays: [Locale.Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
        var names: [String: Locale.Weekday] = [:]
        for (symbol, weekday) in zip(calendar.standaloneWeekdaySymbols, weekdays) {
            names[symbol.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: locale)] = weekday
        }
        return names
    }

    /// The sentence without what was read: trimmed, single spaces, first letter in upper case.
    private static func name(_ text: String, locale: Locale) -> String {
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;.:")))
        return trimmed.prefix(1).uppercased(with: locale) + trimmed.dropFirst()
    }
}

extension TaskDraft {
    /// A schedule the task form can show, with a goal that fits its days.
    var isSensible: Bool {
        (cadence?.isSensible ?? true) && (goal.map { $0.isSensible && $0 == $0.lowered(toFit: requirements.weekdays) } ?? true)
    }
}

extension Cadence {
    /// A count its unit offers.
    var isSensible: Bool {
        (1...interval.unit.maximumCount).contains(interval.count)
    }
}

extension Goal {
    /// Once a day, or 1 to 7 times a week.
    var isSensible: Bool {
        switch period {
        case .day: target == 1
        case .week: (1...7).contains(target)
        }
    }

    /// The target is at most the days the goal allows; none means any day.
    public func lowered(toFit weekdays: Set<Locale.Weekday>) -> Goal {
        weekdays.isEmpty ? self : Goal(target: min(target, weekdays.count), period: period)
    }
}
