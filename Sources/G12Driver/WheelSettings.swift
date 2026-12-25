import SwiftUI
import G12Core

/// What is in the wheel, its size, its speed and its button.
struct WheelSettingsView: View {
    @ObservedObject var model: Model
    @State private var kind = WheelSetup.Kind.color
    @State private var chosen = ""

    private var setup: WheelSetup { model.settings.wheel }
    private var shown: Int? { setup.groups.firstIndex { $0.kind == kind } }

    var body: some View {
        Form {
            Section {
                WheelTrial(model: model, open: kind, chosen: $chosen).frame(height: 250)
            } footer: { Note(chosen.isEmpty ? "Press in the picture and hold: the wheel opens in its real size. Move to an item and release." : "You chose \(chosen).") }
            Section {
                HStack(alignment: .top, spacing: 18) {
                    VStack(spacing: 2) { ForEach(kinds) { group($0) } }.frame(maxWidth: .infinity)
                    Divider()
                    VStack(spacing: 2) {
                        if shown == nil { Text("\(kind.title) is not in the wheel. Turn it on at the left.").foregroundStyle(.secondary).padding(.top, 8) }
                        else { ForEach(items, id: \.self) { item($0) } }
                    }.frame(maxWidth: .infinity)
                }
            } header: { Text("Groups, and what is in them") } footer: { Note("The arrows change the order. The first group is at the top of the wheel, and the others follow clockwise.") }
            Section {
                Picker("Open the wheel with", selection: $model.settings.wheel.button) { ForEach(WheelSetup.buttons, id: \.self) { Text(ButtonFinder.name($0).capitalizedFirst).tag($0) } }
                Slider(value: $model.settings.wheel.size, in: WheelSetup.sizes) { Text("Size") } minimumValueLabel: { Text("Small") } maximumValueLabel: { Text("Large") }
                seconds("Wheel shows after", \.showTime, WheelSetup.showTimes)
                seconds("Group opens after", \.dwellTime, WheelSetup.dwellTimes)
                seconds("Other group after", \.switchTime, WheelSetup.switchTimes)
            } footer: { Note(buttonNote + " A quick move always works, also before the wheel shows.") }
            Section { Button("Back to Standard") { model.settings.wheel = .standard; chosen = "" }.disabled(setup == .standard) }
        }
    }

    private var buttonNote: String {
        switch setup.button {
        case 102: "The wheel works while you draw on the screen."
        case 101: "While you draw, the upper pen button then does Undo."
        default: "Hold this tablet button while you draw. Its short press stays the same, and the upper pen button does Redo."
        }
    }
    private func seconds(_ name: String, _ path: WritableKeyPath<WheelSetup, Double>, _ range: ClosedRange<Double>) -> some View {
        LabeledContent(name) {
            Slider(value: Binding(get: { setup[keyPath: path] }, set: { model.settings.wheel[keyPath: path] = min(max(($0 * 100).rounded() / 100, range.lowerBound), range.upperBound) }), in: range).accessibilityLabel(name)
            Text(String(format: "%.2f s", setup[keyPath: path])).monospacedDigit().frame(width: 52)
        }
    }

    // MARK: Lists. First what is in the wheel, in its order, then the rest.

    private var kinds: [WheelSetup.Kind] { let on = setup.groups.map(\.kind); return on + WheelSetup.Kind.allCases.filter { !on.contains($0) } }
    private var items: [Action] {
        guard let g = shown else { return [] }
        let on = setup.groups[g].items
        return on + WheelSetup.standardGroup(kind).items.filter { !on.contains($0) }
    }

    private func group(_ k: WheelSetup.Kind) -> some View {
        let i = setup.groups.firstIndex { $0.kind == k }
        return row(k.title, place: i, count: setup.groups.count, picture: Image(systemName: k.symbol).frame(width: 24)) { on in
            if on { model.settings.wheel.groups.append(WheelSetup.standardGroup(k)) } else { model.settings.wheel.groups.removeAll { $0.kind == k } }
            kind = k
        } move: { model.settings.wheel.groups.swapAt($0, $1) }
        .background(k == kind ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle()).onTapGesture { kind = k }
        .accessibilityAddTraits(k == kind ? .isSelected : [])
    }
    private func item(_ a: Action) -> some View {
        let g = shown ?? 0, on = setup.groups[g].items
        return row(WheelFace.name(a), place: on.firstIndex(of: a), count: on.count, picture: WheelFace(action: a).frame(width: 34, height: 34).background(Color(white: 0.2), in: Circle()).scaleEffect(0.7).frame(width: 26, height: 24)) { add in
            if add { model.settings.wheel.groups[g].items.append(a) } else { model.settings.wheel.groups[g].items.removeAll { $0 == a } }
        } move: { model.settings.wheel.groups[g].items.swapAt($0, $1) }
    }
    /// The last one that is on cannot be turned off.
    private func row(_ name: String, place: Int?, count: Int, picture: some View, set: @escaping (Bool) -> Void, move: @escaping (Int, Int) -> Void) -> some View {
        HStack(spacing: 6) {
            Toggle(name, isOn: Binding(get: { place != nil }, set: set)).toggleStyle(.checkbox).labelsHidden().disabled(place != nil && count == 1)
            picture
            Text(name).foregroundStyle(place == nil ? .secondary : .primary).lineLimit(1)
            Spacer(minLength: 0)
            Button { if let p = place { move(p, p - 1) } } label: { Image(systemName: "chevron.up") }.disabled(place == nil || place == 0).accessibilityLabel("Move \(name) up")
            Button { if let p = place { move(p, p + 1) } } label: { Image(systemName: "chevron.down") }.disabled(place == nil || place == count - 1).accessibilityLabel("Move \(name) down")
        }.buttonStyle(.borderless).padding(.horizontal, 6).frame(height: 30)
    }
}

extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }

/// A picture of the wheel with one group open. Press in it, and the real wheel opens at the pointer.
private struct WheelTrial: View {
    @ObservedObject var model: Model
    let open: WheelSetup.Kind
    @Binding var chosen: String
    @State private var wheel: Wheel?
    @State private var clock: Task<Void, Never>?

    var body: some View {
        GeometryReader { g in
            let k = min(g.size.height / (WheelView.size * picture.setup.size) * 1.16, 1)
            WheelView(state: WheelState(wheel: picture)).scaleEffect(k).frame(width: g.size.width, height: g.size.height)
        }
        .background(Color(white: 0.3)).clipShape(RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { _ in move() }.onEnded { _ in end() })
        .onDisappear { close() }
        .accessibilityElement().accessibilityLabel("Picture of the wheel")
    }

    private var picture: Wheel {
        let s = model.settings.wheel, c = CGPoint(x: 500, y: 500), g = s.groups.firstIndex { $0.kind == open }
        var w = Wheel(at: c, in: CGRect(x: 0, y: 0, width: 1000, height: 1000), time: 0, setup: s)
        let a = g.map { s.angle(group: $0) * .pi / 180 } ?? 0, r = g == nil ? 0 : 50 * s.size
        for t in [1.0, 3] { w.update(CGPoint(x: c.x + r * sin(a), y: c.y - r * cos(a)), at: t) }
        return w
    }

    private static func pointer() -> CGPoint { CGEvent(source: nil)?.location ?? .zero }
    private func move() {
        let t = ProcessInfo.processInfo.systemUptime, p = Self.pointer()
        if wheel == nil {
            let screen = NSScreen.screens.compactMap { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }.map(CGDisplayBounds).first { $0.contains(p) } ?? CGDisplayBounds(CGMainDisplayID())
            wheel = Wheel(at: p, in: screen, time: t, setup: model.settings.wheel); chosen = ""
            // The times must pass also while the pointer rests.
            clock = Task { while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(25)); if !Task.isCancelled { move() } } }
        } else { wheel?.update(p, at: t) }
        model.showTrial(wheel)
    }
    private func end() { move(); chosen = wheel?.action.map(WheelFace.name) ?? "nothing"; close() }
    private func close() { guard wheel != nil else { return }; clock?.cancel(); clock = nil; wheel = nil; model.showTrial(nil) }
}
