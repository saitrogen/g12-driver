import AppKit
import G12Core
import ServiceManagement

@MainActor
final class Model: ObservableObject {
    static let oldDriver = "PenYee.TabletDriver"

    @Published var settings: Settings { didSet { if settings != oldValue { save(); apply() } } }
    @Published private(set) var connected = false
    @Published private(set) var openFailed = false
    @Published private(set) var trusted = AXIsProcessTrusted()
    @Published private(set) var oldDriverRunning = false
    @Published private(set) var startsAtLogin = SMAppService.mainApp.status == .enabled
    @Published var paused = false { didSet { apply() } }
    @Published private(set) var message: String?

    private let tablet: Tablet
    private static let file = URL.applicationSupportDirectory.appending(path: "G12 Driver/settings.json")

    init() {
        let s = Self.load()
        settings = s
        tablet = Tablet(settings: s, mapping: Mapping(settings: s, screen: Self.bounds(s)))
        tablet.onConnection = { [weak self] c in MainActor.assumeIsolated { self?.connected = c } }
        tablet.onOpenError = { [weak self] f in MainActor.assumeIsolated { self?.openFailed = f } }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.apply() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [tablet] _ in tablet.stop() }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        refresh(); apply()
        if !trusted { askForPermission() }
    }

    var status: String {
        if oldDriverRunning { return "Paused: the old driver is running" }
        if !trusted { return "Needs Accessibility permission" }
        if openFailed { return "Cannot read the tablet (check Input Monitoring)" }
        if !connected { return "Tablet not connected" }
        return paused ? "Paused" : "Tablet ready"
    }
    var working: Bool { connected && trusted && !oldDriverRunning && !paused && !openFailed }

    private func refresh() {
        let t = AXIsProcessTrusted(), o = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.oldDriver).isEmpty
        if t != trusted || o != oldDriverRunning { trusted = t; oldDriverRunning = o; apply() }
        let login = SMAppService.mainApp.status == .enabled
        if login != startsAtLogin { startsAtLogin = login }
    }

    private func apply() {
        tablet.apply(settings: settings, mapping: Mapping(settings: settings, screen: Self.bounds(settings)),
                     paused: paused || oldDriverRunning || !trusted)
    }

    func askForPermission() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    func quitOldDriver() {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.oldDriver).forEach { $0.forceTerminate() }
    }

    func setStartsAtLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; message = nil }
        catch { message = error.localizedDescription }
        startsAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: Displays

    static func displays() -> [(id: String, name: String)] {
        NSScreen.screens.compactMap { s in uuid(of: s).map { ($0, s.localizedName) } }
    }
    private static func number(of s: NSScreen) -> CGDirectDisplayID? {
        s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
    private static func uuid(of s: NSScreen) -> String? {
        guard let n = number(of: s), let u = CGDisplayCreateUUIDFromDisplayID(n)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, u) as String
    }
    private static func bounds(_ s: Settings) -> CGRect {
        let main = CGDisplayBounds(CGMainDisplayID())
        guard let want = s.display else { return main }
        let all = NSScreen.screens.filter { want == "all" || uuid(of: $0) == want }.compactMap(number).map(CGDisplayBounds)
        return all.dropFirst().reduce(all.first ?? main) { $0.union($1) }
    }

    // MARK: Settings file

    private static func load() -> Settings {
        guard let d = try? Data(contentsOf: file) else { return Settings() }
        if let s = try? JSONDecoder().decode(Settings.self, from: d), s.penButtons.count == 2, s.tabletButtons.count == 12 { return s }
        NSLog("G12 settings file is not readable. A copy is kept as settings.bad.json.")
        try? d.write(to: file.deletingLastPathComponent().appending(path: "settings.bad.json"))
        return Settings()
    }
    private func save() {
        do {
            try FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
            try e.encode(settings).write(to: Self.file, options: .atomic)
            message = nil
        } catch { message = "Settings not saved: \(error.localizedDescription)" }
    }
}
