# Practice page: interface and required behavior

The person does each step with the real pen beside the film. `Practice` in `G12Core` looks at what the driver did, and ticks the steps. Tests in `Tests/G12PracticeTests` come from this file, `docs/ink.md` and `docs/behavior.md` only, with `import G12Core` (no `@testable`).

## Interface

```swift
struct Practice {
    struct Button: Equatable { let slot: Int; let holds: Bool; init(_ slot: Int, holds: Bool) }  // slots as in Engine.onPressed
    enum Shape: Equatable { case line, arrow, box, circle }
    enum Goal: Equatable {
        case ready, hover
        case tap([CGPoint]), pressure, penButton, press(Int)
        case fine(Button), write(CGRect)
        case start(Button), end(Button)
        case along(CGPoint, CGPoint), color(InkColor, Button), undo(Button)
        case straight(CGPoint, CGPoint)
        case choose(Action, Button), cancel(Button)
        case shape(Shape, CGRect) }
    enum Phase { case hover, down, move, up }
    enum Event {
        case ready                                          // the tablet works
        case pen(Phase, CGPoint, pressure: Double)          // the pen on the page, as the app gets it
        case pressed(Set<Int>), guide(Guide), drawing(Bool), ink(InkSheet), wheel(Wheel?) }  // from the engine
    enum Hint: Equatable {
        case holdLonger, wrongButton(Int), missed, tooShort, startLighter, pressHarder, needsButton, drawFirst
        case startDrawing, nothingChosen, otherItem(Action), penLeft, goOutFirst, goToCenter, holdStill, otherShape(Shape) }
    init(_ goals: [Goal])
    let goals: [Goal]
    var origin: CGPoint                  // top left of the page on the screen
    var done: Int { get }                // steps that are ticked, always the first ones
    var goal: Goal? { get }              // the step to do now. nil = all done
    var hits: Set<Int> { get }           // dots of a `tap` goal that were hit
    var hint: Hint? { get }              // what went wrong in the last try
    mutating func saw(_: Event, at seconds: Double)
}
```

All points in events are screen points. All points in goals are page points: screen point minus `origin`.

## Required behavior

**Always**
1. Steps are ticked in order, one after the other. Only the current goal can be ticked, and it is ticked once. `done` never goes down. After the last one, no event changes anything.
2. A tick removes the hint and empties `hits`. A new hint takes the place of the old one. A hint never blocks a step.
3. What the driver is doing now counts for a new current goal: `start` is ticked at once while drawing is on, `end` while it is off, `ready` after an earlier `.ready`, `color` when the sheet already has that color. All other goals need a new action.

**Without drawing**
4. `ready`: an event `.ready`. `hover`: any pen event.
5. `tap`: the pen goes down at most 26 points from a dot that was not hit, and up again. This adds the dot to `hits`; all dots = ticked. Down farther from each such dot: `missed`, at the up.
6. `pressure`: one stroke from down to up, at least 150 points long along its path. The mean pressure of the first quarter of its points is at most 0.35, and the highest pressure is at least 0.6. Else at the up, the first of these that is true: `tooShort`, `startLighter`, `pressHarder`.
7. `penButton`: slot 101 or 102 goes down. `press(slot)`: that slot goes down.
8. `fine`: a guide with an area. `write(box)`: while the guide has an area, the pen writes at least 100 points of path inside the box, in one or more strokes. It is ticked at an up. At an up of a stroke without any part of this: `needsButton` if the guide had no area at the down, else `missed`.

**Buttons**
9. For `press`, `fine`, `start`, `color`, `undo` and `end`: another tablet button (0 to 11) that goes down gives `wrongButton(slot)`. This is not so while a goal that needs drawing (rule 11) waits while drawing is off. For `fine` and `start` with a button that `holds`: this button comes up less than 0.3 s after it went down, and the goal is not reached: `holdLonger`.

**Drawing on the screen**
10. `start`: drawing goes on. `end`: drawing goes off.
11. `along`, `color`, `undo`, `straight`, `choose`, `cancel`, `shape` need drawing. If drawing goes off, or the pen goes down on the page while it is off: `startDrawing`. When drawing goes on again, this hint goes away. Finished steps stay ticked.
12. A stroke counts when it ends (`endedAt` is set), once. The eraser makes no strokes.
13. `along(a, b)`: the stroke covers at least 70% of the way from a to b, and its points are on average at most 25 points from that line. Else `missed`.
14. `color`: the sheet has this color. `undo`: the sheet has fewer strokes than before, not by the eraser. The undo button goes down while there is no stroke: `drawFirst`.
15. `straight(a, b)`: a stroke made as a straight line (a guide with `from` came before it), with one end at most 26 points from a and the other at most 26 points from b, in either direction. A stroke that is not made in this way: `needsButton`. Else `missed`.
16. `choose(action, button)`: the wheel closes by a release of the button while this action is marked. Release with another action: `otherItem` with that action. Release with no action: `nothingChosen`. The wheel closes while the button is still down: `penLeft`, and nothing counts.
17. `cancel(button)`: in one opening of the wheel, the pen goes to a group, then back to the center, then the button is released. Release with an action: `otherItem`. With a group but no action: `goToCenter`. No group in this opening: `goOutFirst`. Closed while the button is down: `penLeft`.
18. `shape(kind, target)`: a stroke that became clean by holding still. For `circle` and `box`: the rectangle around it covers at least 80% of the width and of the height of `target`, and its center is inside `target`. For `arrow`: its tip is at most 45 points from the center of `target`. For `line`: no rule about the place. Not clean by holding still, also when a chosen shape made it: `holdStill`. Another shape: `otherShape` with the shape that it became. In another place: `missed`.

## In the app
19. The film is at the left with the steps below it, the page at the right. Both are always visible.
20. A touch on the page, a press on a tablet button or the start of drawing pauses the film and its voice.
21. While the tablet works, the tutorial never goes to the next lesson by itself. When all steps are ticked, Next is marked.
22. Keys from tablet and pen buttons stop at the tutorial window: "Close Tab" does not close it. Undo and Redo work on the page. The real keyboard works as always.
23. No step asks for a button whose shortcut macOS itself takes (for example Screenshot). If the person has no button for an action, the page says how to add one, and that lesson has no steps.
24. The mouse can draw on the page, but it never ticks a step.
25. Nothing that is drawn is saved. No CPU use while nobody draws.
26. The last entry, Free Practice, is an empty page without film and steps.
27. At the end of the film, the voice reads the current step, and then each new one while the film does not play. It never talks over the film.
