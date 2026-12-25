import AppKit
import Security

/// Gets a new version from GitHub and puts it in the place of this one. Rules: docs/updates.md.
@MainActor
final class Updater: ObservableObject {
    /// What it does now, for the menu and the settings window. nil = nothing.
    @Published private(set) var activity: String?
    private let restart: () -> Void
    private static let feed = URL(string: "https://api.github.com/repos/saitrogen/g12-driver/releases/latest")!

    init(restart: @escaping () -> Void) { self.restart = restart }

    struct Release: Decodable, Equatable {
        struct Asset: Decodable, Equatable { let name: String, browser_download_url: URL }
        let tag_name: String, body: String?, assets: [Asset]
        var version: String { tag_name.hasPrefix("v") ? String(tag_name.dropFirst()) : tag_name }
        var zip: URL? { assets.first { $0.name.hasSuffix(".zip") && $0.browser_download_url.scheme == "https" }?.browser_download_url }
    }
    struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    /// `asks` = false installs without a question, for a test of the whole way.
    func check(asks: Bool = true) {
        guard activity == nil else { return }
        activity = "Checking for updates…"
        Task {
            do {
                guard let r = try await Self.newest(), Self.isNewer(r.version, than: Model.version) else {
                    activity = nil; Log.write("Update: none newer than \(Model.version)")
                    if asks { Self.say("You have the newest version", "G12 Driver \(Model.version)") }
                    return
                }
                guard let zip = r.zip else { throw Problem("Version \(r.version) has no file to download yet. Try again later.") }
                if asks, !Self.wants(r) { activity = nil; return }
                activity = "Downloading version \(r.version)…"
                try await Self.install(zip, version: r.version, over: Bundle.main.bundleURL)
                Log.write("Update: \(Model.version) replaced by \(r.version)"); Log.flush()
                activity = "Restarting…"
                restart()
            } catch {
                activity = nil; Log.write("Update failed: \(error.localizedDescription)")
                if asks { Self.say("The update did not work", "\(error.localizedDescription)\n\nVersion \(Model.version) stays as it is.") }
            }
        }
    }

    /// nil = there is no release.
    private static func newest() async throws -> Release? {
        var q = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        q.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        q.setValue("G12Driver", forHTTPHeaderField: "User-Agent")
        let (data, answer) = try await URLSession.shared.data(for: q), code = (answer as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { return nil }
        guard code == 200 else { throw Problem(code == 403 || code == 429 ? "GitHub is busy. Try again in an hour." : "GitHub gave error \(code). Try again later.") }
        return try JSONDecoder().decode(Release.self, from: data)
    }

    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int]? {
            let p = s.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
            return p.contains { $0 == nil || $0! < 0 } ? nil : p.compactMap { $0 }
        }
        guard let x = parts(a), let y = parts(b) else { return false }
        for i in 0..<max(x.count, y.count) {
            let m = i < x.count ? x[i] : 0, n = i < y.count ? y[i] : 0
            if m != n { return m > n }
        }
        return false
    }

    // MARK: Install

    nonisolated private static func install(_ zip: URL, version: String, over app: URL) async throws {
        let files = FileManager.default
        guard app.pathExtension == "app", !app.path.contains("/AppTranslocation/"), files.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            throw Problem("Move G12 Driver to the Applications folder, open it there, and try again.")
        }
        let (file, answer) = try await URLSession.shared.download(from: zip)
        defer { try? files.removeItem(at: file) }
        guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("The download did not work. Try again later.") }
        // On the same disk as the app, so the exchange is one step.
        let work = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: work) }
        try unpack(file, to: work)
        guard let new = try files.contentsOfDirectory(at: work, includingPropertiesForKeys: nil).first(where: { $0.pathExtension == "app" }) else { throw Problem("The download has no app in it.") }
        try verify(new, version: version)
        _ = try files.replaceItemAt(app, withItemAt: new)
    }

    nonisolated private static func unpack(_ zip: URL, to folder: URL) throws {
        let p = Process()
        p.executableURL = URL(filePath: "/usr/bin/ditto"); p.arguments = ["-x", "-k", zip.path, folder.path]
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw Problem("The download is damaged. Try again.") }
    }

    /// Same maker as the running app, not changed, and the expected version.
    nonisolated static func verify(_ new: URL, version: String) throws {
        var me: SecCode?, mine: SecStaticCode?, rule: SecRequirement?, code: SecStaticCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &mine) == errSecSuccess, let mine,
              SecCodeCopyDesignatedRequirement(mine, [], &rule) == errSecSuccess, let rule else { throw Problem("This copy of the app has no signature, so it cannot check the update.") }
        try verify(new, version: version, rule: rule, code: &code)
    }
    nonisolated static func verify(_ new: URL, version: String, rule: SecRequirement, code: inout SecStaticCode?) throws {
        let strict = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCreateWithPath(new as CFURL, [], &code) == errSecSuccess, let code, SecStaticCodeCheckValidity(code, strict, rule) == errSecSuccess else {
            throw Problem("The download is not signed by the maker of this app, so it was not installed.")
        }
        // Read from the file: Bundle keeps old values.
        let info = NSDictionary(contentsOf: new.appending(path: "Contents/Info.plist"))
        guard info?["CFBundleShortVersionString"] as? String == version else { throw Problem("The download has the wrong version, so it was not installed.") }
    }

    // MARK: Messages

    private static func wants(_ r: Release) -> Bool {
        let a = NSAlert()
        a.messageText = "Version \(r.version) is ready"
        a.informativeText = "You have \(Model.version).\n\n" + String((r.body ?? "").replacingOccurrences(of: "**", with: "").prefix(900))
        a.addButton(withTitle: "Update and Restart"); a.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        return a.runModal() == .alertFirstButtonReturn
    }
    private static func say(_ title: String, _ text: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = text
        NSApp.activate(ignoringOtherApps: true); a.runModal()
    }
}
