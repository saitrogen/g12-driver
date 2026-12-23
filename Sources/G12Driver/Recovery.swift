import Foundation

/// Starts the app again after a crash. A second, sleeping copy of the program waits at the end of a pipe.
/// The app writes "q" there before a normal quit. If the pipe closes without it, the app crashed.
enum Recovery {
    private static let flag = "--guard", recovered = "--recovered"
    /// More crashes than this in a row, each soon after the start, and the app stays closed.
    private static let limit = 3, soon = 60.0
    nonisolated(unsafe) private static var pipe: Pipe?

    static var isGuard: Bool { CommandLine.arguments.contains(flag) }
    /// How many times in a row the app came back after a crash. 0 = a normal start.
    static var count: Int {
        let a = CommandLine.arguments
        return a.firstIndex(of: recovered).flatMap { a.indices.contains($0 + 1) ? Int(a[$0 + 1]) : nil } ?? 0
    }

    static func start() {
        signal(SIGPIPE, SIG_IGN)
        let p = Process(), line = Pipe()
        p.executableURL = Bundle.main.executableURL
        p.arguments = [flag, recovered, String(count)]
        p.standardInput = line; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run(); pipe = line } catch { Log.write("Auto-recovery is off: \(error.localizedDescription)") }
    }
    static func normalQuit() { try? pipe?.fileHandleForWriting.write(contentsOf: Data("q".utf8)) }

    static func runGuard() -> Never {
        signal(SIGINT, SIG_IGN)
        let began = Date(), last = FileHandle.standardInput.readDataToEndOfFile()
        if !last.isEmpty { exit(0) }
        let n = Date().timeIntervalSince(began) < soon ? count + 1 : 1
        if n > limit { Log.write("The app crashed \(n) times in a row. It stays closed."); Log.flush(); exit(1) }
        Log.write("The app stopped without a normal quit. Starting it again (\(n))"); Log.flush()
        let open = Process()
        open.executableURL = URL(filePath: "/usr/bin/open")
        open.arguments = ["-n", Bundle.main.bundlePath, "--args", recovered, String(n)]
        try? open.run(); open.waitUntilExit()
        exit(0)
    }
}
