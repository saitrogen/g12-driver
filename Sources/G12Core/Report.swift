/// One decoded pen report. Layout: docs/protocol.md.
public struct Report: Equatable {
    public var x, y, raw: Int
    /// 0 = none, 1 = lower, 2 = upper.
    public var penButton: Int
    /// Bit n set = tablet button with hardware bit n is down.
    public var keys: UInt16

    public init?(_ b: [UInt8]) {
        guard b.count >= 13, b[0] == 6 else { return nil }
        x = Int(b[1]) << 8 | Int(b[2])
        y = Int(b[3]) << 8 | Int(b[4])
        raw = Int(b[5]) << 8 | Int(b[6])
        penButton = b[9] == 4 ? 1 : b[9] == 6 ? 2 : 0
        let up = UInt16(b[11]) | UInt16(b[12] & 0x03) << 8 | UInt16(b[12] & 0x30) << 6
        keys = ~up & 0x0FFF
    }

    /// Hardware bits of the 12 tablet buttons, from top to bottom (recorded on the real tablet).
    public static let keyOrder = [9, 10, 7, 8, 6, 11, 5, 0, 4, 1, 3, 2]
}
