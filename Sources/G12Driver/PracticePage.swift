import SwiftUI
import G12Core

/// The page beside the film: the targets of the lesson, with the person's own ink above them.
struct PracticePage: View {
    @ObservedObject var tutorial: Tutorial
    let lesson: Lesson
    let set: G12Core.Settings
    @ObservedObject private var look: Look
    @MainActor final class Look: ObservableObject { @Published var group: String? }

    init(tutorial: Tutorial, lesson: Lesson, set: G12Core.Settings, look: Look) { self.tutorial = tutorial; self.lesson = lesson; self.set = set; self.look = look }

    private var done: Int { tutorial.practice.done }
    private var goal: Practice.Goal? { lesson.steps.indices.contains(done) ? lesson.steps[done].goal : nil }

    var body: some View {
        ZStack {
            Color(white: 0.965)
            targets.frame(width: PracticePlan.size.width, height: PracticePlan.size.height, alignment: .topLeading).environment(\.colorScheme, .light)
            TestPad(page: 0, tutorial: tutorial) { _ in }.id(lesson.id)
            // Above the ink, because these take clicks.
            if lesson.id == "apps" { apps }
        }
        .overlay(alignment: .bottomTrailing) { Button("Clear") { tutorial.pad?.clear() }.controlSize(.small).environment(\.colorScheme, .light).padding(10) }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain).accessibilityLabel("Practice page")
    }

    @ViewBuilder private var targets: some View {
        if let m = lesson.missing { message(m, "Then open this lesson again.") } else {
            switch lesson.id {
            case "connect": connect
            case "pen": pen
            case "buttons": buttons
            case "fine": fine
            case "draw": document
            case "straight": lines
            case "wheel": wheel
            case "shapes": chart
            case "health":
                VStack(spacing: 14) {
                    message("Does the pen reach all edges of the screen?", "If not, calibrate it. This takes less than a minute.")
                    if let m = tutorial.model { Button("Open Health") { m.openHealth() }.controlSize(.large) }
                }.frame(height: 420)
            case "free": free
            default: EmptyView()
            }
        }
    }

    // MARK: Parts

    private static let ink = Color(white: 0.25), pale = Color(white: 0.82)
    private func message(_ a: String, _ b: String) -> some View {
        VStack(spacing: 8) { Text(a).font(.title3.weight(.semibold)).foregroundStyle(Self.ink); Text(b).foregroundStyle(.secondary) }
            .multilineTextAlignment(.center).padding(40).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    /// A round target. It gets green when its step is done.
    private func dot(_ p: CGPoint, done: Bool, on: Bool = true, size: Double = 34) -> some View {
        ZStack {
            Circle().fill(done ? Color.green : on ? Color.accentColor : Self.pale)
            if done { Image(systemName: "checkmark").font(.system(size: size * 0.45, weight: .bold)).foregroundStyle(.white) }
        }.frame(width: size, height: size).offset(x: p.x - size / 2, y: p.y - size / 2)
    }
    private func label(_ t: String, x: Double, y: Double) -> some View { Text(t).font(.callout).foregroundStyle(.secondary).offset(x: x, y: y) }

    private var connect: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let m = tutorial.model { ConnectLights(model: m, pen: done > 1) } else { light("The tablet is connected", done > 0); light("Both permissions are on", done > 0); light("The pen is seen", done > 1) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    fileprivate func light(_ t: String, _ on: Bool) -> some View { ConnectLights.light(t, on) }

    private var pen: some View {
        ZStack(alignment: .topLeading) {
            ForEach(PracticePlan.dots.indices, id: \.self) { i in dot(PracticePlan.dots[i], done: done > 0 || tutorial.practice.hits.contains(i)) }
            // From thin to thick.
            Path { p in p.move(to: CGPoint(x: 90, y: 400)); p.addLine(to: CGPoint(x: 510, y: 384)); p.addLine(to: CGPoint(x: 510, y: 416)); p.closeSubpath() }
                .fill(done > 1 ? Color.green.opacity(0.5) : goal == .pressure ? Color.accentColor.opacity(0.35) : Self.pale)
            label("light", x: 90, y: 424); label("hard", x: 484, y: 424)
        }
    }

    private var buttons: some View {
        var now = -1
        if case let .press(s)? = goal { now = s }
        return VStack {
            Spacer()
            // The lit button is the one to press.
            TabletPicture(action: { $0 > 100 ? set.penButtons[$0 - 101] : set.tabletButtons[$0] }, hold: { set.holdButtons[$0] }, pressed: now < 0 ? [] : [now], selected: .constant(-1))
                .frame(width: 580).environment(\.colorScheme, .dark)
            Spacer()
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var fine: some View {
        let b = PracticePlan.box
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6).fill(done > 1 ? Color.green.opacity(0.15) : .white)
            RoundedRectangle(cornerRadius: 6).stroke(done > 1 ? Color.green : goal == .write(b) ? Color.accentColor : Self.pale, lineWidth: 2)
            Rectangle().fill(Self.pale).frame(height: 1).offset(y: b.height * 0.72)
        }.frame(width: b.width, height: b.height).offset(x: b.minX, y: b.minY)
    }

    private var document: some View {
        let h = PracticePlan.heading
        return ZStack(alignment: .topLeading) {
            Text("Notes for Monday").font(.system(size: 36, weight: .bold)).foregroundStyle(Self.ink).offset(x: h.from.x, y: h.from.y - 50)
            Path { p in p.move(to: h.from); p.addLine(to: h.to) }.stroke(Self.pale, style: StrokeStyle(lineWidth: 3, dash: [8, 7]))
            VStack(alignment: .leading, spacing: 22) {
                ForEach([400.0, 370, 420, 340, 390, 230], id: \.self) { RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.88)).frame(width: $0, height: 10) }
            }.offset(x: h.from.x, y: 220)
        }
    }

    private var lines: some View {
        ZStack(alignment: .topLeading) {
            ForEach([(PracticePlan.lineA, 1), (PracticePlan.lineB, 2)], id: \.1) { l, n in
                dot(l.from, done: done > n, on: done == n, size: 26); dot(l.to, done: done > n, on: done == n, size: 26)
            }
        }
    }

    /// The items to choose, one after the other.
    private var wheel: some View {
        let wanted = lesson.steps.enumerated().compactMap { i, s in if case let .choose(a, _) = s.goal { (i, a) } else { nil } }
        return VStack(spacing: 26) {
            HStack(spacing: 44) {
                ForEach(wanted, id: \.0) { i, a in
                    VStack(spacing: 10) {
                        ZStack { Circle().fill(Color(white: 0.15)); WheelFace(action: a) }.frame(width: 46, height: 46).scaleEffect(1.5).frame(width: 72, height: 72)
                            .overlay(Circle().stroke(done > i ? Color.green : done == i ? Color.accentColor : .clear, lineWidth: 4).padding(-6))
                        Text(WheelFace.name(a)).font(.headline).foregroundStyle(Self.ink)
                        Image(systemName: done > i ? "checkmark.circle.fill" : "circle").foregroundStyle(done > i ? .green : Self.pale)
                    }
                }
            }
            Text("Open the wheel anywhere on the page. Try your new tool too.").foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity).padding(.top, 60)
    }

    private var chart: some View {
        let t = PracticePlan.title, bar = PracticePlan.bar
        return ZStack(alignment: .topLeading) {
            Text("Rain this week").font(.system(size: 28, weight: .bold)).foregroundStyle(Self.ink).frame(width: t.width, height: t.height).offset(x: t.minX, y: t.minY)
            ForEach([(0, 70.0), (1, 110), (3, 90)], id: \.0) { i, h in Rectangle().fill(Self.pale).frame(width: bar.width, height: h).offset(x: bar.minX + Double(i - 2) * 88, y: bar.maxY - h) }
            Rectangle().fill(.orange).frame(width: bar.width, height: bar.height).offset(x: bar.minX, y: bar.minY)
            Rectangle().fill(Color(white: 0.6)).frame(width: 380, height: 2).offset(x: 110, y: bar.maxY)
            Circle().fill(.red).frame(width: 20, height: 20).offset(x: PracticePlan.dot.x - 10, y: PracticePlan.dot.y - 10)
        }
    }

    private var free: some View {
        let f = ButtonFinder(tutorial.settings)
        func line(_ t: String) -> some View { Text(t).font(.callout).foregroundStyle(.secondary) }
        return VStack(alignment: .leading, spacing: 5) {
            if let p = f.find(.drawOnScreen) {
                line("\(p.order): draw with every tool. \(f.whileDrawing(.drawOnScreen).order) to end.")
                line("While you draw, hold \(ButtonFinder.name(tutorial.settings.wheel.button)) for the wheel.")
            }
            if let p = f.find(.fineArea) { line("Hold \(p.name): Fine Writing.") }
        }.padding(18)
    }

    /// Tap an app group to see its buttons.
    private var apps: some View {
        let s = tutorial.settings, group = s.profiles.first { $0.id == look.group }, r = group.map { s.resolved(for: $0.apps.first) } ?? s
        return VStack(spacing: 14) {
            Text("Tap a group to see its buttons.").font(.headline).foregroundStyle(Self.ink)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], spacing: 8) {
                ForEach(s.profiles.filter { !$0.apps.isEmpty }.map { ($0.id, $0.name) } + [("", "All other apps")], id: \.0) { id, name in
                    let on = (look.group ?? "") == id
                    Button { look.group = id.isEmpty ? nil : id } label: {
                        Text(name).lineLimit(1).font(.callout.weight(.semibold)).foregroundStyle(on ? .white : Self.ink).frame(maxWidth: .infinity).padding(.vertical, 9)
                            .background(on ? Color.accentColor : Color(white: 0.88), in: Capsule()).contentShape(Capsule())
                    }.buttonStyle(.plain)
                }
            }.frame(width: 560)
            TabletPicture(action: { $0 > 100 ? r.penButtons[$0 - 101] : r.tabletButtons[$0] }, hold: { r.holdButtons[$0] }, pressed: [], selected: .constant(-1)).frame(width: 580)
        }.frame(width: PracticePlan.size.width)
    }
}

/// What the pen needs before it works. Follows the real state.
struct ConnectLights: View {
    @ObservedObject var model: Model
    let pen: Bool
    var body: some View {
        Self.light("The tablet is connected", model.connected)
        Self.light("Both permissions are on", model.trusted && model.canRead)
        Self.light("The pen is seen", pen)
    }
    static func light(_ t: String, _ on: Bool) -> some View {
        HStack(spacing: 14) {
            Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 30)).foregroundStyle(on ? .green : Color(white: 0.75))
            Text(t).font(.title2).foregroundStyle(Color(white: on ? 0.25 : 0.55))
        }.accessibilityElement(children: .combine).accessibilityValue(on ? "Yes" : "Not yet")
    }
}
