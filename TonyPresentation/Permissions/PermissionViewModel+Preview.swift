#if DEBUG
import Foundation
import TonyCore

extension PermissionViewModel {
    /// The permission sheet, for the calendar unless told otherwise, for previews.
    public static func preview(isHealth: Bool = false, isRefused: Bool = false) -> PermissionViewModel {
        let permission: Permission = isHealth ? .health : .calendar
        let status: PermissionStatus = isRefused ? .denied : .notDetermined
        let store = PermissionStore(providers: [PreviewPermissionProvider(permission: permission, fixedStatus: status)]) {}
        store.state.permission = permission
        store.state.statuses[permission] = status
        store.state.isAsking = true
        return PermissionViewModel(store: store, context: PresentationContext(now: .now, calendar: .current, locale: .current))
    }
}
#endif
