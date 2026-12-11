import SwiftUI
import TonyUIModels

/// The timeline: its sections, top to bottom.
public struct TimelineView: View {
    private let model: TimelineDataModel

    public init(_ model: TimelineDataModel) {
        self.model = model
    }

    public var body: some View {
        VStack(spacing: TonySpacing.small) {
            ForEach(model.sections) { section in
                TimelineSectionView(section)
            }
        }
    }
}

#if DEBUG
#Preview("Timeline") {
    ScrollView {
        TimelineView(TimelineSamples.timeline)
    }
    .tonyPreview(padding: TonySpacing.small)
}

#Preview("Timeline, largest text") {
    ScrollView {
        TimelineView(TimelineSamples.timeline)
    }
    .tonyPreview(padding: TonySpacing.small)
    .dynamicTypeSize(.accessibility5)
}
#endif
