// Records raw G12 HID reports. Listens only: it sends nothing to the tablet and posts no events.
// Usage: capture <output file> <seconds to record after the first report> <seconds to wait for it>
import Foundation
import IOKit.hid
setvbuf(stdout, nil, _IOLBF, 0)
let a = CommandLine.arguments
let out = a[1], recordFor = Double(a[2])!, waitFor = Double(a[3])!
FileManager.default.createFile(atPath: out, contents: nil)
let file = FileHandle(forWritingAtPath: out)!
let t0 = Date(); var first: Date?; var count = 0
let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(mgr, [kIOHIDVendorIDKey: 0x08F2, kIOHIDProductIDKey: 0x6811] as CFDictionary)
IOHIDManagerRegisterDeviceMatchingCallback(mgr, { _, _, _, d in
    print("device: \(IOHIDDeviceGetProperty(d, kIOHIDProductKey as CFString) ?? "?" as CFString) maxIn=\(IOHIDDeviceGetProperty(d, kIOHIDMaxInputReportSizeKey as CFString) ?? 0 as CFNumber)")
}, nil)
IOHIDManagerRegisterInputReportCallback(mgr, { _, _, _, _, id, p, n in
    if first == nil { first = Date(); print("first report") }
    count += 1
    let hex = (0..<n).map { String(format: "%02x", p[$0]) }.joined(separator: " ")
    file.write(String(format: "%.4f id=%d %@\n", Date().timeIntervalSince(first!), id, hex).data(using: .utf8)!)
}, nil)
IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
let r = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
print(String(format: "open=0x%08x", UInt32(bitPattern: r)))
Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
    if let f = first, Date().timeIntervalSince(f) > recordFor { print("done reports=\(count)"); exit(0) }
    if first == nil && Date().timeIntervalSince(t0) > waitFor { print("no reports received"); exit(2) }
}
RunLoop.main.run()
