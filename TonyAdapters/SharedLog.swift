import Foundation
import TonyCore

/// The log files in the app group container: one per process, since two processes appending to one file would overwrite each other.
public enum SharedLog {
    public static func url(of process: String) -> URL? {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: TonyCore.appGroupIdentifier) else { return nil }
        let directory = container.appending(path: "Logs", directoryHint: .isDirectory)
        guard (try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)) != nil else { return nil }
        return directory.appending(path: "\(process).log")
    }
}
