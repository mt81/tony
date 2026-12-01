#if DEBUG
import Foundation
import TonyCore

extension PermissionViewModel {
    /// The permission sheet, for the calendar unless told otherwise, for previews.
    public static func preview(_ permission: Permission = .calendar, isRefused: Bool = false) -> PermissionViewModel {
        let status: PermissionStatus = isRefused ? .denied : .notDetermined
        let store = PermissionStore(providers: [PreviewPermissionProvider(permission: permission, fixedStatus: status)]) {}
        store.state.permission = permission
        store.state.statuses[permission] = status
        store.state.isAsking = true
        return PermissionViewModel(store: store, context: PresentationContext(now: .now, calendar: .current, locale: .current))
    }
}
#endif
