import SwiftUI
import TonyLog
import TonyUIKit

/// The developer screens. Their text is for developers, so it is in English and not translated.
public struct DebugRoot: View {
    /// What the logs screens read; the subjects are declared by the modules that log them.
    public struct Logs {
        let recording: RecordingDestination
        let plan: Subject
        let notifications: Subject
        let refresh: Subject

        public init(recording: RecordingDestination, plan: Subject, notifications: Subject, refresh: Subject) {
            self.recording = recording
            self.plan = plan
            self.notifications = notifications
            self.refresh = refresh
        }
    }

    public struct Actions {
        let fireNotification: @MainActor () async -> Void
        let rescheduleNotifications: @MainActor () async -> Void
        let replan: @MainActor () async -> Void

        public init(
            fireNotification: @escaping @MainActor () async -> Void,
            rescheduleNotifications: @escaping @MainActor () async -> Void,
            replan: @escaping @MainActor () async -> Void
        ) {
            self.fireNotification = fireNotification
            self.rescheduleNotifications = rescheduleNotifications
            self.replan = replan
        }
    }

    private let logs: Logs
    private let modelCheck: AnyView
    private let calendarCheck: AnyView
    private let actions: Actions
    @State private var showsPlanCheck = false

    public init(logs: Logs, modelCheck: AnyView, calendarCheck: AnyView, actions: Actions) {
        self.logs = logs
        self.modelCheck = modelCheck
        self.calendarCheck = calendarCheck
        self.actions = actions
    }

    public var body: some View {
        NavigationStack {
            List {
                row("Model check") { modelCheck }
                row("Calendar check") { calendarCheck }
                row("Plan check") { log("Plan check", logs.plan) }
                row("Notification check") {
                    log("Notification check", logs.notifications)
                        .safeAreaInset(edge: .top) {
                            HStack {
                                Button { Task { await actions.fireNotification() } } label: { Text(verbatim: "Fire one in 5 s") }
                                Spacer()
                                Button { Task { await actions.rescheduleNotifications() } } label: { Text(verbatim: "Reschedule now") }
                            }
                            .buttonStyle(.bordered)
                            .padding(.horizontal, TonySpacing.page)
                            .padding(.vertical, TonySpacing.small)
                            .background(TonyColor.surface)
                        }
                }
                row("Refresh log") { log("Refresh log", logs.refresh) }
                Button {
                    Task {
                        await actions.replan()
                        showsPlanCheck = true
                    }
                } label: {
                    Text(verbatim: "Replan")
                }
                .accessibilityIdentifier("replan")
                row("Component gallery") { ComponentGallery() }
            }
            .scrollContentBackground(.hidden)
            .background(TonyColor.surface)
            .navigationTitle(Text(verbatim: "Debug"))
            .navigationDestination(isPresented: $showsPlanCheck) { log("Plan check", logs.plan) }
        }
    }

    private func row<Destination: View>(_ title: String, @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            Text(verbatim: title)
        }
    }

    private func log(_ title: String, _ subject: Subject) -> LogScreen {
        LogScreen(title: title, subjects: [subject], recording: logs.recording)
    }
}
