#if DEBUG
import SwiftUI
import TonyUIModels

/// Invented timeline data to play with in the previews.
enum TimelineSamples {
    // Rails, from Figma.
    static let overdueRail = RGBColour(red: 1, green: 0.62, blue: 0.04)
    static let todayRail = RGBColour(red: 0.59, green: 0.18, blue: 0.95)
    static let upcomingRail = RGBColour(red: 0.36, green: 0.37, blue: 0.41)
    // Task rings, from Figma's area colours.
    static let green = RGBColour(red: 0.65, green: 0.93, blue: 0.70)
    static let indigo = RGBColour(red: 0.80, green: 0.71, blue: 1)
    static let blue = RGBColour(red: 0.68, green: 0.77, blue: 1)
    static let pink = RGBColour(red: 1, green: 0.76, blue: 0.86)
    static let teal = RGBColour(red: 0.55, green: 0.90, blue: 0.93)
    // Calendars.
    static let calendarBlue = RGBColour(red: 0.11, green: 0.68, blue: 0.97)
    static let calendarPurple = RGBColour(red: 0.69, green: 0.32, blue: 0.87)
    static let calendarOrange = RGBColour(red: 1, green: 0.58, blue: 0)
    static let calendarGrey = RGBColour(red: 0.80, green: 0.81, blue: 0.85)

    static let overdue = TimelineSectionDataModel(
        id: "overdue",
        railColour: overdueRail,
        header: .titled(title: "Overdue", subtitle: "Drag and drop to a new day to schedule"),
        items: [
            .task(.init(id: "car-ticket", title: "Pay the car ticket", detail: "Due on Monday", colour: green)),
            .task(.init(id: "cake", title: "Make the cake", detail: "Due yesterday", colour: indigo))
        ]
    )

    static let today = TimelineSectionDataModel(
        id: "wed-11",
        railColour: todayRail,
        header: .day(number: "11", weekday: "WED", accessibilityLabel: "Wednesday 11 November"),
        items: [
            .task(.init(id: "laundry", title: "Start a load of laundry", detail: "8:30 · before your meetings", colour: blue)),
            .event(.init(id: "scrum-11", title: "Daily scrum", time: "10:00 – 10:15", colour: calendarBlue)),
            .event(.init(id: "sync-11", title: "Weekly sync", time: "10:15 – 10:45", colour: calendarPurple)),
            .event(.init(id: "one-to-one", title: "1:1", time: "10:45 – 11:00", colour: calendarOrange)),
            .task(.init(id: "plants", title: "Water the plants", detail: "3:30 · 5 days since last time", colour: green)),
            .task(.init(id: "gym-11", title: "Gym", detail: nil, colour: pink))
        ]
    )

    static let tomorrow = TimelineSectionDataModel(
        id: "thu-12",
        railColour: upcomingRail,
        header: .day(number: "12", weekday: "THU", accessibilityLabel: "Thursday 12 November"),
        items: [
            .task(.init(id: "meal-prep", title: "Meal prep", detail: "7:00", colour: teal)),
            .task(.init(id: "gym-12", title: "Gym", detail: "8:15", colour: pink)),
            .event(.init(id: "scrum-12", title: "Daily scrum", time: "10:00 – 10:15", colour: calendarBlue)),
            .event(.init(id: "no-colour", title: "Dentist", time: "2:00 – 2:30", colour: calendarGrey))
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
