# G12Core: public interface and required behavior

Tests in `Tests/G12BehaviorTests` come from this file only. They use `import G12Core` (no `@testable`). If the code and this file disagree, that is a finding, not a reason to change the test.

## Interface

```swift
enum MouseButton: Int { case left = 0, right, middle }
enum Action: Codable, Equatable, Hashable {
    case none, rightClick, middleClick, scrollUp, scrollDown, holdToScroll, nextScreen, straightLine, fineArea
    case key(code: UInt16, flags: UInt64, label: String, name: String? = nil)
    var title: String; var shortcut: String?
}
struct Report { init?(_ bytes: [UInt8]); var x, y, raw, penButton: Int; var keys: UInt16; static let keyOrder: [Int] }
struct Profile: Codable, Equatable { let id: String; var name: String; var apps: [String]
    var penButtons, tabletButtons, holdButtons: [Action?]     // 2, 12, 12. nil = same as all other apps
    init(id:name:apps:); mutating func apply(_: Preset) }
struct Settings: Codable, Equatable { init()
    var penButtons, tabletButtons, holdButtons: [Action]      // 2 (lower, upper), 12, 12 (row by row: left, right)
    var profiles: [Profile]; var showsNames: Bool
    var rotation: Int; var areaScale: Double; var keepProportions: Bool; var display: String?
    var firmness, tapSteadiness, smoothing: Double; var reach: Reach
    func profile(for app: String?) -> Profile?; func resolved(for app: String?) -> Settings }
enum Preset: CaseIterable { case general, writing, browsing, coding, drawing
    var tabletButtons, holdButtons: [Action]; var penButtons: [Action?]; static var groups: [Profile] }
struct Mapping { init(settings: Settings, screen: CGRect); func point(x: Int, y: Int) -> CGPoint }
struct Reach: Codable, Equatable { static let full: Reach   // 0, 4096, 0, 4096
    var left, right, top, bottom: Int; init(left:right:top:bottom:); var isValid: Bool }
struct PenMonitor { init(); mutating func add(_: Report, at seconds: Double, delay: Double)
    static let period: Double   // 0.006 s
    var reports, lost: Int; var longestGap, longestDelay, averageDelay, rate: Double; var hardest: Int?; var reach: Reach? }
struct Guide: Equatable { var area: CGRect?; var from, to: CGPoint?; init() }
protocol EventSink: AnyObject {
    func proximity(entering: Bool, at: CGPoint)
    func move(to: CGPoint, held: MouseButton?, pressure: Double, clicks: Int)
    func button(_: MouseButton, down: Bool, at: CGPoint, pressure: Double, clicks: Int)
    func key(code: UInt16, flags: UInt64, down: Bool); func scroll(lines: Int)
    func pan(dx: Double, dy: Double); func nextScreen() }
final class Engine { init(settings: Settings, mapping: Mapping, sink: EventSink)   // keeps the sink unowned
    var settings: Settings; var mapping: Mapping; var identifying: Bool; var inRange: Bool { get }
    var onPressed: ((Set<Int>) -> Void)?; var onAction: ((Int, Action) -> Void)?; var onGuide: ((Guide) -> Void)?
    func handle(_: Report, at seconds: Double); func tick(at seconds: Double); func reset()
    var needsTick: Bool { get }; var bounces: Int { get } }
```

A report is 13 bytes or more: see `docs/protocol.md`. X and Y are 0-4096. Lower `raw` = harder. About 170 reports a second while the pen is near. The app calls `tick` about every 25 ms, but only while `needsTick` is true. Slots: tablet buttons 0-11, pen buttons 101 (lower) and 102 (upper).

## Required behavior

**Always**
1. Every mouse button or key that goes down comes up exactly once, whatever the order of events: pen leaves, `reset()`, settings change, group change, several buttons together.
2. `proximity` enter and leave alternate. No mouse button is down after leave.
3. The pen is gone after more than 0.1 s without pen data. `reset()` leaves nothing pressed, waiting or shown. If the tip touches at `reset()`, nothing is clicked until it lifts. A pen that is gone counts as lifted.
4. Every point is inside the screen. Pressure is 0...1.

**Pen**
5. The tip is down below raw 1450. It lifts only above 1470.
6. Two taps close in time and place are a double click (`clicks` = 2).
7. A stroke starts and ends exactly where the pen touched and lifted. With `smoothing` 0...1 the points between lag by at most 15 × smoothing screen points, plus `tapSteadiness`.

**Tablet buttons**
8. They never move the cursor or bring the pen into range. Their reports repeat the last pen data. So after the pen is gone, reports with exactly the same x, y, raw and pen button are not pen data. The pen is back, and a touch begins, with the first report where one of these values is different.
9. No hold action (`.none`): the short press action starts when the button goes down and ends when it comes up.
10. With a hold action: up before 0.3 s = short press action, complete, once. Still down after 0.3 s = hold action, until the button comes up. Never both. If several hold times end together, the oldest press acts first.
11. `onPressed` reports the set of buttons that are down, once for each change. `onAction` reports each tablet button action once.
12. `identifying`: buttons are reported by `onPressed`, but do nothing.

**Hold to scroll**
13. While held, pen movement gives `pan` and the cursor stays. No click. If the tip still touches at the end, nothing is clicked until the tip lifts and touches again.

**Straight line**
14. While the button is held, a stroke is not sent to the app before the pen lifts. Then the app gets one press, a straight path at one pressure, and one release. Within about 4° of level or upright it becomes exact.
15. If the pen touches before 0.3 s have passed, the hold action starts at once. This is also true for fine writing and for starting to draw on the screen.
16. If the button comes up in the middle of a stroke, that stroke still ends as a straight line. A stroke that began before the button went down stays a normal stroke.
17. The guide shows the line while drawing and is empty after it.

**Fine writing**
18. While held, the tablet covers 35% of the screen width and height, inside the screen. The pen point does not jump when it starts. `Guide.area` is that part of the screen.
19. When it ends with the tip down, the stroke ends there, and nothing is drawn until the tip lifts and touches again.
20. It works together with straight line.

**Bounce protection**
23. After a tablet or pen button changes, that button keeps its state for 25 ms. Shorter changes do nothing. If the button is still in the other state after 25 ms, the change happens then, at the next report or tick. The first change always acts at once. Each button counts alone.
24. `bounces` counts the tablet button changes that went back before they had any effect. A change that waits at `reset()` does not count.
25. A change that waits for the 25 ms at `reset()` never acts. When the pen leaves, a pen button is released at once, and its next press acts at once.

**Screens**
26. If `mapping` gets another screen in the middle of a stroke, the stroke ends where the pen was on the old screen. Nothing is clicked on the new screen until the tip lifts. Other changes of `mapping` do not end a stroke.

**Timer**
27. While `needsTick` is false, no number of ticks causes an event or a callback. It is false when the pen is gone, no button waits for its hold time or its 25 ms, and no ink fades. So a button that is only held down does not need ticks.

**Calibration**
28. `reach` is the part of the tablet that the pen really reaches. Its edges are the edges of the full tablet area: with the full area in use, `reach.left` gives the left edge of the screen, and `reach.right` the right edge (within one point). Points outside give the edge. `Reach.full` changes nothing.
29. Valid: left and top are 0...400, right and bottom 3696...4096. Settings with another or an incomplete `reach` do not load.

**Monitor** (measures only)
30. `reports` counts all reports. `rate` = reports for each second while the pen streams. A pause of more than 0.1 s does not count. It is 0 when not known.
31. Between two touching reports (raw below 1450), a gap of more than 9 ms up to 0.1 s means lost reports: gap / 6 ms, rounded, minus 1, at least 1. `longestGap` is the longest gap up to 0.1 s between touching reports. Gaps while the pen hovers do not count.
32. `hardest` is the lowest raw. `reach` is the smallest box around all points, limited to 0...4096. `averageDelay` and `longestDelay` come from the `delay` values.

**Settings**
21. Any valid settings survive encode and decode. Files with missing values load with defaults. Files with values out of range or wrong counts throw an error.
22. An app gets the buttons of its group. Where the group has nil, it gets the buttons of all other apps. A button with its own short press never takes a hold action from the other apps.
