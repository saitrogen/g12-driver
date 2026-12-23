import CoreGraphics

public struct Mapping {
    /// The surface is 8.0 x 5.34 inches (from the HID descriptor).
    static let aspect = 8.0 / 5.34
    let screen: CGRect, rotation: Int, area: CGRect, reach: Reach

    public init(settings s: Settings, screen: CGRect) {
        self.screen = screen
        rotation = s.rotation; reach = s.reach
        var w = 1.0, h = 1.0
        if s.keepProportions, screen.width > 0, screen.height > 0 {
            let screenAspect = screen.width / screen.height
            let want = s.rotation % 180 == 0 ? screenAspect : 1 / screenAspect
            if want > Self.aspect { h = Self.aspect / want } else { w = want / Self.aspect }
        }
        w *= s.areaScale; h *= s.areaScale
        area = CGRect(x: (1 - w) / 2, y: (1 - h) / 2, width: w, height: h)
    }

    public func point(x: Int, y: Int) -> CGPoint {
        let clamp = { (v: Double) in min(max(v, 0), 1) }
        let u = clamp((Double(x - reach.left) / Double(reach.right - reach.left) - area.minX) / area.width)
        let v = clamp((Double(y - reach.top) / Double(reach.bottom - reach.top) - area.minY) / area.height)
        let (a, b): (Double, Double)
        switch rotation {
        case 90: (a, b) = (1 - v, u)
        case 180: (a, b) = (1 - u, 1 - v)
        case 270: (a, b) = (v, 1 - u)
        default: (a, b) = (u, v)
        }
        // Stay inside the display: maxX/maxY belong to the next one.
        return CGPoint(x: min(screen.minX + a * screen.width, screen.maxX - 1),
                       y: min(screen.minY + b * screen.height, screen.maxY - 1))
    }
}
