import SwiftUI
import TonyUIModels

/// One card of the timeline: a coloured rail on its left, then its header and items.
public struct TimelineSectionView: View {
    private let model: TimelineSectionDataModel

    public init(_ model: TimelineSectionDataModel) {
        self.model = model
    }

    public var body: some View {
        HStack(spacing: 0) {
            Color(model.railColour)
                .frame(width: TonySize.timelineRail)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: TonySpacing.inset) {
                header
                VStack(alignment: .leading, spacing: TonySpacing.inset) {
                    ForEach(model.items) { item in
                        TimelineItemView(item)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, TonySpacing.inset)
            .padding(.trailing, TonySpacing.large)
            .padding(.vertical, TonySpacing.inset)
        }
        .background(TonyColor.surfaceRaised)
        .clipShape(.rect(cornerRadius: TonyRadius.timelineSection))
    }

    @ViewBuilder
    private var header: some View {
        switch model.header {
        case .day(let number, let weekday, let accessibilityLabel):
            HStack(spacing: TonySpacing.small) {
                Text(number).tonyText(.heading)
                Text(weekday).tonyText(.labelSmall)
            }
            .foregroundStyle(TonyColor.ink)
            .padding(.vertical, TonySpacing.small)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityAddTraits(.isHeader)
        case .titled(let title, let subtitle):
            VStack(alignment: .leading, spacing: TonySpacing.small) {
                Text(title)
                    .tonyText(.heading)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle).tonyText(.labelSmall)
                }
            }
            .foregroundStyle(TonyColor.ink)
        }
    }
}

#if DEBUG
#Preview("Timeline section, titled") {
    TimelineSectionView(TimelineSamples.overdue)
        .tonyPreview(padding: TonySpacing.small)
}

#Preview("Timeline section, day") {
    TimelineSectionView(TimelineSamples.tomorrow)
        .tonyPreview(padding: TonySpacing.small)
}
#endif
