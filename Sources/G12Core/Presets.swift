import CoreGraphics

/// Ready-made button sets. Tablet buttons go row by row: left, right, left, right...
public enum Preset: String, CaseIterable, Identifiable {
    case general = "General", writing = "Writing", browsing = "Browsing", coding = "Coding", drawing = "Drawing"
    public var id: String { rawValue }

    public var tabletButtons: [Action] {
        switch self {
        case .general: [
            Self.undo, Self.redo,
            Self.copy, Self.paste,
            .scrollUp, .scrollDown,
            Self.zoomOut, Self.zoomIn,
            .press("Cut", "⌘X", 7, cmd), .press("Select All", "⌘A", 0, cmd),
            Self.save, .press("Screenshot", "⇧⌘4", 21, cmd | shift)]
        // OpenBoard 1.7 shortcuts, from its source code (mainWindow.ui).
        case .writing: [
            Self.undo, .press("Redo", "⌘Y", 16, cmd),
            .press("Pen", "⌘P", 35, cmd), .press("Eraser", "⌘E", 14, cmd),
            .press("Marker", "⌘M", 46, cmd), .press("Select", "⌘F", 3, cmd),
            .press("Color 1", "1", 18, 0), .press("Color 2", "2", 19, 0),
            .press("Previous Page", "Page Up", 116, 0), .press("Next Page", "Page Down", 121, 0),
            Self.zoomOut, Self.openBoardZoomIn]
        case .browsing: [
            .press("Back", "⌘[", 33, cmd), .press("Forward", "⌘]", 30, cmd),
            .scrollUp, .scrollDown,
            .press("Previous Tab", "⌃⇧⇥", 48, ctrl | shift), .press("Next Tab", "⌃⇥", 48, ctrl),
            .press("New Tab", "⌘T", 17, cmd), .press("Close Tab", "⌘W", 13, cmd),
            .press("Reload", "⌘R", 15, cmd), .press("Reopen Tab", "⇧⌘T", 17, cmd | shift),
            Self.zoomOut, Self.zoomIn]
        // VS Code shortcuts. Editors made from VS Code use the same ones.
        case .coding: [
            Self.undo, Self.redo,
            Self.copy, Self.paste,
            .press("Comment", "⌘/", 44, cmd), Self.save,
            .press("Go Back", "⌃-", 27, ctrl), .press("Go to Definition", "F12", 111, fn),
            .press("Find File", "⌘P", 35, cmd), .press("All Commands", "⇧⌘P", 35, cmd | shift),
            .press("Terminal", "⌃`", 50, ctrl), .press("Side Bar", "⌘B", 11, cmd)]
        // Keys that Photoshop and Krita share.
        case .drawing: [
            Self.undo, Self.redo,
            .press("Brush", "B", 11, 0), .press("Eraser", "E", 14, 0),
            .press("Smaller Brush", "[", 33, 0), .press("Bigger Brush", "]", 30, 0),
            .press("Swap Colors", "X", 7, 0), .press("Default Colors", "D", 2, 0),
            .press("Hold to Move Page", "Space", 49, 0), Self.save,
            Self.zoomOut, Self.zoomIn]
        }
    }

    /// What each button does when it stays down.
    public var holdButtons: [Action] {
        let held: [Int: Action] = switch self {
        case .general: [4: .press("Page Up", "Page Up", 116, 0), 5: .press("Page Down", "Page Down", 121, 0), 6: Self.actualSize, 7: .fineArea]
        case .writing: [
            2: .straightLine, 4: .press("Laser Pointer", "⌘G", 5, cmd), 5: .press("Text", "⌘K", 40, cmd),
            6: .press("Color 3", "3", 20, 0), 7: .press("Color 4", "4", 21, 0),
            8: .press("First Page", "Home", 115, 0), 9: .press("Last Page", "End", 119, 0),
            10: Self.actualSize, 11: .fineArea]
        case .browsing: [2: .press("Top of Page", "Home", 115, 0), 3: .press("End of Page", "End", 119, 0), 10: Self.actualSize, 11: .fineArea]
        case .coding: [
            4: .press("Format File", "⇧⌥F", 3, shift | option), 6: .press("Go Forward", "⌃⇧-", 27, ctrl | shift),
            7: .press("Find Uses", "⇧F12", 111, fn | shift), 8: .press("Search All Files", "⇧⌘F", 3, cmd | shift)]
        case .drawing: [2: .straightLine, 10: Self.actualSize, 11: .fineArea]
        }
        return (0..<12).map { held[$0] ?? ($0 == 1 ? .drawOnScreen : .none) } // the same button in every app
    }

    /// Hold actions for buttons from an older version: only where the short press is still the one from this set.
    func holds(for taps: [Action?]) -> [Action?] {
        (0..<12).map { i in taps.count == 12 && taps[i] == tabletButtons[i] ? holdButtons[i] : nil }
    }

    /// Lower, upper. nil = same as everywhere else.
    public var penButtons: [Action?] {
        switch self {
        case .general: [.rightClick, Self.undo]
        case .browsing, .coding: [nil, .holdToScroll]
        case .writing, .drawing: [nil, nil]
        }
    }

    /// Apps that get this set at the start. An app that is not installed does no harm.
    var apps: [String] {
        switch self {
        case .general: []
        case .writing: ["org.oe-f.OpenBoard"]
        case .browsing: ["com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "ai.perplexity.comet", "com.microsoft.edgemac", "com.brave.Browser"]
        case .coding: ["com.microsoft.VSCode", "com.google.antigravity-ide"]
        case .drawing: ["com.adobe.Photoshop", "org.kde.krita"]
        }
    }

    public static var groups: [Profile] {
        allCases.filter { $0 != .general }.map { p in
            var g = Profile(id: p.rawValue, name: p.rawValue, apps: p.apps)
            g.apply(p)
            return g
        }
    }

    /// OpenBoard needs a real "+". With ⌘ down, macOS turns ⇧= into "=", so this is the + of the number pad.
    static let openBoardZoomIn = Action.press("Zoom In", "⌘+", 69, cmd)
    /// Version 1.2 saved this one. It does nothing in OpenBoard.
    static let badZoomIn = Action.press("Zoom In", "⇧⌘=", 24, cmd | shift)
    private static let actualSize = Action.press("Actual Size", "⌘0", 29, cmd)
    private static let undo = Action.press("Undo", "⌘Z", 6, cmd), redo = Action.press("Redo", "⇧⌘Z", 6, cmd | shift)
    private static let copy = Action.press("Copy", "⌘C", 8, cmd), paste = Action.press("Paste", "⌘V", 9, cmd), save = Action.press("Save", "⌘S", 1, cmd)
    private static let zoomIn = Action.press("Zoom In", "⌘=", 24, cmd), zoomOut = Action.press("Zoom Out", "⌘-", 27, cmd)
}

private let cmd = CGEventFlags.maskCommand.rawValue, shift = CGEventFlags.maskShift.rawValue
private let ctrl = CGEventFlags.maskControl.rawValue, fn = CGEventFlags.maskSecondaryFn.rawValue, option = CGEventFlags.maskAlternate.rawValue

extension Action {
    static func press(_ name: String, _ label: String, _ code: UInt16, _ flags: UInt64) -> Action {
        .key(code: code, flags: flags, label: label, name: name)
    }

    /// What the button does, for people.
    public var title: String {
        switch self {
        case .none: "Nothing"
        case .rightClick: "Right Click"
        case .middleClick: "Middle Click"
        case .scrollUp: "Scroll Up"
        case .scrollDown: "Scroll Down"
        case .holdToScroll: "Hold to Scroll"
        case .nextScreen: "Next Screen"
        case .straightLine: "Straight Line"
        case .fineArea: "Fine Writing"
        case .drawOnScreen: "Draw on Screen"
        case .wheel: "Wheel"
        case let .ink(c):
            switch c {
            case .undo: "Undo"
            case .redo: "Redo"
            case .pen: "Pen"
            case .eraser: "Eraser"
            case .marker: "Marker"
            case .fading: "Fading Ink"
            case .red: "Red"
            case .blue: "Blue"
            case .thinner: "Thinner"
            case .thicker: "Thicker"
            case .clear: "Clear All"
            case .yellow: "Yellow"
            case .black: "Black"
            case .green: "Green"
            case .white: "White"
            case .thin: "Thin"
            case .medium: "Medium"
            case .thick: "Thick"
            case .extraThick: "Extra Thick"
            case .freehand: "Freehand"
            case .line: "Line"
            case .arrow: "Arrow"
            case .box: "Box"
            case .circle: "Circle"
            }
        case let .key(_, _, label, name): name.flatMap { $0.isEmpty ? nil : $0 } ?? label
        }
    }
    /// The keys, when the title does not already say them.
    public var shortcut: String? {
        if case let .key(_, _, label, _) = self, label != title { return label }
        return nil
    }
}
