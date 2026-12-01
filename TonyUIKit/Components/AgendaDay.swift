import SwiftUI
import TonyUIModels

/// A later day of the agenda: a card with the date on the left and the day's meetings and tasks.
public struct AgendaDay: View {
    private let model: AgendaDayDataModel

    public init(_ model: AgendaDayDataModel) {
        self.model = model
    }

    public var body: some View {
        VStack(spacing: TonySpacing.inset) {
            ForEach(model.items.indices, id: \.self) { index in
                AgendaItem(model.items[index])
            }
        }
        .agendaCard(date: model.date, isToday: false, isFirst: true, isLast: true)
    }
}

/// The strip on the left of a day in the agenda, with its weekday and day.
struct AgendaDateRail: View {
    let model: AgendaDateDataModel?
    let isToday: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let model {
                Text(model.weekday).tonyText(.labelSmall)
                Text(model.day).tonyText(.heading)
            }
        }
        .foregroundStyle(TonyColor.ink)
        .padding(.top, model == nil ? 0 : TonySpacing.page)
        .frame(width: TonySize.dateRail)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(isToday ? TonyColor.railToday : TonyColor.railUpcoming)
        // It doesn't grow past the largest standard size, so the day keeps its room; the header says the date too.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model?.accessibilityLabel ?? "")
        .accessibilityAddTraits(.isHeader)
        .accessibilityHidden(model == nil)
    }
}

extension View {
    /// A slice of a day's card in the agenda: the date strip on its left, white on its right.
    /// A day in a list is a card cut into rows: only its first row has the date and the top corners, and only its last the bottom ones.
    public func agendaCard(date: AgendaDateDataModel?, isToday: Bool, isFirst: Bool, isLast: Bool) -> some View {
        let radius = TonyRadius.tile
        return HStack(spacing: 0) {
            AgendaDateRail(model: isFirst ? date : nil, isToday: isToday)
            frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, TonySpacing.inset)
                .padding(.trailing, TonySpacing.large)
                .padding(.top, isFirst ? TonySpacing.inset : 0)
                .padding(.bottom, TonySpacing.inset)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(TonyColor.surfaceRaised)
        }
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: isFirst ? radius : 0,
                bottomLeadingRadius: isLast ? radius : 0,
                bottomTrailingRadius: isLast ? radius : 0,
                topTrailingRadius: isFirst ? radius : 0
            )
        )
    }
}

/// "How things are": a petal for each area of life, drawn as in Figma.
public struct AreasChart: View {
    private let title: String

    /// Each petal and where it sits on the Figma drawing.
    private static let petals: [(name: String, frame: CGRect)] = [
        ("AreaPlants", CGRect(x: 104.19, y: 2, width: 136.719, height: 116.84)),
        ("AreaTraining", CGRect(x: 208.88, y: 31.85, width: 125.534, height: 124.294)),
        ("AreaSupplements", CGRect(x: 208.88, y: 168, width: 125.534, height: 124.288)),
        ("AreaSleep", CGRect(x: 104.19, y: 209.16, width: 136.719, height: 116.84)),
        ("AreaHome", CGRect(x: 15.64, y: 168, width: 125.534, height: 124.288)),
        ("AreaBedSheets", CGRect(x: 15.64, y: 31.85, width: 125.534, height: 124.693)),
    ]
    private static let drawing = CGSize(width: 353, height: 328)

    public init(title: String) {
        self.title = title
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: TonySpacing.inset) {
            Text(title)
                .tonyText(.heading)
                .foregroundStyle(TonyColor.ink)
                .accessibilityAddTraits(.isHeader)
            Color.clear
                .aspectRatio(Self.drawing.width / Self.drawing.height, contentMode: .fit)
                .overlay {
                    GeometryReader { proxy in
                        let scale = proxy.size.width / Self.drawing.width
                        ZStack(alignment: .topLeading) {
                            ForEach(Self.petals, id: \.name) { petal in
                                Image(petal.name, bundle: .design)
                                    .resizable()
                                    .frame(width: petal.frame.width * scale, height: petal.frame.height * scale)
                                    .offset(x: petal.frame.minX * scale, y: petal.frame.minY * scale)
                            }
                        }
                    }
                }
                .frame(maxWidth: Self.drawing.width)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
        }
    }
}

#if DEBUG
#Preview("Agenda day") {
    ScrollView {
        VStack(spacing: TonySpacing.small) {
            VStack(spacing: TonySpacing.inset) {
                ForEach(AgendaSamples.today.indices, id: \.self) { index in
                    AgendaItem(AgendaSamples.today[index])
                }
            }
            .agendaCard(date: AgendaDateDataModel(weekday: "WED", day: "11", accessibilityLabel: "Wednesday 11 November"), isToday: true, isFirst: true, isLast: true)
            AgendaDay(
                AgendaDayDataModel(
                    id: "thursday",
                    date: AgendaDateDataModel(weekday: "THU", day: "12", accessibilityLabel: "Thursday 12 November"),
                    items: [
                        .event(.init(title: "Daily scrum", time: "10:00 – 10:15", colour: CalendarColour(red: 0.11, green: 0.68, blue: 0.97))),
                        .task(.init(title: "Gym", reason: "4 times a week", colour: .orange)),
                    ]
                )
            )
            AgendaDay(
                AgendaDayDataModel(
                    id: "sunday",
                    date: AgendaDateDataModel(weekday: "SUN", day: "15", accessibilityLabel: "Sunday 15 November"),
                    items: [.nothingPlanned(title: "Nothing planned", detail: "Rest day")]
                )
            )
            AreasChart(title: "How things are")
        }
    }
    .tonyPreview(padding: TonySpacing.small)
}
#endif
