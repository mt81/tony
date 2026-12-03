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
        // A list, so the timeline's tasks move by drag and show their actions on a swipe.
        List {
            Group {
                TodayHeader(viewModel: viewModel)
                TodayBriefing(viewModel: viewModel)
                TodayModeLine(viewModel: viewModel)
                TodayQuestions(viewModel: viewModel)
                TodayHealth(viewModel: viewModel)
                TodayYesterday(viewModel: viewModel)
            }
            .plainRow(gapBelow: TonySpacing.page)
            TodayTimeline(viewModel: viewModel)
            TodayNextDays(viewModel: viewModel)
            AreasChart(title: viewModel.areasTitle)
                .plainRow(gapBelow: TonySpacing.section)
        }
        .listStyle(.plain)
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

private struct TodayQuestions: View {
    let viewModel: TodayViewModel

    var body: some View {
        if let calendar = viewModel.calendar {
            QuestionView(calendar)
        }
        if let notifications = viewModel.notifications {
            QuestionView(notifications)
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

/// Today's card of the agenda, a row per entry so tasks move by drag and show their actions on a swipe.
private struct TodayTimeline: View {
    let viewModel: TodayViewModel

    var body: some View {
        let timeline = viewModel.timeline
        let today = viewModel.today
        ForEach(timeline) { entry in
            AgendaItem(entry.item)
                .agendaCard(date: today, isToday: true, isFirst: entry.id == timeline.first?.id, isLast: entry.id == timeline.last?.id)
                .moveDisabled(!entry.isMovable)
                .plainRow(gapBelow: entry.id == timeline.last?.id ? TonySpacing.small : 0, margin: TonySpacing.small)
        }
        .onMove { viewModel.move.execute(Move(source: $0, destination: $1)) }
    }
}

/// Each later day's card, a row per entry so its tasks show their actions on a swipe.
private struct TodayNextDays: View {
    let viewModel: TodayViewModel

    var body: some View {
        ForEach(viewModel.nextDays) { day in
            ForEach(day.entries) { entry in
                AgendaItem(entry.item)
                    .agendaCard(date: day.date, isToday: false, isFirst: entry.id == day.entries.first?.id, isLast: entry.id == day.entries.last?.id)
                    .plainRow(gapBelow: entry.id == day.entries.last?.id ? TonySpacing.small : 0, margin: TonySpacing.small)
            }
        }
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
    TodayScreen(.preview(isLighter: true))
        .tonyPreview(padding: 0)
}

#Preview("Today, answer not saved") {
    TodayScreen(.preview(failure: true))
        .tonyPreview(padding: 0)
}
#endif
