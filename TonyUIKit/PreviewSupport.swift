#if DEBUG
import SwiftUI
import TonyUIModels

extension View {
    /// How every preview is shown: on the page background, in the light appearance the app forces.
    /// Debug builds only. Preview text is sample data, not translated.
    public func tonyPreview(padding: CGFloat = TonySpacing.page) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(TonyColor.surface)
            .tint(TonyColor.accentText)
            .preferredColorScheme(.light)
    }
}
extension TaskRowDataModel {
    static func preview(icon: String, title: String, subtitle: String, status: ChipDataModel, isNeglected: Bool = false) -> TaskRowDataModel {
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
#endif
