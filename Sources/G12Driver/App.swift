import SwiftUI
import G12Core

@main
struct G12App: App {
    @StateObject private var model = Model()

    var body: some Scene {
        MenuBarExtra("G12 Tablet", systemImage: model.working ? "pencil.tip.crop.circle" : "pencil.tip.crop.circle.badge.minus") {
            MenuContent(model: model)
        }
        SwiftUI.Settings { SettingsView(model: model) }
    }
}

struct MenuContent: View {
    @ObservedObject var model: Model
    @Environment(\.openSettings) private var openSettings
    var body: some View {
        Text(model.status)
        if model.oldDriverRunning { Button("Quit Old Driver") { model.quitOldDriver() } }
        if !model.trusted { Button("Allow Accessibility…") { model.askForPermission() } }
        Divider()
        Toggle("Pause", isOn: $model.paused)
        Button("Settings…") { NSApp.activate(ignoringOtherApps: true); openSettings() }.keyboardShortcut(",")
        Divider()
        Button("Quit G12 Driver") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

struct SettingsView: View {
    @ObservedObject var model: Model
    var body: some View {
        TabView {
            general.tabItem { Label("General", systemImage: "gearshape") }
            buttons.tabItem { Label("Buttons", systemImage: "button.programmable") }
            area.tabItem { Label("Area", systemImage: "rectangle.dashed") }
            pen.tabItem { Label("Pen", systemImage: "pencil.tip") }
        }
        .formStyle(.grouped).frame(width: 460, height: 440)
    }

    private var general: some View {
        Form {
            LabeledContent("Status", value: model.status)
            if model.oldDriverRunning { Button("Quit Old Driver") { model.quitOldDriver() } }
            if !model.trusted { Button("Allow Accessibility…") { model.askForPermission() } }
            Toggle("Start at login", isOn: Binding(get: { model.startsAtLogin }, set: { model.setStartsAtLogin($0) }))
            if let m = model.message { Text(m).foregroundStyle(.red) }
        }
    }

    private var buttons: some View {
        Form {
            Section("Pen") {
                ActionRow(name: "Lower button", action: $model.settings.penButtons[0])
                ActionRow(name: "Upper button", action: $model.settings.penButtons[1])
            }
            Section("Tablet, top to bottom") {
                ForEach(0..<12, id: \.self) { i in ActionRow(name: "Button \(i + 1)", action: $model.settings.tabletButtons[i]) }
            }
        }
    }

    private var area: some View {
        Form {
            Picker("Screen", selection: $model.settings.display) {
                Text("Main screen").tag(String?.none)
                Text("All screens").tag(String?.some("all"))
                ForEach(Model.displays(), id: \.id) { Text($0.name).tag(String?.some($0.id)) }
            }
            Picker("Rotation", selection: $model.settings.rotation) {
                ForEach([0, 90, 180, 270], id: \.self) { Text("\($0)°").tag($0) }
            }
            Toggle("Keep handwriting proportions", isOn: $model.settings.keepProportions)
            LabeledContent("Tablet area in use") {
                Slider(value: $model.settings.areaScale, in: 0.3...1)
                Text("\(Int(model.settings.areaScale * 100))%").monospacedDigit().frame(width: 44)
            }
        }
    }

    private var pen: some View {
        Form {
            Section {
                Slider(value: $model.settings.firmness, in: 200...750) { Text("Pressure") } minimumValueLabel: { Text("Soft") } maximumValueLabel: { Text("Firm") }
            } footer: { Text("Firm: you must press harder for a thick line.") }
            Section {
                Slider(value: $model.settings.tapSteadiness, in: 0...8) { Text("Tap steadiness") } minimumValueLabel: { Text("Off") } maximumValueLabel: { Text("High") }
            } footer: { Text("Keeps the cursor still during a tap. Use a low value for small handwriting.") }
        }
    }
}

struct ActionRow: View {
    let name: String
    @Binding var action: Action
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        LabeledContent(name) {
            Menu(recording ? "Press keys…" : title) {
                Button("Record Shortcut…") { start() }
                Divider()
                Button("Right Click") { action = .rightClick }
                Button("Middle Click") { action = .middleClick }
                Button("Scroll Up") { action = .scrollUp }
                Button("Scroll Down") { action = .scrollDown }
                Divider()
                Button("Nothing") { action = .none }
            }.frame(width: 170)
        }
        .onDisappear(perform: stop)
    }

    private var title: String {
        switch action {
        case .none: "Nothing"
        case .rightClick: "Right Click"
        case .middleClick: "Middle Click"
        case .scrollUp: "Scroll Up"
        case .scrollDown: "Scroll Down"
        case let .key(_, _, label): label
        }
    }

    private func start() {
        stop(); recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { e in
            defer { stop() }
            guard e.type == .keyDown else { return e }
            let flags = e.modifierFlags.intersection([.command, .shift, .option, .control, .function])
            action = .key(code: e.keyCode, flags: UInt64(flags.rawValue), label: Self.label(e, flags))
            return nil
        }
    }
    private func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil; recording = false
    }

    private static func label(_ e: NSEvent, _ f: NSEvent.ModifierFlags) -> String {
        let special: [UInt16: String] = [36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "Esc", 117: "⌦", 123: "←", 124: "→", 125: "↓", 126: "↑",
            115: "Home", 119: "End", 116: "Page Up", 121: "Page Down", 122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"]
        return (f.contains(.control) ? "⌃" : "") + (f.contains(.option) ? "⌥" : "") + (f.contains(.shift) ? "⇧" : "") + (f.contains(.command) ? "⌘" : "")
            + (special[e.keyCode] ?? e.charactersIgnoringModifiers?.uppercased() ?? "Key \(e.keyCode)")
    }
}
