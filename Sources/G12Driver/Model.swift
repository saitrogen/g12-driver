import AppKit
import G12Core
import IOKit.hid
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
final class Model: ObservableObject {
    nonisolated static let oldDriver = "PenYee.TabletDriver"

    @Published var settings: Settings { didSet { if settings != oldValue { save(); apply() } } }
    @Published private(set) var connected = false
    @Published private(set) var openFailed = false
    @Published private(set) var trusted = AXIsProcessTrusted()
    @Published private(set) var canRead = Model.inputAllowed()
    /// Buttons that are down now. Same numbers as `Engine.onPressed`.
    @Published private(set) var pressed: Set<Int> = []
    @Published var tab = Tab.general { didSet { if tab != oldValue { if calibrating { endCalibration(save: false) }; apply() } } }
    @Published private(set) var oldDriverRunning = false
    @Published private(set) var startsAtLogin = false
    @Published private(set) var health = Tablet.Health()
    @Published private(set) var calibrating = false
    @Published var paused = false { didSet { apply(); tellTutorial() } }
    @Published private(set) var message: String?

    enum Tab { case general, buttons, wheel, area, pen, health }
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"

    private let tablet: Tablet
    private let hint = Hint()
    private let guides = GuideOverlay()
    private let ink = InkOverlay()
    private let wheel = WheelOverlay()
    private let tutorial = Tutorial()
    private(set) lazy var updater = Updater { [weak self] in self?.restart() }
    /// The pen draws on the clear sheet.
    @Published private(set) var drawing = false
    @Published private(set) var frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    private var lastStatus = ""
    private var timer: Timer?
    private static let file = URL.applicationSupportDirectory.appending(path: "G12 Driver/settings.json")

    init() {
        let s = Self.load()
        settings = s
        tablet = Tablet(settings: s, mapping: Mapping(settings: s, screen: Self.bounds(s)))
        tablet.onConnection = { [weak self] c in MainActor.assumeIsolated { self?.connected = c; self?.refresh(); if !c { self?.endDrawingIfGone() } } }
        tablet.onOpenError = { [weak self] f in MainActor.assumeIsolated { self?.openFailed = f; self?.refresh() } }
        tablet.onPressed = { [weak self] p in MainActor.assumeIsolated { self?.pressed = p; self?.tutorial.saw(.pressed(p)) } }
        tablet.onAction = { [weak self] slot, a in
            MainActor.assumeIsolated {
                guard let self, self.settings.showsNames else { return }
                self.hint.show(slot: slot, action: a, group: self.groupName)
            }
        }
        tablet.onGuide = { [guides, tutorial] g in MainActor.assumeIsolated { guides.show(g); tutorial.saw(.guide(g)) } }
        tablet.onDrawing = { [weak self] on in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.drawing = on; self.tutorial.saw(.drawing(on))
                if on { self.ink.start(on: Self.bounds(self.settings)); self.wheel.prepare(self.settings.wheel) } else {
                    if self.ink.shown > 0 { Log.write(String(format: "Drawing on the screen: %d changes shown, %d late, longest wait %.0f ms", self.ink.shown, self.ink.late, self.ink.longest * 1000)) }
                    self.ink.stop(); self.wheel.close()
                }
                self.apply()
            }
        }
        tablet.onInk = { [weak self] s, t in MainActor.assumeIsolated { if let self, self.drawing { self.ink.show(s, time: t); self.tutorial.saw(.ink(s)) } } }
        tablet.onWheel = { [weak self] w in MainActor.assumeIsolated { if let self { self.wheel.show(self.drawing ? w : nil, sheet: self.ink.sheet); self.tutorial.saw(.wheel(w)) } } }
        tablet.onNextScreen = { [weak self] in MainActor.assumeIsolated { self?.useNextScreen() } }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { self?.frontApp = app; self?.apply() }
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let app = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                if app == Self.oldDriver { MainActor.assumeIsolated { self?.refresh() } }
            }
        }
        // macOS sends this when the Accessibility list changes. The new value is ready a moment later.
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.accessibility.api"), object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.refresh() }
        }
        workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [tablet] _ in tablet.willSleep() }
        workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [tablet] _ in tablet.didWake() }
        NSEvent.isMouseCoalescingEnabled = false // the test page needs every pen point
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.apply() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [tablet] _ in
            tablet.stop(); Recovery.normalQuit(); Log.write("Normal quit"); Log.flush()
        }
        Log.write("G12 Driver \(Self.version) started")
        refresh(); apply()
        if !trusted { askForPermission() }
        if !canRead { IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }
    }

    var status: String {
        if oldDriverRunning { return "Paused: the old driver is running" }
        if !trusted { return "Needs Accessibility permission" }
        if !canRead { return "Needs Input Monitoring permission" }
        if openFailed { return "Cannot read the tablet (see the log)" }
        if !connected { return "Tablet not connected" }
        return paused ? "Paused" : "Tablet ready"
    }
    var working: Bool { connected && canRead && trusted && !oldDriverRunning && !paused && !openFailed }

    private func refresh() {
        let t = AXIsProcessTrusted(), o = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.oldDriver).isEmpty
        if t != trusted || o != oldDriverRunning { trusted = t; oldDriverRunning = o; apply() }
        let r = Self.inputAllowed()
        if r != canRead { canRead = r }
        if openFailed && canRead { openFailed = false; tablet.reopen() }
        if status != lastStatus { lastStatus = status; Log.write("Status: \(status)") }
        tellTutorial()
        // Notifications report most changes. The timer is only for the rest: often while something is wrong, else seldom.
        let fine = trusted && canRead && !openFailed, wait = fine ? 60.0 : 2.0
        if timer?.timeInterval != wait {
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: wait, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
            timer?.tolerance = wait / 4
        }
    }

    func openTutorial() { tutorial.open(settings: settings, model: self); apply() }
    private func tellTutorial() { if working { tutorial.saw(.ready) } else { tutorial.tabletIsGone() } }

    /// Asking macOS for this is slow, so only the settings window does it.
    func readStartsAtLogin() { startsAtLogin = SMAppService.mainApp.status == .enabled }

    // MARK: Health and calibration

    func readHealth() { tablet.health { [weak self] h in MainActor.assumeIsolated { if let self, h != self.health { self.health = h } } } }
    func startCalibration() { calibrating = true; health.reach = nil; tablet.calibrate(true) }
    func endCalibration(save: Bool) {
        if save, let r = health.reach, r.isValid {
            settings.reach = r
            Log.write("Calibration: left \(r.left), right \(r.right), top \(r.top), bottom \(r.bottom)")
        }
        calibrating = false; tablet.calibrate(false)
    }

    func releaseEverything() {
        let all = settings.profiles.flatMap { ($0.penButtons + $0.tabletButtons + $0.holdButtons).compactMap { $0 } } + settings.penButtons + settings.tabletButtons + settings.holdButtons
        SystemEvents().releaseAll(keys: Set(all.compactMap { if case let .key(code, _, _, _) = $0 { code } else { nil } }))
    }

    /// The drawing stays when the cable is loose, but not for ever.
    private func endDrawingIfGone() {
        guard drawing else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in if let self, !self.connected { self.stopDrawing() } }
    }

    func stopDrawing() { tablet.stopDrawing() }

    /// Settings: a wheel in its real size, without drawing. nil = close it.
    func showTrial(_ w: Wheel?) { if !drawing { wheel.show(w, sheet: InkSheet()) } }
    func openHealth() { tab = .health; StatusItem.openSettings() }

    private func apply() {
        if drawing { ink.place(on: Self.bounds(settings)) }
        tablet.apply(settings: settings.resolved(for: frontApp), mapping: Mapping(settings: settings, screen: Self.bounds(settings)),
                     paused: paused || oldDriverRunning || !trusted, identifying: identifying)
    }

    /// In the Buttons tab, a pressed button lights up in the picture and does nothing else.
    private var identifying: Bool { tab == .buttons && frontApp == Bundle.main.bundleIdentifier && !drawing && !tutorial.isOpen }
    var needsRestart: Bool { !trusted || !canRead || openFailed }
    private var front: NSRunningApplication? { frontApp.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first } }
    var frontName: String { front?.localizedName ?? "No app" }
    var frontIcon: NSImage? { front?.icon }
    /// The button group in use now.
    var groupName: String { drawing ? "Drawing on the screen" : settings.profile(for: frontApp)?.name ?? "All other apps" }

    /// The buttons that work now.
    var buttons: Settings.ButtonSet {
        if drawing { return settings.inkButtons }
        let s = settings.resolved(for: frontApp)
        return .init(penButtons: s.penButtons, tabletButtons: s.tabletButtons, holdButtons: s.holdButtons)
    }

    private static func inputAllowed() -> Bool { IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted }

    func askForPermission() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    func openInputMonitoring() {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }

    func showLog() { NSWorkspace.shared.open(Log.file) }

    /// macOS applies some permission changes only to a new start of the app.
    func restart() {
        let c = NSWorkspace.OpenConfiguration(); c.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: c) { _, error in
            DispatchQueue.main.async { if error == nil { NSApp.terminate(nil) } }
        }
    }

    func quitOldDriver() {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.oldDriver).forEach { $0.forceTerminate() }
    }

    func setStartsAtLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; message = nil }
        catch { message = error.localizedDescription }
        readStartsAtLogin()
    }

    // MARK: Apps with their own buttons

    static func runningApps() -> [(id: String, name: String)] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
            .compactMap { a in a.bundleIdentifier.map { ($0, a.localizedName ?? $0) } }
            .sorted { $0.1.localizedCaseInsensitiveCompare($1.1) == .orderedAscending }
    }
    static func appName(_ id: String) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { $0.deletingPathExtension().lastPathComponent }
    }
    /// An app belongs to one group only, so this also takes it out of its old group.
    func add(app: String, to group: String) {
        var s = settings
        for i in s.profiles.indices {
            s.profiles[i].apps.removeAll { $0 == app }
            if s.profiles[i].id == group { s.profiles[i].apps.append(app) }
        }
        settings = s
    }
    func chooseApp(for group: String) {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.application]; p.directoryURL = URL(filePath: "/Applications")
        if p.runModal() == .OK, let u = p.url, let id = Bundle(url: u)?.bundleIdentifier { add(app: id, to: group) }
    }
    func newGroup() -> String {
        let id = UUID().uuidString
        settings.profiles.append(Profile(id: id, name: "New Group", apps: []))
        return id
    }

    // MARK: Displays

    private func useNextScreen() {
        let ids = Self.displays().map(\.id)
        guard ids.count > 1 else { return }
        let main = NSScreen.screens.first { Self.number(of: $0) == CGMainDisplayID() }.flatMap(Self.uuid)
        let now = ids.firstIndex(of: settings.display ?? main ?? "") ?? -1
        settings.display = ids[(now + 1) % ids.count]
    }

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

    static func load() -> Settings {
        guard let d = try? Data(contentsOf: file) else { return Settings() }
        if let s = try? JSONDecoder().decode(Settings.self, from: d) { return s }
        Log.write("The settings file is not readable. A copy is kept as settings.bad.json.")
        try? d.write(to: file.deletingLastPathComponent().appending(path: "settings.bad.json"))
        return Settings()
    }
    func exportSettings() {
        let p = NSSavePanel()
        p.allowedContentTypes = [.json]; p.nameFieldStringValue = "G12 settings.json"
        guard p.runModal() == .OK, let u = p.url else { return }
        do { try Self.encoded(settings).write(to: u, options: .atomic); message = nil }
        catch { message = "Backup not saved: \(error.localizedDescription)" }
    }
    func importSettings() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.json]
        guard p.runModal() == .OK, let u = p.url else { return }
        do { settings = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: u)); message = nil }
        catch { message = "This file is not a G12 settings backup. Nothing changed." }
    }
    private static func encoded(_ s: Settings) throws -> Data {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(s)
    }
    private func save() {
        do {
            try FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Self.encoded(settings).write(to: Self.file, options: .atomic)
            message = nil
        } catch { message = "Settings not saved: \(error.localizedDescription)" }
    }
}
