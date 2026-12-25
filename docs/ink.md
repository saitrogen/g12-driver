# Drawing on the screen: interface and required behavior

Tests in `Tests/G12InkTests` come from this file and `docs/behavior.md` only, with `import G12Core` (no `@testable`).

## Interface

```swift
enum InkCommand: String, Codable, CaseIterable, Hashable {
    case undo, redo, pen, eraser, marker, fading, red, blue, thinner, thicker, clear,
    yellow, black, green, white, thin, medium, thick, extraThick, freehand, line, arrow, box, circle }
enum InkTool { case pen, marker, fading, eraser }
enum InkColor { case red, blue, green, yellow, black, white }
enum InkShape { case line, arrow, box, circle }
struct InkPoint: Equatable { var at: CGPoint; var pressure: Double; init(at:pressure:) }
struct InkStroke: Equatable { let tool: InkTool; let color: InkColor; let width: Double
    var points: [InkPoint]; var endedAt: Double? }              // nil = still being drawn
struct InkSheet { init()
    var strokes: [InkStroke] { get }                            // visible strokes, oldest first
    var tool: InkTool { get }; var color: InkColor { get }; var width: Double { get }
    static let widths: ClosedRange<Double>; static let fadeTime: Double   // seconds
    mutating func begin(at: CGPoint, pressure: Double, time: Double)
    mutating func move(to: CGPoint, pressure: Double)
    mutating func end(time: Double)
    var shape: InkShape? { get }                                // nil = freehand
    mutating func snap() -> Bool                                // true = the open stroke became a clean shape
    mutating func perform(_: InkCommand, time: Double)
    mutating func tick(time: Double)                            // removes fading strokes that are gone
    func opacity(of: InkStroke, time: Double) -> Double }       // 0...1

// New cases of Action
case drawOnScreen            // starts and ends drawing
case ink(InkCommand)
case wheel                   // hold = the wheel is open, release = choose

// Engine
var drawing: Bool { get }                    // changed by .drawOnScreen and by stopDrawing()
var onDrawing: ((Bool) -> Void)?
var onInk: ((InkSheet, Double) -> Void)?     // after each change, with the time
func stopDrawing()
func disconnect()                            // tablet unplugged or Mac asleep
var onWheel: ((Wheel?) -> Void)?             // after each change. nil = closed

// Settings
static let inkSet: Settings.ButtonSet        // the buttons while drawing
struct ButtonSet { var penButtons, tabletButtons, holdButtons: [Action] }

struct WheelSetup: Codable, Equatable {      // Settings.wheel: the person's own wheel
    enum Kind: String, CaseIterable { case color, tool, shape, width, edit }
    struct Group { let kind: Kind; var items: [Action]; var title: String { get }; init(_ kind: Kind, _ items: [Action]) }
    static let standard: WheelSetup
    static let sizes, showTimes, dwellTimes, switchTimes: ClosedRange<Double>   // 0.7...1.5, 0...0.5, 0.1...1, 0.1...0.5
    static let buttons: [Int]                       // slots that can open the wheel
    var groups: [Group]; var size, showTime, dwellTime, switchTime: Double; var button: Int
    var isValid: Bool { get }
    var deadZone, inner, outer: Double { get }      // the standard distances x size
    func angle(group: Int, item: Int? = nil) -> Double }
// Settings: var wheel: WheelSetup; var inkButtons: ButtonSet { get }   // inkSet, with the wheel on its button

struct Wheel: Equatable {                    // made by the engine only
    typealias Group = WheelSetup.Group
    init(at: CGPoint, in: CGRect, time: Double, setup: WheelSetup = .standard)
    let setup: WheelSetup                    // the static values below are the ones of `WheelSetup.standard`
    static let groups: [Group]
    static let deadZone, inner, outer: Double        // screen points from the center: 24, 76, 150
    static let showTime, dwellTime, switchTime: Double // seconds: 0.12, 0.25, 0.1
    static func angle(group: Int, item: Int? = nil) -> Double   // degrees clockwise from the top
    let center: CGPoint; var isVisible, isOpen: Bool { get }
    var group: Int? { get }; var item: Int? { get }; var action: Action? { get } }
```

## Required behavior

**Sheet**
1. A new sheet is empty: pen, red, a width inside `widths`.
2. `begin`, `move`, `end` make one stroke with the tool, color and width of that moment. A later change of tool, color or width does not change strokes that exist. A tap is a stroke with one point.
3. `move` or `end` without `begin` does nothing. A second `begin` ends the open stroke first.
4. Eraser: each stroke that the eraser touches goes away as a whole. The eraser never appears in `strokes`. It hits a line between two of its points too, and a fast eraser movement does not jump over a stroke. One eraser movement, from `begin` to `end`, is one undo step. One that hits nothing is no step.
5. `undo` takes back the last step (stroke, erase or clear). `redo` brings it back. A new step empties the redo list. Undo or redo with nothing to do changes nothing. Undo to the start, then redo to the end, gives the same sheet.
6. `clear` removes all strokes in one undo step. On an empty sheet it is no step.
7. Fading strokes stay fully visible while they are drawn, then fade to 0 within `fadeTime` and are removed by `tick`. They are never undo steps, and undo never brings one back. All other strokes always have opacity 1.
8. `pen`, `marker`, `fading`, `eraser` choose the tool. The six colors choose the color; if the tool is the eraser, they also choose the pen. `thinner`, `thicker` change the width in steps and stay inside `widths`; enough steps reach both ends. `thin` is the smallest width and `extraThick` the largest; `medium` is the width of a new sheet; `thick` is between `medium` and `extraThick`.
9. A command in the middle of a stroke ends that stroke first.

**Engine**
10. `.drawOnScreen` turns drawing on, and again off. `onDrawing` tells each change once. As a hold action it starts drawing at once when a new touch comes before 0.3 s, and that touch draws on the sheet. It never ends drawing early in this way.
11. While drawing, the app below gets no mouse button, no drag, no key, no scroll and no pan from the pen or tablet, with one exception: `move` with `held` nil and pressure 0, so that the cursor follows the pen.
12. While drawing, buttons act from `settings.inkButtons` (rule 34), not from the app's group. When it ends, the app's buttons are back. Changing `settings` (another app comes to the front) does not end it.
13. Turning drawing on or off with the tip down: the stroke in progress ends where it is (in the app, or on the sheet). Nothing is drawn or clicked until the tip lifts and touches again. Keys and mouse buttons that are down are released.
14. Straight line, fine writing and smoothing work on the sheet as they do in apps.
15. Each time drawing starts, the sheet is empty. `stopDrawing()` and `reset()` end drawing. `disconnect()` does all that `reset()` does, but drawing stays on: the open stroke ends, and the sheet, tool, color, width and shape stay. If the tip touches at that moment, nothing is clicked in the app until it lifts. A tap on the sheet and a tap in the app never make a double click together.
16. All rules in `docs/behavior.md` stay true, while drawing too.
17. `inkSet` has 2 pen buttons, 12 tablet buttons and 12 hold actions. There is always a button that ends drawing.

**Shapes**
18. `line`, `arrow`, `box`, `circle` choose a shape, `freehand` none. If the tool is the eraser, they also choose the pen. `pen`, `marker`, `fading` go back to freehand. Colors and widths keep the shape.
19. With a shape, the open stroke is always the clean shape between the first point and the pen, at one pressure. It is one undo step. `line` has 2 points. `arrow` starts at the first point, its second point is the tip, and it ends with a small head. `box` goes around the rectangle between the two points and ends where it began. `circle` is the closed ellipse inside that rectangle. Line and arrow within about 4° of level or upright become exact. A box with sides within 10% of each other becomes a square, a circle within 20% becomes round; then the far corner moves a little. Less than 4 points of movement gives one point.
20. Hold to snap: when freehand is on and the pen holds still for 0.5 s with the tip down (it moves at most 5 points), a rough line, arrow (drawn in one stroke, head last, with one or two sides), box or circle becomes the clean shape. The stroke then stays the same until the tip lifts, and is one undo step. Without the hold, a stroke is never changed.
21. A stroke that is no such shape, or whose corner-to-corner size is less than 30 points, stays as it was drawn: for example a spiral, a zigzag, a word, an S or a U. Boxes and ellipses must lie level. `snap()` without an open stroke, in an eraser movement, with a chosen shape or a second time returns false and changes nothing.

**Wheel**
22. While drawing, holding a button with `.wheel` (upper pen button in `inkSet`) opens the wheel around the pen, if the pen is near. Outside of drawing, `.wheel` does nothing. The pen does not need to touch. While the wheel is open, nothing is drawn; a stroke in progress ends when it opens. After it closes, a tip that touches must lift before it draws.
23. `center` is the pen, but at least `outer` points away from each edge of the screen. If the pen starts more than `inner` points from that center, nothing is chosen before it came inside `inner`.
24. Closer than `deadZone` there is no group and no item. Farther out, `group` is the one with the nearest `angle(group:)`. It opens (`isOpen`) when the pen goes out to `inner`, or stays in the group for `dwellTime`. While open:
    - First ring (from `deadZone` to `inner`): the pen can change the group without the center. The pen must be in the part of one other group, more than 4° past the border, for `switchTime` without a break (a stay). `group` then becomes the other group at the first report or tick where one of these is true. Only places of this stay (reports and ticks) that are from `switchTime` to 1 s old count.
        - The pen rests: it is at most 3 points from the newest of these places.
        - The pen goes round: take the newest of these places that is at least 12 points from the pen. The pen is at most 2 points farther from the center than that place was.
    - Else the group stays. After a change, the wheel stays open, so the new items show at once. At a report, compare the new place of the pen, not the place before it.
    - So a straight move from the group's place (radius 50, in its direction) to any of its items keeps the group, at 50 points a second and faster.
    - At `inner` or farther, the group never changes, and the time in the other part starts again from zero.
    - Back in the dead zone, the wheel closes to no group, and rule 24 starts again.
25. When open and at `inner` or farther, `item` is the one with the nearest `angle(group:item:)`, at most 15° away; else nil. The distance has no upper limit. A straight move in the direction `angle(group:)` always gives an item.
26. Release: `action` is done once: an ink command, or `.drawOnScreen`, which ends drawing. Without an item, nothing happens. The time does not matter: a fast move and release before `isVisible` works the same.
27. `isVisible` becomes true `showTime` after the press, by a report or a tick.
28. When the pen leaves, the screen changes, drawing ends, or at `reset()` or `disconnect()`, the wheel closes and chooses nothing. `onWheel` ends with nil each time.
29. `groups` are Color, Tool, Shape, Width, Edit. Each item is there once. All six colors, the four tools, freehand and the four shapes, four widths, undo, redo, clear and the end of drawing are there.

**Wheel settings**
30. `WheelSetup.standard` is the wheel of rules 22 to 29: five groups with all items, `size` 1, the times above, `button` 102. New settings have it.
31. The engine uses `settings.wheel` for each wheel that it opens. A wheel that is open keeps the setup that it was opened with. The rules above then hold with these values: groups and items from `setup.groups`; `deadZone`, `inner`, `outer` and all other distances of rules 23 to 25 (3, 12 and 2 points, radius 50) are multiplied by `size`; the times are the ones of the setup.
32. Groups share the circle: with n groups, group i is at i x 360/n degrees. Items stay 30 degrees apart, in their order clockwise, and the one at index (count - 1) / 2 is straight outward. So for each permitted setup, a straight move from a group to each of its items keeps the group.
33. Valid: 1 to 5 groups, each kind at most once; in each group at least one item, only items that the standard group of this kind has, none twice; in any order. `size` and the times are inside their ranges, `button` is in `buttons`. A settings file with another wheel does not load. A file without a wheel, or a wheel with missing values, gets the standard ones.
34. `buttons` are both pen buttons and the tablet buttons without a hold action in `inkSet`. `inkButtons` is `inkSet` with one change:
    - 102: no change.
    - 101: the two pen buttons change places.
    - A tablet button: its hold action is `.wheel`, its short press stays, and the upper pen button is `.ink(.redo)`.
35. While drawing, the engine uses `settings.inkButtons`. There is always a tablet button that ends drawing, also when the wheel has no such item.
