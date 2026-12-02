#if DEBUG
import SwiftUI
import TonyCore
import TonyPresentation
import TonyScreens
import TonyUIKit

/// Debug builds only: the developer screens, in their own tab. Their text is for developers, so it is in English and not translated.
struct DebugTab: View {
    let stores: AppStores?
    @State private var modelCheck = Store<ModelCheckFeature>(state: ModelCheckFeature.State(), environment: ModelCheckEnvironment.live)

    var body: some View {
        NavigationStack {
            List {
                NavigationLink {
                    StoreView(now: { Date() }, dataModel: modelCheck.dataModel, content: ModelCheckScreen.init)
                } label: {
                    Text(verbatim: "Model check")
                }
                if let stores {
                    NavigationLink {
                        StoreView(now: stores.now, dataModel: stores.calendarDebug.dataModel, content: CalendarDebugScreen.init)
                    } label: {
                        Text(verbatim: "Calendar check")
                    }
                    NavigationLink {
                        PlanCheckView(coordinator: stores.coordinator)
                    } label: {
                        Text(verbatim: "Plan check")
                    }
                    NavigationLink {
                        NotificationCheckView(coordinator: stores.coordinator)
                    } label: {
                        Text(verbatim: "Notification check")
                    }
                    NavigationLink {
                        RefreshLogView()
                    } label: {
                        Text(verbatim: "Refresh log")
                    }
                    NavigationLink {
                        StoreView(now: stores.now, dataModel: { TodayViewModel(store: stores.today, context: $0) }) { viewModel in
                            ReasonsView(title: "Today, and why", lines: viewModel.whyToday)
                        }
                    } label: {
                        Text(verbatim: "Today, and why")
                    }
                    NavigationLink {
                        StoreView(now: stores.now, dataModel: { TodayViewModel(store: stores.today, context: $0) }) { viewModel in
                            ReasonsView(title: "Not today, and why", lines: viewModel.whyNotToday)
                        }
                    } label: {
                        Text(verbatim: "Not today, and why")
                    }
                    // Today shows the new plan through the plans it follows.
                    Button {
                        Task { await stores.coordinator.replanToday() }
                    } label: {
                        Text(verbatim: "Replan today")
                    }
                    .accessibilityIdentifier("replanToday")
                }
                NavigationLink {
                    ComponentGallery()
                } label: {
                    Text(verbatim: "Component gallery")
                }
            }
            .scrollContentBackground(.hidden)
            .background(TonyColor.surface)
            .navigationTitle(Text(verbatim: "Debug"))
        }
    }
}

/// When the background refresh ran, newest first.
private struct RefreshLogView: View {
    @State private var lines: [String] = []

    var body: some View {
        List(lines.indices, id: \.self) { index in
            Text(verbatim: lines[index])
                .font(.caption.monospaced())
                .textSelection(.enabled)
        }
        .navigationTitle(Text(verbatim: "Refresh log"))
        .toolbar {
            ShareLink(item: lines.joined(separator: "\n"))
        }
        .task {
            lines = RefreshLogFile.load().entries.map { entry in
                "\(entry.date.formatted(date: .abbreviated, time: .standard)) · \(entry.trigger.rawValue) · \(entry.duration.formatted(.number.precision(.fractionLength(1)))) s"
            }
        }
    }
}

/// Why each task is, or is not, on today's plan.
private struct ReasonsView: View {
    let title: String
    let lines: [String]

    var body: some View {
        List(lines, id: \.self) { line in
            Text(verbatim: line)
                .font(.caption.monospaced())
                .textSelection(.enabled)
        }
        .navigationTitle(Text(verbatim: title))
    }
}

/// Why each task is or is not on each of the 7 days, as the planner sees it now.
private struct PlanCheckView: View {
    let coordinator: PlanCoordinator
    @State private var lines: [String] = []

    var body: some View {
        List(lines.indices, id: \.self) { index in
            Text(verbatim: lines[index])
                .font(.caption.monospaced())
                .textSelection(.enabled)
        }
        .navigationTitle(Text(verbatim: "Plan check"))
        .toolbar {
            ShareLink(item: lines.joined(separator: "\n"))
        }
        .task {
            lines = await coordinator.planCheck()
        }
        .refreshable {
            lines = await coordinator.planCheck()
        }
    }
}
#endif
