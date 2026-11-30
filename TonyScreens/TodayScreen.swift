import SwiftUI
import TonyPresentation
import TonyUIKit
import TonyUIModels

/// The Today tab, drawn from its view model. Each part reads only its own values, so it redraws on its own.
public struct TodayScreen: View {
    private let viewModel: TodayViewModel

    public init(_ viewModel: TodayViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TonySpacing.section) {
                TodayHeader(viewModel: viewModel)
                TodayBriefing(viewModel: viewModel)
                TodayModeLine(viewModel: viewModel)
                TodayCalendar(viewModel: viewModel)
                TodayYesterday(viewModel: viewModel)
                TodayTimeline(viewModel: viewModel)
                TodayWhyNot(viewModel: viewModel)
                TodayNextDays(viewModel: viewModel)
                TodayTiles(viewModel: viewModel)
            }
            .padding(.horizontal, TonySpacing.page)
            .padding(.bottom, TonySpacing.section)
        }
        .background { PageBackground() }
        .floatingMenu(viewModel.add)
        .task { await viewModel.load() }
        .sheet(item: Binding(get: { viewModel.editor }, set: { if $0 == nil { viewModel.dismissEditor.execute() } })) { editor in
            TaskEditorScreen(editor)
        }
        .sheet(isPresented: Binding(get: { viewModel.addExisting != nil }, set: { if !$0 { viewModel.addExisting?.close.action.execute() } })) {
            if let addExisting = viewModel.addExisting {
                AddToTodayScreen(addExisting)
            }
        }
        .alert(viewModel.alert)
    }
}

private struct TodayHeader: View {
    let viewModel: TodayViewModel

    var body: some View {
        VStack(spacing: TonySpacing.large) {
            TonyImage()
                .frame(width: TonySize.tonyHeader, height: TonySize.tonyHeader)
            VStack(spacing: TonySpacing.tight) {
                Text(viewModel.date)
                    .tonyText(.bodySmall)
                Text(viewModel.headline.accented())
                    .tonyText(.display)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("todayHeadline")
            }
            .foregroundStyle(TonyColor.ink)
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) {
            MenuButton(viewModel.dayMenu)
        }
    }
}

private struct TodayBriefing: View {
    let viewModel: TodayViewModel

    var body: some View {
        Text(viewModel.briefing)
            .tonyText(.briefing)
            .foregroundStyle(TonyColor.ink)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(TonySpacing.page)
            .background(TonyColor.glass, in: .rect(cornerRadius: TonyRadius.panel))
            .accessibilityIdentifier("todayBriefing")
    }
}

private struct TodayModeLine: View {
    let viewModel: TodayViewModel

    var body: some View {
        if let line = viewModel.modeLine {
            NoticeLine(line)
        }
    }
}

private struct TodayCalendar: View {
    let viewModel: TodayViewModel

    var body: some View {
        if let calendar = viewModel.calendar {
            CalendarCard(calendar)
        }
    }
}

private struct TodayYesterday: View {
    let viewModel: TodayViewModel

    var body: some View {
        if let yesterday = viewModel.yesterday {
            YesterdayCard(yesterday)
        }
    }
}

private struct TodayTimeline: View {
    let viewModel: TodayViewModel

    var body: some View {
        let timeline = viewModel.timeline
        if !timeline.isEmpty {
            VStack(alignment: .leading, spacing: TonySpacing.large) {
                TodaySectionTitle(title: viewModel.timelineTitle)
                VStack(spacing: 0) {
                    ForEach(timeline) { entry in
                        TimelineItem(entry.item)
                            .dropDestination(for: String.self) { payloads, _ in
                                guard let drop = entry.dropAfter, let payload = payloads.first else { return false }
                                drop.action.execute(payload)
                                return true
                            }
                    }
                }
            }
        }
    }
}

/// Debug builds: why each task is not on today.
private struct TodayWhyNot: View {
    let viewModel: TodayViewModel

    var body: some View {
        let lines = viewModel.whyNotToday
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: TonySpacing.small) {
                Text(verbatim: "Not today, and why")
                    .tonyText(.heading)
                    .accessibilityAddTraits(.isHeader)
                ForEach(lines, id: \.self) { line in
                    Text(verbatim: line)
                        .tonyText(.bodySmall)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .foregroundStyle(TonyColor.ink)
            .padding(TonySpacing.page)
            .glassCard(cornerRadius: TonyRadius.panel)
        }
    }
}

private struct TodayNextDays: View {
    let viewModel: TodayViewModel

    var body: some View {
        let days = viewModel.nextDays
        if !days.isEmpty {
            VStack(alignment: .leading, spacing: TonySpacing.large) {
                TodaySectionTitle(title: viewModel.nextDaysTitle)
                VStack(spacing: 0) {
                    ForEach(days) { entry in
                        TimelineItem(entry.item)
                    }
                }
            }
            .padding(TonySpacing.page)
            .glassCard(cornerRadius: TonyRadius.panel)
        }
    }
}

private struct TodayTiles: View {
    let viewModel: TodayViewModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let tiles = viewModel.tiles
        if !tiles.isEmpty {
            VStack(alignment: .leading, spacing: TonySpacing.inset) {
                TodaySectionTitle(title: viewModel.tilesTitle)
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: TonySpacing.medium, alignment: .top),
                        count: dynamicTypeSize.isAccessibilitySize ? 1 : 2
                    ),
                    spacing: TonySpacing.inset
                ) {
                    ForEach(tiles) { tile in
                        Tile(tile.tile)
                    }
                }
            }
        }
    }
}

private struct TodaySectionTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .tonyText(.heading)
            .foregroundStyle(TonyColor.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

#if DEBUG
#Preview("Today") {
    TodayScreen(.preview())
        .tonyPreview(padding: 0)
}

#Preview("Today, calendar not connected") {
    TodayScreen(.preview(canAllowCalendar: true))
        .tonyPreview(padding: 0)
}

#Preview("Today, nothing planned") {
    TodayScreen(.preview(hasTasks: false, canAllowCalendar: true))
        .tonyPreview(padding: 0)
}

#Preview("Today, largest text") {
    TodayScreen(.preview())
        .tonyPreview(padding: 0)
        .dynamicTypeSize(.accessibility5)
}

#Preview("Today, already done?") {
    TodayScreen(.preview(justAdded: true))
        .tonyPreview(padding: 0)
}

#Preview("Today, keep today lighter") {
    TodayScreen(.preview(mode: .lighter))
        .tonyPreview(padding: 0)
}

#Preview("Today, answer not saved") {
    TodayScreen(.preview(failure: true))
        .tonyPreview(padding: 0)
}
#endif
