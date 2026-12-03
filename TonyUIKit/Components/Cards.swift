import SwiftUI
import TonyUIModels

/// A task in the Tasks tab: icon, name, cadence line and a status chip.
public struct TaskRow: View {
    private let model: TaskRowDataModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(_ model: TaskRowDataModel) {
        self.model = model
    }

    public var body: some View {
        HStack(spacing: TonySpacing.medium) {
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: "line.3.horizontal")
                    .tonyText(.labelLarge)
                    .foregroundStyle(TonyColor.ink)
                    .accessibilityHidden(true)
                IconCircle(icon: model.icon, isNeglected: model.isNeglected)
            }
            VStack(alignment: .leading, spacing: TonySpacing.hairline) {
                if dynamicTypeSize.isAccessibilitySize {
                    IconCircle(icon: model.icon, isNeglected: model.isNeglected)
                }
                Text(model.title).tonyText(.labelLarge).foregroundStyle(TonyColor.ink)
                Text(model.subtitle).tonyText(.caption).foregroundStyle(TonyColor.ink)
                if dynamicTypeSize.isAccessibilitySize {
                    Chip(model.status).padding(.top, TonySpacing.tight)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !dynamicTypeSize.isAccessibilitySize {
                Chip(model.status)
            }
        }
        .padding(.horizontal, TonySpacing.inset)
        .padding(.vertical, TonySpacing.medium)
        .glassCard(cornerRadius: TonyRadius.row)
        .accessibilityElement(children: .combine)
    }
}

/// A task to pick from a list: icon, name, cadence line and a chip. The whole row is the button.
public struct TaskPickRow: View {
    private let model: TaskPickRowDataModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(_ model: TaskPickRowDataModel) {
        self.model = model
    }

    public var body: some View {
        Button {
            model.pick.action.execute()
        } label: {
            HStack(spacing: TonySpacing.medium) {
                if !dynamicTypeSize.isAccessibilitySize {
                    IconCircle(icon: model.icon)
                }
                VStack(alignment: .leading, spacing: TonySpacing.hairline) {
                    Text(model.title).tonyText(.labelLarge).foregroundStyle(TonyColor.ink)
                    Text(model.subtitle).tonyText(.caption).foregroundStyle(TonyColor.ink)
                    if dynamicTypeSize.isAccessibilitySize, let chip = model.chip {
                        Chip(chip).padding(.top, TonySpacing.tight)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !dynamicTypeSize.isAccessibilitySize, let chip = model.chip {
                    Chip(chip)
                }
            }
            .padding(.horizontal, TonySpacing.inset)
            .padding(.vertical, TonySpacing.medium)
            .frame(minHeight: TonySize.touchTarget)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.pick.title)
        .accessibilityValue([model.subtitle, model.chip?.title].compactMap(\.self).joined(separator: ", "))
        .accessibilityIdentifier(ifPresent: model.pick.accessibilityIdentifier)
    }
}

/// One number with its caption.
public struct Stat: View {
    private let model: StatDataModel

    public init(_ model: StatDataModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: TonySpacing.xSmall) {
            Text(model.value).tonyText(.numeral).foregroundStyle(TonyColor.ink)
            Text(model.label).tonyText(.caption).foregroundStyle(TonyColor.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(TonySpacing.large)
        .glassCard(cornerRadius: TonyRadius.stat)
        .accessibilityElement(children: .combine)
    }
}

/// Progress of one area (Home, Plants, Training), with its state in words.
public struct AreaRow: View {
    private let model: AreaRowDataModel

    public init(_ model: AreaRowDataModel) {
        self.model = model
    }

    public var body: some View {
        HStack(spacing: TonySpacing.snug) {
            Text(model.name).tonyText(.label).foregroundStyle(TonyColor.ink)
            TonyColor.line
                .frame(height: TonySize.track)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        TonyColor.accent
                            .clipShape(.rect(cornerRadius: TonyRadius.track))
                            .frame(width: proxy.size.width * min(max(model.progress, 0), 1))
                    }
                }
                .clipShape(.rect(cornerRadius: TonyRadius.track))
                .accessibilityHidden(true)
            Text(model.status).tonyText(.caption).foregroundStyle(TonyColor.ink)
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// The see-through white card of rows and numbers, with its edge.
    public func glassCard(cornerRadius: CGFloat) -> some View {
        card(TonyColor.glass, cornerRadius: cornerRadius)
    }

    /// The solid white card of a panel that stands on its own, such as the routine or the calendar.
    public func raisedCard(cornerRadius: CGFloat) -> some View {
        card(TonyColor.surfaceRaised, cornerRadius: cornerRadius)
    }

    private func card(_ fill: Color, cornerRadius: CGFloat) -> some View {
        background(fill, in: .rect(cornerRadius: cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(TonyColor.glassEdge, lineWidth: TonySize.glassEdge)
            }
    }
}

#if DEBUG
#Preview("Task pick row") {
    let pick = ButtonDataModel(title: "Add Meal prep to today", action: Action(id: "preview") { _ in })
    VStack(spacing: 0) {
        TaskPickRow(TaskPickRowDataModel(id: UUID(), icon: "🥗", title: "Meal prep", subtitle: "Every Sunday", chip: ChipDataModel(title: "Thursday"), pick: pick))
        TaskPickRow(TaskPickRowDataModel(id: UUID(), icon: "🛏️", title: "Bed sheets", subtitle: "Every 2 weeks", chip: nil, pick: pick))
    }
    .raisedCard(cornerRadius: TonyRadius.row)
    .tonyPreview()
}

#Preview("Task row") {
    VStack(spacing: TonySpacing.small) {
        TaskRow(TaskRowDataModel.preview(icon: "🧺", title: "Laundry", subtitle: "Every week · wash, dry, fold", status: ChipDataModel(title: "Today")))
        TaskRow(
            TaskRowDataModel.preview(
                icon: "🥀",
                title: "Water the plants",
                subtitle: "Every 5 days after last time",
                status: ChipDataModel(title: "Due", style: .warning),
                isNeglected: true
            )
        )
    }
    .tonyPreview()
}

#Preview("Task row, largest text") {
    TaskRow(
        TaskRowDataModel.preview(
            icon: "🥀",
            title: "Water the plants",
            subtitle: "Every 5 days after last time",
            status: ChipDataModel(title: "Due", style: .warning),
            isNeglected: true
        )
    )
    .tonyPreview()
    .dynamicTypeSize(.accessibility5)
}

#Preview("Stat") {
    HStack(alignment: .top, spacing: TonySpacing.medium) {
        Stat(StatDataModel(value: "12", label: "tasks done"))
        Stat(StatDataModel(value: "2/4", label: "gym sessions"))
    }
    .tonyPreview()
}

#Preview("Area row") {
    VStack(spacing: TonySpacing.medium) {
        AreaRow(AreaRowDataModel(name: "Home", progress: 0.6, status: "Good"))
        AreaRow(AreaRowDataModel(name: "Plants", progress: 0.2, status: "Thirsty"))
    }
    .tonyPreview()
}
#endif
