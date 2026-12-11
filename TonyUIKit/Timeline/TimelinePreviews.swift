#if DEBUG
import SwiftUI
import TonyUIModels

/// Invented timeline data to play with in the previews.
enum TimelineSamples {
    static let blue = CalendarColour(red: 0.11, green: 0.68, blue: 0.97)
    static let purple = CalendarColour(red: 0.69, green: 0.32, blue: 0.87)
    static let orange = CalendarColour(red: 1, green: 0.58, blue: 0)

    static let overdue = TimelineSectionDataModel(
        id: "overdue",
        rail: .overdue,
        header: .titled(title: "Overdue", subtitle: "Drag and drop to a new day to schedule"),
        items: [
            .task(.init(id: "car-ticket", title: "Pay the car ticket", detail: "Due on Monday", colour: .green)),
            .task(.init(id: "cake", title: "Make the cake", detail: "Due yesterday", colour: .indigo))
        ]
    )

    static let today = TimelineSectionDataModel(
        id: "wed-11",
        rail: .today,
        header: .day(number: "11", weekday: "WED", accessibilityLabel: "Wednesday 11 November"),
        items: [
            .task(.init(id: "laundry", title: "Start a load of laundry", detail: "8:30 · before your meetings", colour: .blue)),
            .event(.init(id: "scrum-11", title: "Daily scrum", time: "10:00 – 10:15", colour: blue)),
            .event(.init(id: "sync-11", title: "Weekly sync", time: "10:15 – 10:45", colour: purple)),
            .event(.init(id: "one-to-one", title: "1:1", time: "10:45 – 11:00", colour: orange)),
            .task(.init(id: "plants", title: "Water the plants", detail: "3:30 · 5 days since last time", colour: .green)),
            .task(.init(id: "gym-11", title: "Gym", detail: nil, colour: .orange))
        ]
    )

    static let tomorrow = TimelineSectionDataModel(
        id: "thu-12",
        rail: .upcoming,
        header: .day(number: "12", weekday: "THU", accessibilityLabel: "Thursday 12 November"),
        items: [
            .task(.init(id: "meal-prep", title: "Meal prep", detail: "7:00", colour: .teal)),
            .task(.init(id: "gym-12", title: "Gym", detail: "8:15", colour: .orange)),
            .event(.init(id: "scrum-12", title: "Daily scrum", time: "10:00 – 10:15", colour: blue)),
            .event(.init(id: "no-colour", title: "Dentist", time: "2:00 – 2:30", colour: nil))
        ]
    )

    static let timeline = TimelineDataModel(sections: [overdue, today, tomorrow])
}

#Preview("Timeline") {
    ScrollView {
        TimelineView(TimelineSamples.timeline)
    }
    .tonyPreview(padding: TonySpacing.small)
}

#Preview("Timeline, largest text") {
    ScrollView {
        TimelineView(TimelineSamples.timeline)
    }
    .tonyPreview(padding: TonySpacing.small)
    .dynamicTypeSize(.accessibility5)
}

#Preview("Timeline section") {
    TimelineSectionView(TimelineSamples.overdue)
        .tonyPreview(padding: TonySpacing.small)
}
#endif
