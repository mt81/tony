import SwiftUI
import TonyPresentation
import TonyUIKit
import TonyUIModels

/// the evaluation set and its report, to check the on-device model on a device.
public struct ModelCheckScreen: View {
    private let model: ModelCheckScreenDataModel

    public init(_ model: ModelCheckScreenDataModel) {
        self.model = model
    }

    public var body: some View {
        List {
            Section {
                Text(model.availability)
                    .tonyText(.label)
                    .accessibilityIdentifier("modelAvailability")
                ButtonView(model.run)
                if let report = model.report {
                    Text(report)
                        .tonyText(.caption)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("modelReport")
                    ShareLink(model.shareReport, item: report)
                }
            }
            Section {
                ForEach(model.extensionChecks, id: \.self) { line in
                    Text(line).tonyText(.caption)
                }
            }
            Section {
                ForEach(model.rows) { row in
                    VStack(alignment: .leading, spacing: TonySpacing.xSmall) {
                        Text(row.title)
                            .tonyText(.labelLarge)
                            .foregroundStyle(TonyColor.ink)
                        Text(row.input)
                            .tonyText(.caption)
                            .foregroundStyle(TonyColor.muted)
                        if let output = row.output {
                            Text(output)
                                .tonyText(.body)
                                .foregroundStyle(TonyColor.ink)
                        }
                        Text(row.verdict)
                            .tonyText(.labelSmall)
                            .foregroundStyle(row.hasPassed == false ? TonyColor.warning : TonyColor.accentText)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(TonyColor.surface)
        .navigationTitle(model.title)
        .onAppear { model.onAppear.execute() }
    }
}

#if DEBUG
private extension ModelCheckScreenDataModel {
    static var sample: ModelCheckScreenDataModel {
        ModelCheckScreenDataModel(
            title: "Model check",
            availability: "Model: available",
            run: ButtonDataModel(title: "Run the evaluation set", action: Action(id: "preview") { _ in }),
            report: "Tony model evaluation\niOS 27.2 · iPhone · 2026-11-15\n\nBriefings (en): 9 of 10 pass · median 1.84 s · slowest 2.71 s\n\nTotal: 50 of 52 pass (96%)",
            shareReport: "Share the report",
            rows: [
                .init(id: "B1 en", title: "B1 en", input: "Tuesday 10 November\n08:00 Water the plants. The first moment that fits.", output: "Start with the plants at 8:00.", verdict: "pass · 1.84 s", hasPassed: true),
                .init(id: "T1 en", title: "T1 en", input: "Water the plants every 5 days", output: "Water · no cadence", verdict: "fail · 0.92 s · name has no \"plants\"", hasPassed: false),
                .init(id: "R1 en", title: "R1 en", input: "I work at the office on Tuesdays and Thursdays", output: nil, verdict: "not run", hasPassed: nil),
            ],
            extensionChecks: ["Widget: has not run yet"],
            onAppear: Action(id: "preview") { _ in }
        )
    }
}

#Preview("Model check") {
    NavigationStack {
        ModelCheckScreen(.sample)
    }
    .tonyPreview(padding: 0)
}
#endif
