import AppKit
import UniformTypeIdentifiers

@objc final class SADatabaseFilePicker: NSObject {
    private static let extensions = ["sqlite", "sqlite3", "db", "db3", "s3db"]

    @objc static func recognizesExtension(_ fileExtension: String) -> Bool {
        extensions.contains(fileExtension.lowercased())
    }

    @objc static func contentTypes(including otherExtensions: [String]) -> [UTType] {
        (extensions + otherExtensions).compactMap { UTType(filenameExtension: $0) }
    }

    @objc static func choosePath() -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.message = NSLocalizedString("Choose a SQLite database file to open",
                                          comment: "Message in the database file picker")
        panel.prompt = NSLocalizedString("Open", comment: "Open button")
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}
