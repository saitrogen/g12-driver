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
    var onNextScreen: (@Sendable () -> Void)?

    private let sink = SystemEvents()
    // Everything below is used only on the tablet thread.
    private var engine: Engine!
    private var paused = true
    private var gotData = false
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
        }
    }

    /// Tries again after a permission change.
    func reopen() {
        perform { [self] in IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone)); open() }
    }

    func stopDrawing() { perform { [self] in engine.stopDrawing() } }
    func willSleep() { perform { [self] in engine.reset() } }
    /// The tablet can lose its mode during sleep, so it gets the start command again.
    func didWake() { perform { [self] in Log.write("Mac woke up, \(devices.count) tablet interfaces"); gotData = false; devices.forEach(start) } }

    func stop() {
        let done = DispatchSemaphore(value: 0)
        perform { [self] in engine.reset(); done.signal() }
        _ = done.wait(timeout: .now() + 1)
    }

    private func perform(_ work: @escaping () -> Void) {
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue, work)
        CFRunLoopWakeUp(runLoop)
    }

    private static func now() -> Double { ProcessInfo.processInfo.systemUptime }

    private func run() {
        runLoop = CFRunLoopGetCurrent()
        let me = Unmanaged.passUnretained(self).toOpaque()
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: 0x08F2, kIOHIDProductIDKey: 0x6811] as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { c, _, _, d in Unmanaged<Tablet>.fromOpaque(c!).takeUnretainedValue().added(d) }, me)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { c, _, _, d in Unmanaged<Tablet>.fromOpaque(c!).takeUnretainedValue().removed(d) }, me)
        IOHIDManagerRegisterInputReportCallback(manager, { c, _, _, _, _, bytes, n in
            Unmanaged<Tablet>.fromOpaque(c!).takeUnretainedValue().received(UnsafeBufferPointer(start: bytes, count: n))
        }, me)
        IOHIDManagerScheduleWithRunLoop(manager, runLoop, CFRunLoopMode.defaultMode.rawValue)
        open()
        let timer = Timer(timeInterval: Engine.silence / 4, repeats: true) { [self] _ in engine.tick(at: Self.now()) }
        RunLoop.current.add(timer, forMode: .default)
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

    private func received(_ bytes: UnsafeBufferPointer<UInt8>) {
        guard !paused, let r = Report(Array(bytes.prefix(15))) else { return }
        if !gotData { gotData = true; Log.write("First pen data received") }
        engine.handle(r, at: Self.now())
    }

    private func added(_ d: IOHIDDevice) {
        devices.insert(d); gotData = false
        start(d); report()
    }

    private func start(_ d: IOHIDDevice) {
        // Start command: turns on the full drawing area. The old driver sends it to both interfaces.
        let command: [UInt8] = [8, 3, 0, 0, 0, 0, 0, 0]
        let result = IOHIDDeviceSetReport(d, kIOHIDReportTypeFeature, 8, command, command.count)
        Log.write("Start command to the tablet: \(Self.text(result))")
    }

    private func removed(_ d: IOHIDDevice) {
        devices.remove(d)
        Log.write("Tablet interface disconnected")
        engine.reset(); report()
    }

    private func report() {
        let connected = !devices.isEmpty
        DispatchQueue.main.async { [self] in onConnection?(connected) }
    }
}
