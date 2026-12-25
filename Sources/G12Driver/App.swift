import SwiftUI
import G12Core

@main
enum Main {
    static func main() {
        if Recovery.isGuard { Recovery.runGuard() }
        if TutorialPreview.isWanted { MainActor.assumeIsolated { TutorialPreview.run() } }
        G12App.main()
    }
}

struct G12App: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene { SwiftUI.Settings { SettingsView(model: delegate.model) } }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()
    private var status: StatusItem?
    private var terminate: DispatchSourceSignal?
    func applicationDidFinishLaunching(_ n: Notification) {
        status = StatusItem(model: model)
        if Recovery.count > 0 { model.releaseEverything() }
        Recovery.start()
        // A normal end of the process is also a normal quit.
        signal(SIGTERM, SIG_IGN)
        terminate = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        terminate?.setEventHandler { NSApp.terminate(nil) }
        terminate?.resume()
        if !Tutorial.wasSeen, Recovery.count == 0 { model.openTutorial() }
        if CommandLine.arguments.contains("--update") { model.updater.check(asks: false) }
    }
    /// The user opens the app again from Finder.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { StatusItem.openSettings(); return false }
}

struct UpdateRow: View {
    @ObservedObject var updater: Updater
    var body: some View { Button(updater.activity ?? "Check for Updates…") { updater.check() }.disabled(updater.activity != nil) }
}

/// One button for each problem that the user can fix.
struct FixButtons: View {
    @ObservedObject var model: Model
    var body: some View {
        if model.oldDriverRunning { Button("Quit Old Driver") { model.quitOldDriver() } }
        if !model.trusted { Button("Allow Accessibility…") { model.askForPermission() } }
        if !model.canRead { Button("Allow Input Monitoring…") { model.openInputMonitoring() } }
        if model.needsRestart { Button("Restart G12 Driver") { model.restart() } }
    }
}

struct SettingsView: View {
    @ObservedObject var model: Model
    @State private var group: String?
    @State private var slot = 0
    @State private var page = 0
    @State private var pressure = 0.0

    var body: some View {
        TabView(selection: $model.tab) {
            general.tabItem { Label("General", systemImage: "gearshape") }.tag(Model.Tab.general)
            buttons.tabItem { Label("Buttons", systemImage: "button.programmable") }.tag(Model.Tab.buttons)
            WheelSettingsView(setup: $model.settings.wheel, trial: model.showTrial).tabItem { Label("Wheel", systemImage: "circle.hexagongrid") }.tag(Model.Tab.wheel)
            area.tabItem { Label("Area", systemImage: "rectangle.dashed") }.tag(Model.Tab.area)
            pen.tabItem { Label("Pen", systemImage: "pencil.tip") }.tag(Model.Tab.pen)
            HealthView(model: model).tabItem { Label("Health", systemImage: "waveform.path.ecg") }.tag(Model.Tab.health)
        }
        .formStyle(.grouped).frame(width: 660, height: 740)
        .onAppear { model.readStartsAtLogin() }
    }

    private var general: some View {
        Form {
            Section {
                LabeledContent("Status", value: model.status)
                FixButtons(model: model)
                Toggle("Start at login", isOn: Binding(get: { model.startsAtLogin }, set: { model.setStartsAtLogin($0) }))
            }
            Section {
                LabeledContent { Button("Open Tutorial") { model.openTutorial() } } label: { Text("Tutorial"); Text("short films of each feature, and a page to practice with the pen") }
            }
            Section {
                Toggle("Show button names on the screen", isOn: $model.settings.showsNames)
            } footer: { Note("When you press a tablet button, its name appears for a moment at the bottom of the screen. To see all buttons, point at the pen icon in the menu bar. If the app hides the menu bar, as OpenBoard does, push the pointer against the top edge of the screen.") }
            Section {
                LabeledContent("Draw on top of any app", value: "Hold row 1, right")
            } footer: { Note("The pen then draws on a clear sheet, and the app below gets nothing from it. The tablet buttons become drawing tools. Hold \(ButtonFinder.name(model.settings.wheel.button)) to open the wheel: move to a group, then to an item, and release. Move around the first ring to change the group, or go back to the center to choose nothing. Hold the pen still at the end of a rough line, arrow, box or circle to make it clean. Press the bottom right button when you are done.") }
            Section("Permissions") {
                permission("Accessibility", model.trusted, "moves the cursor and presses keys")
                permission("Input Monitoring", model.canRead, "reads the tablet")
            }
            Section("Settings backup") {
                HStack { Button("Save Backup…") { model.exportSettings() }; Button("Load Backup…") { model.importSettings() } }
            }
            Section {
                LabeledContent("Version", value: Model.version)
                UpdateRow(updater: model.updater)
                Button("Show Log") { model.showLog() }
            }
            if let m = model.message { Text(m).foregroundStyle(.red) }
        }
    }

    private func permission(_ name: String, _ on: Bool, _ use: String) -> some View {
        LabeledContent {
            Label(on ? "On" : "Off", systemImage: on ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(on ? .green : .red)
        } label: { Text(name); Text(use) }
    }

    // MARK: Buttons

    /// nil = all other apps. The group can disappear when a backup is loaded.
    private var groupIndex: Int? { model.settings.profiles.firstIndex { $0.id == group } }

    private func shared(_ slot: Int) -> Action {
        slot > 100 ? model.settings.penButtons[slot - 101] : model.settings.tabletButtons[slot]
    }
    private func own(_ slot: Int) -> Action? {
        guard let g = groupIndex else { return shared(slot) }
        let p = model.settings.profiles[g]
        return slot > 100 ? p.penButtons[slot - 101] : p.tabletButtons[slot]
    }
    private func set(_ slot: Int, _ a: Action?) {
        if let g = groupIndex {
            if slot > 100 { model.settings.profiles[g].penButtons[slot - 101] = a } else { model.settings.profiles[g].tabletButtons[slot] = a }
        } else if let a {
            if slot > 100 { model.settings.penButtons[slot - 101] = a } else { model.settings.tabletButtons[slot] = a }
        }
    }

    private func hold(_ slot: Int) -> Action {
        guard let g = groupIndex else { return model.settings.holdButtons[slot] }
        let p = model.settings.profiles[g]
        return p.holdButtons[slot] ?? (p.tabletButtons[slot] == nil ? model.settings.holdButtons[slot] : .none)
    }
    private func setHold(_ slot: Int, _ a: Action) {
        if let g = groupIndex { model.settings.profiles[g].holdButtons[slot] = a } else { model.settings.holdButtons[slot] = a }
    }

    private var buttons: some View {
        Form {
            Section {
                HStack {
                    Picker("Buttons for", selection: Binding(get: { groupIndex == nil ? nil : group }, set: { group = $0 })) {
                        ForEach(model.settings.profiles) { Text($0.name).tag(String?.some($0.id)) }
                        Divider()
                        Text("All other apps").tag(String?.none)
                    }.fixedSize()
                    Spacer()
                    Menu("Use Preset") { ForEach(Preset.allCases) { p in Button(p.rawValue) { use(p) } } }.fixedSize()
                    Button("New Group") { group = model.newGroup() }.fixedSize()
                }
                if let g = groupIndex { groupRows(g) }
            }
            Section {
                TabletPicture(action: { own($0) ?? shared($0) }, hold: hold, pressed: model.pressed, selected: $slot).listRowInsets(EdgeInsets())
            } footer: { Note("Press a button on the tablet or pen to select it here. Buttons do nothing else while this tab is open.") }
            Section {
                ActionRow(name: slotName, action: Binding(get: { own(slot) }, set: { set(slot, $0) }), shared: groupIndex == nil ? nil : shared(slot))
                    .id("\(group ?? "")-\(slot)")
                if case let .key(code, flags, label, name) = own(slot) {
                    TextField("Name", text: Binding(get: { name ?? "" }, set: { set(slot, .key(code: code, flags: flags, label: label, name: $0)) }), prompt: Text(label))
                }
            }
            if slot < 12 {
                Section {
                    ActionRow(name: "When you hold it", action: Binding(get: { hold(slot) }, set: { setHold(slot, $0 ?? .none) }), shared: nil)
                        .id("hold-\(group ?? "")-\(slot)")
                    if case let .key(code, flags, label, name) = hold(slot) {
                        TextField("Name", text: Binding(get: { name ?? "" }, set: { setHold(slot, .key(code: code, flags: flags, label: label, name: $0)) }), prompt: Text(label))
                    }
                } footer: { Note("Straight Line and Fine Writing work while you hold the button and write with the pen.") }
            }
        }
        .onChange(of: model.pressed) { old, now in if let s = now.subtracting(old).first { slot = s } }
    }

    private var slotName: String {
        switch slot {
        case 101: "Lower pen button"
        case 102: "Upper pen button"
        default: "Row \(slot / 2 + 1), \(slot % 2 == 0 ? "left" : "right")"
        }
    }

    private func use(_ p: Preset) {
        if let g = groupIndex { model.settings.profiles[g].apply(p) } else {
            var s = model.settings
            s.tabletButtons = p.tabletButtons; s.holdButtons = p.holdButtons
            s.penButtons = zip(p.penButtons, s.penButtons).map { $0 ?? $1 }
            model.settings = s
        }
    }

    @ViewBuilder private func groupRows(_ g: Int) -> some View {
        let p = model.settings.profiles[g]
        HStack {
            TextField("Group name", text: Binding(get: { p.name }, set: { model.settings.profiles[g].name = $0 }))
            Button("Delete Group", role: .destructive) { group = nil; model.settings.profiles.removeAll { $0.id == p.id } }
        }
        LabeledContent("Apps") {
            HStack {
                let installed = p.apps.compactMap { id in Model.appName(id).map { (id: id, name: $0) } }
                Text(installed.isEmpty ? "None yet" : installed.map(\.name).joined(separator: ", ")).lineLimit(2)
                Menu("Change") {
                    ForEach(installed, id: \.id) { a in Button("Remove \(a.name)") { model.settings.profiles[g].apps.removeAll { $0 == a.id } } }
                    Divider()
                    ForEach(Model.runningApps().filter { !p.apps.contains($0.id) }, id: \.id) { a in Button("Add \(a.name)") { model.add(app: a.id, to: p.id) } }
                    Divider()
                    Button("Choose App…") { model.chooseApp(for: p.id) }
                }.fixedSize()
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
                TestPad(page: page) { pressure = $0 }.frame(height: 150).clipShape(RoundedRectangle(cornerRadius: 6))
                HStack {
                    ProgressView(value: min(max(pressure, 0), 1)) { Text("Pressure \(Int(pressure * 100))%").monospacedDigit() }
                    Button("Clear") { page += 1 }
                }
            } header: { Text("Write here to test") }
            Section {
                Slider(value: $model.settings.firmness, in: 200...750) { Text("Pressure") } minimumValueLabel: { Text("Soft") } maximumValueLabel: { Text("Firm") }
            } footer: { Note("Firm: you must press harder for a thick line.") }
            Section {
                Slider(value: $model.settings.smoothing, in: 0...1) { Text("Line smoothing") } minimumValueLabel: { Text("Off") } maximumValueLabel: { Text("High") }
            } footer: { Note("Removes shake from your handwriting. With a high value, the line follows the pen more slowly.") }
            Section {
                Slider(value: $model.settings.tapSteadiness, in: 0...8) { Text("Tap steadiness") } minimumValueLabel: { Text("Off") } maximumValueLabel: { Text("High") }
            } footer: { Note("Keeps the cursor still during a tap. Use a low value for small handwriting.") }
        }
    }
}

/// Help text under a section.
struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading) }
}

struct ActionRow: View {
    let name: String
    /// nil = same as all apps.
    @Binding var action: Action?
    /// The action for all apps, when this row belongs to one app.
    let shared: Action?
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        LabeledContent {
            Menu(recording ? "Press keys…" : action?.title ?? "Same (\((shared ?? .none).title))") {
                if shared != nil { Button("Same as All Apps") { action = nil }; Divider() }
                Button("Record Shortcut…") { start() }
                Divider()
                ForEach(Preset.allCases) { p in
                    Menu(p.rawValue) { ForEach(p.tabletButtons + p.holdButtons.filter { if case .key = $0 { true } else { false } }, id: \.self) { a in Button(a.shortcut.map { "\(a.title)  \($0)" } ?? a.title) { action = a } } }
                }
                Divider()
                ForEach([Action.rightClick, .middleClick, .scrollUp, .scrollDown, .holdToScroll, .nextScreen, .straightLine, .fineArea, .drawOnScreen], id: \.self) { a in
                    Button(a.title) { action = a }
                }
                Divider()
                Button(Action.none.title) { action = Action.none }
            }.frame(width: 190)
        } label: {
            Text(name)
        }
        .onDisappear(perform: stop)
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
