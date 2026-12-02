import SwiftUI
import TonyPresentation
import TonyUIKit
import TonyUIModels

/// The Today tab, drawn from its view model. Each part reads only its own values, so it redraws on its own.
public struct TodayScreen: View {
    private let viewModel: TodayViewModel
    /// Where each drop target is in the list, and the one the dragged task is over.
    @State private var targetFrames: [String: CGRect] = [:]
    @State private var hoveredTarget: String?

    public init(_ viewModel: TodayViewModel) {
        self.viewModel = viewModel
    }

    /// The spots and swappable tasks of the agenda, by entry.
    private var dropTargets: [String: DropSpotDataModel] {
        let entries = viewModel.timeline + viewModel.nextDays.flatMap(\.entries)
        return Dictionary(
            uniqueKeysWithValues: entries.compactMap { entry in
                switch entry.item {
                case .dropSpot(let spot): (entry.id, spot)
                case .task(let task): task.swap.map { (entry.id, $0) }
                default: nil
                }
            }
        )
    }

    private func targetEntryID(at location: CGPoint) -> String? {
        let targets = dropTargets
        return targetFrames.first { targets[$0.key] != nil && $0.value.contains(location) }?.key
    }

    public var body: some View {
        // A list, so the agenda's tasks are dragged to a drop spot or another task, and show their actions on a swipe.
        List {
            Group {
                TodayHeader(viewModel: viewModel)
                TodayBriefing(viewModel: viewModel)
                TodayModeLine(viewModel: viewModel)
                TodayCalendar(viewModel: viewModel)
                TodayHealth(viewModel: viewModel)
                TodayYesterday(viewModel: viewModel)
            }
            .plainRow(gapBelow: TonySpacing.page)
            TodayTimeline(viewModel: viewModel, frames: $targetFrames, hovered: hoveredTarget)
            TodayNextDays(viewModel: viewModel, frames: $targetFrames, hovered: hoveredTarget)
            AreasChart(title: viewModel.areasTitle)
                .plainRow(gapBelow: TonySpacing.section)
        }
        .listStyle(.plain)
        .dragContainer(for: DraggedEntry.self) { ids in ids.map(DraggedEntry.init) }
        // The list keeps the drops of its rows, so it takes them all and finds the target under the finger.
        .coordinateSpace(.named("agendaList"))
        .dropDestination(for: String.self) { _, session in
            targetEntryID(at: session.location).flatMap { dropTargets[$0] }?.drop.execute()
            hoveredTarget = nil
        }
        .onDropSessionUpdated { session in
            switch session.phase {
            case .entering, .active: hoveredTarget = targetEntryID(at: session.location)
            default: hoveredTarget = nil
            }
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

private struct TodayHealth: View {
    let viewModel: TodayViewModel

    var body: some View {
        if let health = viewModel.health {
            AccessCard(health)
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
    @Binding var frames: [String: CGRect]
    let hovered: String?

    var body: some View {
        AgendaDayRows(date: viewModel.today, isToday: true, entries: viewModel.timeline, frames: $frames, hovered: hovered)
    }
}

private struct TodayNextDays: View {
    let viewModel: TodayViewModel
    @Binding var frames: [String: CGRect]
    let hovered: String?

    var body: some View {
        ForEach(viewModel.nextDays) { day in
            AgendaDayRows(date: day.date, isToday: false, entries: day.entries, frames: $frames, hovered: hovered)
        }
    }
}

/// A day's card, a row per entry so its tasks are dragged and show their actions on a swipe.
private struct AgendaDayRows: View {
    let date: AgendaDateDataModel
    let isToday: Bool
    let entries: [TodayViewModel.TimelineEntry]
    @Binding var frames: [String: CGRect]
    let hovered: String?

    var body: some View {
        ForEach(entries) { entry in
            let row = AgendaItem(entry.item)
                .agendaCard(date: date, isToday: isToday, isFirst: entry.id == entries.first?.id, isLast: entry.id == entries.last?.id)
                .padding(.bottom, entry.id == entries.last?.id ? TonySpacing.small : 0)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("agendaList")) } action: { frames[entry.id] = $0 }
                .overlay {
                    if hovered == entry.id {
                        RoundedRectangle(cornerRadius: TonyRadius.card).fill(TonyColor.areaGreen.opacity(TonyOpacity.dropSpot)).allowsHitTesting(false)
                    }
                }
            if entry.isMovable {
                row.draggable(containerItemID: entry.id)
            } else {
                row
            }
        }
        .plainRow(gapBelow: 0, margin: TonySpacing.small)
    }
}

/// What a dragged task carries; the drop targets act on the dragged task the view model holds, not on this.
private struct DraggedEntry: Identifiable, Transferable {
    let id: String

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(exporting: \.id)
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

#Preview("Today, Health not asked") {
    TodayScreen(.preview(canAllowHealth: true))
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
