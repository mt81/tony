import Foundation
import TonyCore

/// The log file the app and the extensions write to, in the app group container.
public enum SharedLog {
    public static var url: URL? {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: TonyCore.appGroupIdentifier) else { return nil }
        let directory = container.appending(path: "Logs", directoryHint: .isDirectory)
        guard (try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)) != nil else { return nil }
        return directory.appending(path: "tony.log")
    }
}
