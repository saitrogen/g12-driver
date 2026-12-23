import Foundation
import G12Core
import IOKit.hid

/// Reads the G12 on its own thread, so a busy window cannot delay the pen.
final class Tablet: @unchecked Sendable {
    /// Called on the main queue.
    var onConnection: (@Sendable (Bool) -> Void)?
    var onOpenError: (@Sendable (Bool) -> Void)?

    private let sink = SystemEvents()
    // Everything below is used only on the tablet thread.
    private var engine: Engine!
    private var paused = true
    private var devices: Set<IOHIDDevice> = []
    private var manager: IOHIDManager!
    private var runLoop: CFRunLoop!
    private let ready = DispatchSemaphore(value: 0)

    init(settings: Settings, mapping: Mapping) {
        engine = Engine(settings: settings, mapping: mapping, sink: sink)
        let thread = Thread { [self] in run() }
        thread.qualityOfService = .userInteractive
        thread.name = "G12"
        thread.start()
        ready.wait()
    }

    func apply(settings: Settings, mapping: Mapping, paused: Bool) {
        perform { [self] in
            if paused && !self.paused { engine.reset() }
            self.paused = paused
            engine.settings = settings; engine.mapping = mapping
        }
    }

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
        let failed = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) != kIOReturnSuccess
        DispatchQueue.main.async { [self] in onOpenError?(failed) }
        let timer = Timer(timeInterval: Engine.silence / 4, repeats: true) { [self] _ in engine.tick(at: Self.now()) }
        RunLoop.current.add(timer, forMode: .default)
        ready.signal()
        RunLoop.current.run()
    }

    private func received(_ bytes: UnsafeBufferPointer<UInt8>) {
        guard !paused, let r = Report(Array(bytes.prefix(15))) else { return }
        engine.handle(r, at: Self.now())
    }

    private func added(_ d: IOHIDDevice) {
        // Start command: turns on the full drawing area. The old driver sends it to both interfaces.
        let command: [UInt8] = [8, 3, 0, 0, 0, 0, 0, 0]
        let result = IOHIDDeviceSetReport(d, kIOHIDReportTypeFeature, 8, command, command.count)
        NSLog("G12 interface connected, start command result 0x%08x", UInt32(bitPattern: result))
        devices.insert(d); report()
    }

    private func removed(_ d: IOHIDDevice) {
        devices.remove(d)
        engine.reset(); report()
    }

    private func report() {
        let connected = !devices.isEmpty
        DispatchQueue.main.async { [self] in onConnection?(connected) }
    }
}
