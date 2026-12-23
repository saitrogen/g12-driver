# Drawing on the screen: interface and required behavior

Tests in `Tests/G12InkTests` come from this file and `docs/behavior.md` only, with `import G12Core` (no `@testable`).

## Interface

```swift
enum InkCommand: String, Codable, CaseIterable, Hashable {
    case undo, redo, pen, eraser, marker, fading, red, blue, thinner, thicker, clear }
enum InkTool { case pen, marker, fading, eraser }
enum InkColor { case red, blue }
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
    mutating func perform(_: InkCommand, time: Double)
    mutating func tick(time: Double)                            // removes fading strokes that are gone
    func opacity(of: InkStroke, time: Double) -> Double }       // 0...1

// New cases of Action
case drawOnScreen            // starts and ends drawing
case ink(InkCommand)

// Engine
var drawing: Bool { get }                    // changed by .drawOnScreen and by stopDrawing()
var onDrawing: ((Bool) -> Void)?
var onInk: ((InkSheet, Double) -> Void)?     // after each change, with the time
func stopDrawing()

// Settings
static let inkSet: Settings.ButtonSet        // the buttons while drawing
struct ButtonSet { var penButtons, tabletButtons, holdButtons: [Action] }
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
8. `pen`, `marker`, `fading`, `eraser` choose the tool. `red`, `blue` choose the color; if the tool is the eraser, they also choose the pen. `thinner`, `thicker` change the width in steps and stay inside `widths`; enough steps reach both ends.
9. A command in the middle of a stroke ends that stroke first.

**Engine**
10. `.drawOnScreen` turns drawing on, and again off. `onDrawing` tells each change once. As a hold action it starts drawing at once when a new touch comes before 0.3 s, and that touch draws on the sheet. It never ends drawing early in this way.
11. While drawing, the app below gets no mouse button, no drag, no key, no scroll and no pan from the pen or tablet, with one exception: `move` with `held` nil and pressure 0, so that the cursor follows the pen.
12. While drawing, buttons act from `Settings.inkSet`, not from the app's group. When it ends, the app's buttons are back. Changing `settings` (another app comes to the front) does not end it.
13. Turning drawing on or off with the tip down: the stroke in progress ends where it is (in the app, or on the sheet). Nothing is drawn or clicked until the tip lifts and touches again. Keys and mouse buttons that are down are released.
14. Straight line, fine writing and smoothing work on the sheet as they do in apps.
15. Each time drawing starts, the sheet is empty. `stopDrawing()` and `reset()` end drawing. If the tip touches at that moment, nothing is clicked in the app until it lifts. A tap on the sheet and a tap in the app never make a double click together.
16. All rules in `docs/behavior.md` stay true, while drawing too.
17. `inkSet` has 2 pen buttons, 12 tablet buttons and 12 hold actions. There is always a button that ends drawing.
