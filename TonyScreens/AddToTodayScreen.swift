import SwiftUI
import TonyUIKit
import TonyUIModels

/// The sheet that adds an existing task to today: a search field, then the tasks not planned today and those already today.
public struct AddToTodayScreen: View {
    private let model: AddToTodayDataModel

    public init(_ model: AddToTodayDataModel) {
        self.model = model
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: TonySpacing.section) {
                    ForEach(model.sections) { section in
                        AddToTodaySection(section: section)
                    }
                }
                .padding(.horizontal, TonySpacing.page)
                .padding(.vertical, TonySpacing.large)
            }
            .background(TonyColor.surface)
            .navigationTitle(model.title)
            .toolbarTitleDisplayMode(.inline)
            .searchable(
                text: Binding(get: { model.search.text }, set: { model.search.onChange.execute($0) }),
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: model.search.prompt ?? model.search.title
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ButtonView(model.close)
                }
            }
        }
    }
}

private struct AddToTodaySection: View {
    let section: TaskPickSectionDataModel

    var body: some View {
        VStack(alignment: .leading, spacing: TonySpacing.small) {
            Text(section.title)
                .tonyText(.label)
                .foregroundStyle(TonyColor.muted)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, TonySpacing.medium)
            VStack(spacing: 0) {
                ForEach(section.rows) { row in
                    TaskPickRow(row)
                }
            }
            .raisedCard(cornerRadius: TonyRadius.row)
        }
    }
}

#if DEBUG
#Preview("Add to today") {
    AddToTodayScreen(PreviewSamples.addToToday())
}

#Preview("Add to today, largest text") {
    AddToTodayScreen(PreviewSamples.addToToday())
        .dynamicTypeSize(.accessibility5)
}
#endif
