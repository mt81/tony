import SwiftUI
import TonyPresentation
import TonyUIKit
import TonyUIModels

/// today's weather and blocks as the scheduler sees them, to check the calendar and weather on a device.
public struct CalendarDebugScreen: View {
    private let model: CalendarDebugScreenDataModel

    public init(_ model: CalendarDebugScreenDataModel) {
        self.model = model
    }

    public var body: some View {
        List {
            Section {
                Text(model.access)
                    .tonyText(.label)
                    .accessibilityIdentifier("calendarAccess")
                Text(model.weather)
                    .tonyText(.label)
                    .accessibilityIdentifier("weather")
                ForEach(model.places, id: \.title) { place in
                    ButtonView(place)
                }
                if let requestAccess = model.requestAccess {
                    ButtonView(requestAccess)
                }
                ButtonView(model.refresh)
            } footer: {
                if let plannedAt = model.plannedAt {
                    Text(plannedAt)
                }
            }
            Section {
                ForEach(model.rows) { row in
                    VStack(alignment: .leading, spacing: TonySpacing.hairline) {
                        Text(row.time)
                            .tonyText(.labelLarge)
                            .foregroundStyle(row.isBusy ? TonyColor.warning : TonyColor.ink)
                        Text(row.detail)
                            .tonyText(.caption)
                            .foregroundStyle(TonyColor.muted)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(TonyColor.surface)
        .navigationTitle(model.title)
        .onAppear { model.onAppear.execute() }
    }
}

#if DEBUG
private extension CalendarDebugScreenDataModel {
    static var sample: CalendarDebugScreenDataModel {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        return CalendarDebugScreenDataModel(
            title: "Calendar check",
            access: "Calendar access: not asked yet",
            weather: "Weather today in Paris: rain",
            places: [
                ButtonDataModel(title: "Use Paris", accessibilityIdentifier: "placeParis", action: Action(id: "preview") { _ in }),
                ButtonDataModel(title: "Clear the city", accessibilityIdentifier: "clearPlace", action: Action(id: "preview") { _ in })
            ],
            requestAccess: ButtonDataModel(title: "Ask for calendar access", action: Action(id: "preview") { _ in }),
            refresh: ButtonDataModel(title: "Read the calendar again", action: Action(id: "preview") { _ in }),
            plannedAt: "Read at 8:00",
            rows: [
                .init(id: start, time: "0:00 to 7:00", detail: "Free · night · home", isBusy: false),
                .init(id: start.addingTimeInterval(1), time: "10:00 to 11:00", detail: "Busy · 3 events merged · workday · home", isBusy: true),
                .init(id: start.addingTimeInterval(2), time: "11:00 to 17:00", detail: "Partly available · workday · home", isBusy: false)
            ],
            onAppear: Action(id: "preview") { _ in }
        )
    }
}

#Preview("Calendar check") {
    NavigationStack {
        CalendarDebugScreen(.sample)
    }
    .tonyPreview(padding: 0)
}
#endif
