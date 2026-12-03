import Foundation
import TonyUIModels

extension TaskRowDataModel {
    public static func preview(icon: String, title: String, subtitle: String, status: ChipDataModel, isNeglected: Bool = false) -> TaskRowDataModel {
        TaskRowDataModel(
            id: UUID(),
            icon: icon,
            title: title,
            subtitle: subtitle,
            status: status,
            isNeglected: isNeglected,
            accessibilityIdentifier: title,
            open: Action(id: "preview") { _ in },
            done: ButtonDataModel(title: "Done", systemImage: "checkmark", action: Action(id: "preview") { _ in }),
            delete: ButtonDataModel(title: "Delete", role: .destructive, action: Action(id: "preview") { _ in })
        )
    }
}
