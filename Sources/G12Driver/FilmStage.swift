import SwiftUI
import G12Core

/// One moment of a lesson: the tablet with the hand at the left, the screen at the right, the text below.
struct FilmStage: View {
    static let size = CGSize(width: 960, height: 540)
    let shot: FilmPlayback
    let lesson: Lesson

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(white: 0.07)
            if let wide = lesson.wide { wide(shot).frame(width: Self.size.width, height: 440) } else {
                MiniScreen(shot: shot, lesson: lesson).offset(x: 352, y: 34)
                MiniTablet(shot: shot).offset(y: 96)
            }
            caption.frame(width: Self.size.width - 80, height: 84).offset(x: 40, y: 440)
        }
        .frame(width: Self.size.width, height: Self.size.height).clipped()
        .environment(\.colorScheme, .dark).allowsHitTesting(false)
    }

    private var caption: some View {
        Text(shot.caption.text).font(.system(size: 21, weight: .medium)).foregroundStyle(.white)
            .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            .opacity(Film.ease((shot.time - shot.caption.at) / 0.3)).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The G12 on the desk, small: a button that goes down lights up, and the pen moves as the hand does.
private struct MiniTablet: View {
    let shot: FilmPlayback
    private static let area = CGRect(x: 126, y: 38, width: 196, height: 122.5), body = CGRect(x: 24, y: 0, width: 312, height: 198)

    var body: some View {
        // The connect lesson plugs the cable in. Everywhere else it is there from the start.
        let plug = shot.film.time(of: "plug").map { Film.ease((shot.time - $0) / 0.8) } ?? 1
        ZStack(alignment: .topLeading) {
            Capsule().fill(.gray.opacity(0.6)).frame(width: 40, height: 9).offset(x: -10 - 50 * (1 - plug), y: 26)
            RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.15)).overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.18)))
                .frame(width: Self.body.width, height: Self.body.height).offset(x: Self.body.minX)
            Capsule().fill(plug == 1 ? .blue : Color(white: 0.3)).frame(width: 22, height: 4).shadow(color: plug == 1 ? .blue : .clear, radius: 5).offset(x: 60, y: 7)
            ForEach(0..<12, id: \.self) { s in key(s) }
            Rectangle().fill(.white.opacity(0.04)).overlay(Rectangle().stroke(.white.opacity(0.22))).frame(width: Self.area.width, height: Self.area.height).offset(x: Self.area.minX, y: Self.area.minY)
            if let p = shot.pressed, p.slot < 100 { finger(p) }
            pen
            if let n = shot.note { note(n) }
        }
        .frame(width: 360, height: 300, alignment: .topLeading)
    }

    private func center(_ slot: Int) -> CGPoint { CGPoint(x: 56 + Double(slot % 2) * 40, y: 32 + Double(slot / 2) * 27) }
    private func key(_ s: Int) -> some View {
        let on = shot.pressed?.slot == s, c = center(s)
        return RoundedRectangle(cornerRadius: 4).fill(on ? Color.accentColor : Color(white: 0.28)).frame(width: 35, height: 22).offset(x: c.x - 17.5, y: c.y - 11)
    }

    /// A fingertip. While a button must stay down, a ring fills around it.
    private func finger(_ p: (slot: Int, since: Double, holds: Bool)) -> some View {
        let c = center(p.slot)
        return ZStack {
            Circle().fill(.white.opacity(0.35))
            if p.holds {
                Circle().stroke(.white.opacity(0.25), lineWidth: 4)
                Circle().trim(from: 0, to: min((shot.time - p.since) / 0.3, 1)).stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
            }
        }.frame(width: 32, height: 32).offset(x: c.x - 16, y: c.y - 16)
    }

    private var pen: some View {
        let s = shot.fine ?? Film.screen, a = Self.area
        let p = shot.parked ?? shot.pen
        let x = a.minX + (p.x - s.minX) / s.width * a.width, y = a.minY + (p.y - s.minY) / s.height * a.height
        let lifted = shot.pressure == nil || shot.parked != nil
        return ZStack(alignment: .topLeading) {
            Ellipse().fill(.black.opacity(lifted ? 0.35 : 0.6)).frame(width: lifted ? 12 : 7, height: lifted ? 5 : 4).offset(x: x - (lifted ? 6 : 3.5), y: y - 2)
            if !lifted { Circle().stroke(Color.accentColor, lineWidth: 2).frame(width: 16, height: 16).offset(x: x - 8, y: y - 8) }
            SmallPen(pressed: shot.pressed?.slot).frame(width: 16, height: 128)
                .rotationEffect(.degrees(28), anchor: .bottom).offset(x: x - 8, y: y - 128 - (lifted ? 9 : 0))
        }
    }

    private func note(_ n: (text: String, at: Double, end: Double)) -> some View {
        let down = shot.pressed != nil
        return HStack(spacing: 7) {
            Image(systemName: "hand.point.up.left.fill").foregroundStyle(down ? .white : .white.opacity(0.5))
            Text(n.text).font(.system(size: 14, weight: .semibold)).foregroundStyle(down ? .white : .white.opacity(0.5))
        }
        .padding(.horizontal, 13).padding(.vertical, 7)
        .background(down ? Color.accentColor : Color(white: 0.16), in: Capsule())
        .frame(width: 330).offset(x: 14, y: 216)
        .opacity(Film.ease((shot.time - n.at) / 0.15) * (1 - Film.ease((shot.time - n.end - 1.2) / 0.3)))
    }
}

/// The pen, tip down, with its two buttons.
private struct SmallPen: View {
    let pressed: Int?
    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8).fill(LinearGradient(colors: [Color(white: 0.5), Color(white: 0.34)], startPoint: .leading, endPoint: .trailing))
                VStack(spacing: 3) { button(102); button(101) }.padding(.bottom, 9)
            }
            Path { p in p.move(to: .zero); p.addLine(to: CGPoint(x: 16, y: 0)); p.addLine(to: CGPoint(x: 8, y: 20)); p.closeSubpath() }.fill(Color(white: 0.6)).frame(width: 16, height: 20)
        }
        .shadow(color: .black.opacity(0.5), radius: 4, x: 3, y: 3)
    }
    private func button(_ slot: Int) -> some View {
        let on = pressed == slot
        return Capsule().fill(on ? Color.accentColor : .black.opacity(0.65)).frame(width: on ? 10 : 6, height: 22).shadow(color: on ? .accentColor : .clear, radius: 6)
    }
}

/// The pretend screen, 800 x 500 points.
private struct MiniScreen: View {
    let shot: FilmPlayback, lesson: Lesson
    private static let scale = 0.74

    var body: some View {
        let s = Film.screen
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(red: 0.16, green: 0.24, blue: 0.42), Color(red: 0.32, green: 0.22, blue: 0.42)], startPoint: .topLeading, endPoint: .bottomTrailing)
            lesson.content(shot).frame(width: s.width, height: s.height)
            InkPicture(sheet: shot.sheet, time: shot.time)
            if shot.drawing { drawingFrame }
            if let a = shot.fine { RoundedRectangle(cornerRadius: 6).stroke(Color.accentColor, lineWidth: 3).frame(width: a.width + 6, height: a.height + 6).offset(x: a.minX - 3, y: a.minY - 3) }
            if let l = shot.line { Path { p in p.move(to: l.from); p.addLine(to: l.to) }.stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round)) }
            if let w = shot.wheel, w.isVisible { WheelView(state: WheelState(wheel: w, sheet: shot.wheelSheet)).frame(width: 440, height: 440).offset(x: w.center.x - 220, y: w.center.y - 220) }
            if let above = lesson.above { above(shot) }
            if let tap = shot.lastTap { ripple(tap) }
            cursor
            if let h = shot.hint { hint(h) }
        }
        .frame(width: s.width, height: s.height, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(white: 0.28), lineWidth: 8))
        .scaleEffect(Self.scale, anchor: .topLeading)
        .frame(width: s.width * Self.scale, height: s.height * Self.scale, alignment: .topLeading)
    }

    private var cursor: some View {
        Image(systemName: "cursorarrow").font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
            .shadow(color: .black, radius: 1.5).shadow(color: .black.opacity(0.6), radius: 3).offset(x: shot.pen.x - 5, y: shot.pen.y - 3)
    }
    @ViewBuilder private func ripple(_ tap: (at: CGPoint, time: Double)) -> some View {
        let u = (shot.time - tap.time) / 0.4
        if u < 1 { Circle().stroke(.white.opacity(1 - u), lineWidth: 3).frame(width: 60 * u, height: 60 * u).offset(x: tap.at.x - 30 * u, y: tap.at.y - 30 * u) }
    }
    @ViewBuilder private func hint(_ h: (slot: Int, action: Action, group: String, at: Double)) -> some View {
        let gone = (shot.time - h.at - 1.5) / 0.25
        if gone < 1 {
            HintView(slot: h.slot, action: h.action, group: h.group).scaleEffect(1.25)
                .frame(width: Film.screen.width).offset(y: Film.screen.height - 112).opacity(min(1 - gone, 1))
        }
    }

    /// The same frame and label as on the real clear sheet.
    private var drawingFrame: some View {
        let s = shot.sheet, color = Color(nsColor: InkView.color(s.color))
        return RoundedRectangle(cornerRadius: 12).stroke(color.opacity(0.9), lineWidth: 5).padding(6)
            .overlay(alignment: .bottomTrailing) {
                Text(InkView.label(s)).font(.system(size: 15, weight: .semibold)).foregroundStyle(InkView.isLight(s.color) ? .black : .white)
                    .padding(.horizontal, 12).padding(.vertical, 6).background(color, in: Capsule()).padding(20)
            }
    }
}

/// The strokes, with the colors and line widths of the real sheet.
private struct InkPicture: View {
    let sheet: InkSheet, time: Double
    var body: some View {
        Canvas { c, _ in
            for s in sheet.strokes {
                let color = GraphicsContext.Shading.color(Color(nsColor: InkView.color(s.color)).opacity(sheet.opacity(of: s, time: time)))
                if s.points.count == 1, let p = s.points.first {
                    let r = InkView.lineWidth(s, p.pressure) / 2
                    c.fill(Path(ellipseIn: CGRect(x: p.at.x - r, y: p.at.y - r, width: 2 * r, height: 2 * r)), with: color)
                }
                for (a, b) in zip(s.points, s.points.dropFirst()) where a != b {
                    c.stroke(Path { $0.move(to: a.at); $0.addLine(to: b.at) }, with: color, style: StrokeStyle(lineWidth: InkView.lineWidth(s, (a.pressure + b.pressure) / 2) * 1.3, lineCap: .round))
                }
            }
        }
    }
}
