import Foundation
import G12Core
import IOKit.hid

/// Reads the G12 on its own thread, so a busy window cannot delay the pen.
final class Tablet: @unchecked Sendable {
    /// Called on the main queue.
    var onConnection: (@Sendable (Bool) -> Void)?
    var onOpenError: (@Sendable (Bool) -> Void)?
    var onPressed: (@Sendable (Set<Int>) -> Void)?
    var onAction: (@Sendable (Int, Action) -> Void)?
    var onGuide: (@Sendable (Guide) -> Void)?
    var onDrawing: (@Sendable (Bool) -> Void)?
    var onInk: (@Sendable (InkSheet, Double) -> Void)?
    var onWheel: (@Sendable (Wheel?) -> Void)?
    var onNextScreen: (@Sendable () -> Void)?

    private let sink = SystemEvents()
    // Everything below is used only on the tablet thread.
    private var engine: Engine!
    private var paused = true
    private var gotData = false
    private var timer: CFRunLoopTimer!
    private var ticking = false
    /// `total` counts since the tablet was connected, `part` since the last line in the log.
    private var total = PenMonitor(), part = PenMonitor(), lastSummary = 0.0
    private var calibrating: PenMonitor?
    private static let summaryEvery = 60.0
    private var devices: Set<IOHIDDevice> = []
    private var manager: IOHIDManager!
    private var runLoop: CFRunLoop!
    private let ready = DispatchSemaphore(value: 0)

    init(settings: Settings, mapping: Mapping) {
        engine = Engine(settings: settings, mapping: mapping, sink: sink)
        engine.onPressed = { [self] s in DispatchQueue.main.async { [self] in onPressed?(s) } }
        engine.onAction = { [self] slot, a in DispatchQueue.main.async { [self] in onAction?(slot, a) } }
        engine.onGuide = { [self] g in DispatchQueue.main.async { [self] in onGuide?(g) } }
        engine.onDrawing = { [self] on in DispatchQueue.main.async { [self] in onDrawing?(on) } }
        engine.onInk = { [self] s, t in DispatchQueue.main.async { [self] in onInk?(s, t) } }
        engine.onWheel = { [self] w in DispatchQueue.main.async { [self] in onWheel?(w) } }
        sink.onNextScreen = { [self] in DispatchQueue.main.async { [self] in onNextScreen?() } }
        let thread = Thread { [self] in run() }
        thread.qualityOfService = .userInteractive
        thread.name = "G12"
        thread.start()
        ready.wait()
    }

    func apply(settings: Settings, mapping: Mapping, paused: Bool, identifying: Bool) {
        perform { [self] in
            if paused && !self.paused { engine.reset() }
            self.paused = paused
            engine.settings = settings; engine.mapping = mapping; engine.identifying = identifying
            if paused { summarize() }
        }
    }

    /// Tries again after a permission change.
    func reopen() {
        perform { [self] in IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone)); open() }
    }

    func stopDrawing() { perform { [self] in engine.stopDrawing() } }
    func willSleep() { perform { [self] in engine.disconnect() } }
    /// The tablet can lose its mode during sleep, so it gets the start command again.
    func didWake() { perform { [self] in Log.write("Mac woke up, \(devices.count) tablet interfaces"); gotData = false; devices.forEach { start($0) } } }

    func stop() {
        let done = DispatchSemaphore(value: 0)
        perform { [self] in engine.reset(); summarize(); done.signal() }
        _ = done.wait(timeout: .now() + 1)
    }

    private func perform(_ work: @escaping () -> Void) {
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue) { [self] in work(); setTimer() }
        CFRunLoopWakeUp(runLoop)
    }

    // MARK: Health

    struct Health: Sendable, Equatable {
        var pen = PenMonitor(), bounces = 0
        /// Where the pen was since the calibration began. nil = no calibration, or no pen yet.
        var reach: Reach?
    }
    func health(_ use: @escaping @Sendable (Health) -> Void) {
        perform { [self] in
            let h = Health(pen: total, bounces: engine.bounces, reach: calibrating?.reach)
            DispatchQueue.main.async { use(h) }
        }
    }
    func calibrate(_ on: Bool) { perform { [self] in calibrating = on ? PenMonitor() : nil } }

    /// One line in the log for each minute of use, written when the pen goes away.
    private func summarize() {
        guard part.reports >= 500 else { return }
        Log.write(String(format: "Pen: %d reports, %.0f a second, %d lost while writing (longest gap %.0f ms), delay %.1f ms (longest %.1f), %d button bounces",
                         part.reports, part.rate, part.lost, part.longestGap * 1000, part.averageDelay * 1000, part.longestDelay * 1000, engine.bounces))
        part = PenMonitor()
    }

    // MARK: Timer

    /// Runs only while the engine waits for something, so the Mac can rest when the pen is away.
    private func setTimer() {
        let need = engine.needsTick
        guard need != ticking else { return }
        ticking = need
        CFRunLoopTimerSetNextFireDate(timer, need ? CFAbsoluteTimeGetCurrent() + Engine.silence / 4 : .greatestFiniteMagnitude)
    }
    private func tick() {
        let wasHere = engine.inRange, t = Self.now()
        engine.tick(at: t)
        if wasHere && !engine.inRange && t - lastSummary > Self.summaryEvery { lastSummary = t; summarize() }
        setTimer()
    }

    private static func now() -> Double { ProcessInfo.processInfo.systemUptime }

    private func run() {
        runLoop = CFRunLoopGetCurrent()
        let me = Unmanaged.passUnretained(self).toOpaque()
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: 0x08F2, kIOHIDProductIDKey: 0x6811] as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { c, _, _, d in Unmanaged<Tablet>.fromOpaque(c!).takeUnretainedValue().added(d) }, me)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { c, _, _, d in Unmanaged<Tablet>.fromOpaque(c!).takeUnretainedValue().removed(d) }, me)
        IOHIDManagerRegisterInputReportWithTimeStampCallback(manager, { c, _, _, _, _, bytes, n, stamp in
            Unmanaged<Tablet>.fromOpaque(c!).takeUnretainedValue().received(UnsafeBufferPointer(start: bytes, count: n), stamp: stamp)
        }, me)
        IOHIDManagerScheduleWithRunLoop(manager, runLoop, CFRunLoopMode.defaultMode.rawValue)
        timer = CFRunLoopTimerCreateWithHandler(nil, .greatestFiniteMagnitude, Engine.silence / 4, 0, 0) { [self] _ in tick() }
        CFRunLoopAddTimer(runLoop, timer, .defaultMode)
        open()
        ready.signal()
        RunLoop.current.run()
    }

    private func open() {
        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        Log.write("Open tablet reader: \(Self.text(result))")
        DispatchQueue.main.async { [self] in onOpenError?(result != kIOReturnSuccess) }
    }

    private static func text(_ r: IOReturn) -> String {
        switch r {
        case kIOReturnSuccess: "OK"
        case kIOReturnNotPermitted: "not permitted (Input Monitoring is off)"
        case kIOReturnExclusiveAccess: "another app has the tablet"
        default: String(format: "error 0x%08x", UInt32(bitPattern: r))
        }
    }

    /// Seconds for one unit of the USB time stamps.
    private static let unit: Double = { var i = mach_timebase_info(); mach_timebase_info(&i); return Double(i.numer) / Double(i.denom) / 1e9 }()

    private func received(_ bytes: UnsafeBufferPointer<UInt8>, stamp: UInt64) {
        guard let r = Report(Array(bytes.prefix(15))) else { return }
        let sent = Double(stamp) * Self.unit, delay = max(Self.now() - sent, 0)
        total.add(r, at: sent, delay: delay); part.add(r, at: sent, delay: delay); calibrating?.add(r, at: sent, delay: delay)
        guard !paused else { return }
        if !gotData { gotData = true; Log.write("First pen data received") }
        engine.handle(r, at: Self.now())
        setTimer()
    }

    private func added(_ d: IOHIDDevice) {
        if devices.isEmpty { total = PenMonitor() }
        devices.insert(d); gotData = false
        start(d); report()
        // After a quick unplug and plug in, the tablet can miss the first command and stay silent.
        for wait in [1.0, 3, 6] {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [self] in
                perform { [self] in if !gotData, devices.contains(d) { start(d, triesLeft: 0) } }
            }
        }
    }

    private func start(_ d: IOHIDDevice, triesLeft: Int = 3) {
        // Start command: turns on the full drawing area. The old driver sends it to both interfaces.
        let command: [UInt8] = [8, 3, 0, 0, 0, 0, 0, 0]
        let result = IOHIDDeviceSetReport(d, kIOHIDReportTypeFeature, 8, command, command.count)
        Log.write("Start command to the tablet: \(Self.text(result))")
        // Just after it is plugged in or after sleep, the tablet can need a moment.
        guard result != kIOReturnSuccess, triesLeft > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            perform { [self] in if devices.contains(d) { start(d, triesLeft: triesLeft - 1) } }
        }
    }

    private func removed(_ d: IOHIDDevice) {
        devices.remove(d)
        Log.write("Tablet interface disconnected")
        engine.disconnect(); setTimer(); summarize(); report()
    }

    private func report() {
        let connected = !devices.isEmpty
        DispatchQueue.main.async { [self] in onConnection?(connected) }
    }
}
