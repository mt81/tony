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
        // A list, so the agenda's tasks move by drag, within a day and across days, and show their actions on a swipe.
        List {
            Group {
                TodayHeader(viewModel: viewModel)
                TodayBriefing(viewModel: viewModel)
                TodayModeLine(viewModel: viewModel)
                TodayCalendar(viewModel: viewModel)
                TodayYesterday(viewModel: viewModel)
            }
            .plainRow(gapBelow: TonySpacing.page)
            TodayTimeline(viewModel: viewModel)
            TodayNextDays(viewModel: viewModel)
            AreasChart(title: viewModel.areasTitle)
                .plainRow(gapBelow: TonySpacing.section)
        }
        .listStyle(.plain)
        .reorderContainer(for: TodayViewModel.TimelineEntry.self, in: String.self) { difference in
            guard let entryID = difference.sources.first else { return }
            let before: String? =
                switch difference.destination.position {
                case .before(let id): id
                case .end: nil
                }
            viewModel.drop.execute(TodayViewModel.Drop(entryID: entryID, dayID: difference.destination.collectionID, before: before))
        }
        // The drop spots show from the moment a task is lifted.
        .onDragSessionUpdated { session in
            switch session.phase {
            case .initial:
                if let entryID = session.draggedItemIDs(for: String.self).first {
                    viewModel.startDrag.execute(entryID)
                }
            case .ended, .dataTransferCompleted:
                viewModel.endDrag.execute()
            default:
                break
            }
        }
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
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
            QuestionView(calendar)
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

/// Today's card of the agenda.
private struct TodayTimeline: View {
    let viewModel: TodayViewModel

    var body: some View {
        AgendaDayRows(id: TodayViewModel.todayID, date: viewModel.today, isToday: true, entries: viewModel.timeline)
    }
}

private struct TodayNextDays: View {
    let viewModel: TodayViewModel

    var body: some View {
        ForEach(viewModel.nextDays) { day in
            AgendaDayRows(id: day.id, date: day.date, isToday: false, entries: day.entries)
        }
    }
}

/// A day's card, a row per entry so its tasks move by drag and show their actions on a swipe.
private struct AgendaDayRows: View {
    let id: String
    let date: AgendaDateDataModel
    let isToday: Bool
    let entries: [TodayViewModel.TimelineEntry]

    var body: some View {
        ForEach(entries) { entry in
            AgendaItem(entry.item)
                .agendaCard(date: date, isToday: isToday, isFirst: entry.id == entries.first?.id, isLast: entry.id == entries.last?.id)
                .padding(.bottom, entry.id == entries.last?.id ? TonySpacing.small : 0)
                .moveDisabled(!entry.isMovable)
        }
        .reorderable(collectionID: id)
        // Reorderable rows take the list row settings from their ForEach.
        .plainRow(gapBelow: 0, margin: TonySpacing.small)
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
