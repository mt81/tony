import Foundation
import TonyCore

/// The request for the briefing a morning notification carries: that day's plan as of the time of the notification.
enum MorningBriefing {
    static func request(for planned: PlannedDay, dayOffset: Int, at notificationDate: Date, calendar: Calendar, locale: Locale) -> BriefingRequest {
        BriefingRequest(instructions: "", header: [], items: [], footer: [], allowedMinutes: [], otherTaskNames: [])
    }
}
