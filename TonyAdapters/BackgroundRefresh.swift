import BackgroundTasks
import TonyCore

public enum BackgroundRefresh {
    public static let identifier = "net.matteougolini.tony.refresh"

    /// iOS decides when to run it, never before `RefreshSchedule.nextRun`; a request not yet run is replaced by the new one.
    public static func submit(after now: Date, calendar: Calendar = .current) async {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = RefreshSchedule.nextRun(after: now, calendar: calendar)
        try? await BGTaskScheduler.shared.submitTaskRequest(request)
    }
}
