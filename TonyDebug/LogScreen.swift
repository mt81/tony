import SwiftUI
import TonyLog
import TonyUIKit

/// The entries of some subjects, newest first, as one text block that selects and copies whole. English, not translated.
public struct LogScreen: View {
    private let title: String
    private let subjects: [Subject]
    private let recording: RecordingDestination
    @State private var filter: Subject?

    public init(title: String, subjects: Set<Subject>, recording: RecordingDestination) {
        self.title = title
        self.subjects = subjects.sorted { $0.rawValue < $1.rawValue }
        self.recording = recording
    }

    public var body: some View {
        let shown = shownEntries
        ScrollView {
            VStack(alignment: .leading, spacing: TonySpacing.medium) {
                if subjects.count > 1 {
                    Picker(selection: $filter) {
                        Text(verbatim: "All").tag(Subject?.none)
                        ForEach(subjects, id: \.self) { subject in
                            Text(verbatim: subject.rawValue).tag(Subject?.some(subject))
                        }
                    } label: {
                        Text(verbatim: "Subject")
                    }
                    .pickerStyle(.segmented)
                }
                Text(Self.text(of: shown))
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(TonySpacing.page)
        }
        .background(TonyColor.surface)
        .navigationTitle(Text(verbatim: title))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                ShareLink(item: shown.map(Self.line(of:)).joined(separator: "\n"))
                Button(role: .destructive) {
                    recording.clear()
                } label: {
                    Text(verbatim: "Clear")
                }
            }
        }
    }

    private var shownEntries: [Entry] {
        let selected = filter.map { [$0] } ?? Set(subjects)
        return recording.entries.reversed().filter { !$0.subjects.isDisjoint(with: selected) }
    }

    private static func line(of entry: Entry) -> String {
        let time = entry.date.formatted(Date.VerbatimFormatStyle(
            format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
            timeZone: .current,
            calendar: .current
        ))
        return "\(time) \(entry.message)"
    }

    private static func text(of entries: [Entry]) -> AttributedString {
        var text = AttributedString()
        for (index, entry) in entries.enumerated() {
            var line = AttributedString(line(of: entry) + (index < entries.count - 1 ? "\n" : ""))
            switch entry.level {
            case .error: line.foregroundColor = .red
            case .debug: line.foregroundColor = .secondary
            case .info: break
            }
            text += line
        }
        return text
    }
}
