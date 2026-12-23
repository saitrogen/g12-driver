import Foundation

/// A small text log at ~/Library/Logs/G12 Driver.log. It never holds what you write or type.
enum Log {
    static let file = URL.libraryDirectory.appending(path: "Logs/G12 Driver.log")
    private static let old = URL.libraryDirectory.appending(path: "Logs/G12 Driver.old.log")
    private static let queue = DispatchQueue(label: "g12.log")

    static func write(_ text: String) {
        let line = "\(Date().formatted(.iso8601.dateTimeSeparator(.space).timeZoneSeparator(.colon)))  \(text)\n"
        queue.async {
            let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
            if size > 200_000 { try? FileManager.default.removeItem(at: old); try? FileManager.default.moveItem(at: file, to: old) }
            if let h = try? FileHandle(forWritingTo: file) {
                defer { try? h.close() }
                _ = try? h.seekToEnd(); try? h.write(contentsOf: Data(line.utf8))
            } else { try? Data(line.utf8).write(to: file) }
        }
    }
    /// Waits until everything is in the file.
    static func flush() { queue.sync {} }
}
