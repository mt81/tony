import Foundation

/// A debug screen that shows what the calendar and the weather give the scheduler today.
public struct CalendarDebugScreenDataModel {
    public struct Row: Identifiable, Hashable, Sendable {
        public var id: Date
        public var time: String
        public var detail: String
        public var isBusy: Bool

        public init(id: Date, time: String, detail: String, isBusy: Bool) {
            self.id = id
            self.time = time
            self.detail = detail
            self.isBusy = isBusy
        }
    }

    public var title: String
    public var access: String
    public var weather: String
    /// Saves a sample city for the weather, or clears it.
    public var places: [ButtonDataModel]
    /// Nil once the user has answered the system prompt.
    public var requestAccess: ButtonDataModel?
    public var refresh: ButtonDataModel
    public var plannedAt: String?
    public var rows: [Row]
    public var onAppear: any Executable<Void>

    public init(
        title: String,
        access: String,
        weather: String,
        places: [ButtonDataModel],
        requestAccess: ButtonDataModel?,
        refresh: ButtonDataModel,
        plannedAt: String?,
        rows: [Row],
        onAppear: any Executable<Void>
    ) {
        self.title = title
        self.access = access
        self.weather = weather
        self.places = places
        self.requestAccess = requestAccess
        self.refresh = refresh
        self.plannedAt = plannedAt
        self.rows = rows
        self.onAppear = onAppear
    }
}

extension CalendarDebugScreenDataModel: Equatable {
    public static func == (lhs: CalendarDebugScreenDataModel, rhs: CalendarDebugScreenDataModel) -> Bool {
        lhs.title == rhs.title
            && lhs.access == rhs.access
            && lhs.weather == rhs.weather
            && lhs.places == rhs.places
            && lhs.requestAccess == rhs.requestAccess
            && lhs.refresh == rhs.refresh
            && lhs.plannedAt == rhs.plannedAt
            && lhs.rows == rhs.rows
            && lhs.onAppear.isEqual(to: rhs.onAppear)
    }
}
