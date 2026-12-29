import CoreGraphics
import CoreText
import Foundation
import YuguAIKit

struct OverlayLayers: OptionSet, Codable, Hashable {
    let rawValue: Int
    static let court = OverlayLayers(rawValue: 1)
    static let courtLines = OverlayLayers(rawValue: 2)
    static let dots = OverlayLayers(rawValue: 4)
    static let path = OverlayLayers(rawValue: 8)
    static let cue = OverlayLayers(rawValue: 16)
    static let score = OverlayLayers(rawValue: 32)
    static let speed = OverlayLayers(rawValue: 64)
    static let rally = OverlayLayers(rawValue: 128)
    static let shots = OverlayLayers(rawValue: 256)
    static let call = OverlayLayers(rawValue: 512)
    static let players = OverlayLayers(rawValue: 1024)
    static let trail = OverlayLayers(rawValue: 2048)
}

enum Draw {
    static let ball = LockedUI.ball, playerA = LockedUI.playerA, playerB = LockedUI.playerB, white = LockedUI.white
    static let catName = ["feed": "喂球", "serve": "发球", "overhead": "高压", "volley": "截击", "dropshot": "放小球", "forehand": "正手", "backhand": "反手"]
    static func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor { LockedUI.c(hex, a) }
    static func font(_ name: String, _ size: CGFloat) -> CTFont { LockedUI.font(name, size) }
    @discardableResult
    static func text(_ cg: CGContext, _ s: String, _ x: CGFloat, _ y: CGFloat, _ f: CTFont, _ color: CGColor, align: Int = 0) -> CGFloat { LockedUI.text(cg, s, x, y, f, color, align: align) }
    @discardableResult
    static func text(_ cg: CGContext, _ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: CGColor, align: Int = 0) -> CGFloat { LockedUI.text(cg, s, x, y, font("PingFangSC-Semibold", size), color, align: align) }
    static func width(_ s: String, _ f: CTFont) -> CGFloat { LockedUI.width(s, f) }
    static func rr(_ cg: CGContext, _ r: CGRect, _ rad: CGFloat, _ fill: CGColor) { LockedUI.rr(cg, r, rad, fill) }
    static func dot(_ cg: CGContext, _ p: CGPoint, _ r: CGFloat, _ col: CGColor) {
        cg.setFillColor(col); cg.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        cg.setStrokeColor(white); cg.setLineWidth(2); cg.strokeEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
    }
}

final class AppOverlay {
    var doubles = false
    var stepTime: Double?
    var imageMap: CGAffineTransform = .identity
    func ip(_ f: DemoFrame, _ x: Double, _ y: Double) -> CGPoint? { f.overlayPoint(courtX: x, courtY: y).map { $0.applying(imageMap) } }
    static func imageMap(video: CGSize, area: CGRect, box: CGRect) -> CGAffineTransform {
        guard video.width > 0, video.height > 0, area.width > 0, box.width > 0, box.height > 0 else { return .identity }
        let k = min(area.width / video.width, area.height / video.height), w = video.width * k, h = video.height * k
        let vx = area.midX - w / 2, vy = area.midY - h / 2
        let sx = 1280 / box.width, sy = 720 / box.height
        return CGAffineTransform(translationX: (vx - box.minX) * sx, y: (vy - box.minY) * sy).scaledBy(x: w * sx / 1280, y: h * sy / 720)
    }
    var scoreNames: [String]?
    var score: OverlayTimeline.Score?
    private let tracker = RadarTracker()
    var balls: [OverlayTimeline.Ball] = []
    static func spline(_ p: [CGPoint], _ n: Int) -> [CGPoint] {
        guard p.count > 2 else { return p }
        var o: [CGPoint] = []
        for i in 0..<(p.count - 1) {
            let p0 = p[max(i - 1, 0)], p1 = p[i], p2 = p[i + 1], p3 = p[min(i + 2, p.count - 1)]
            for k in 0..<n {
                let u = CGFloat(k) / CGFloat(n), u2 = u * u, u3 = u2 * u
                o.append(CGPoint(x: 0.5 * (2 * p1.x + (p2.x - p0.x) * u + (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * u2 + (3 * p1.x - p0.x - 3 * p2.x + p3.x) * u3),
                                 y: 0.5 * (2 * p1.y + (p2.y - p0.y) * u + (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * u2 + (3 * p1.y - p0.y - 3 * p2.y + p3.y) * u3)))
            }
        }
        o.append(p[p.count - 1])
        return o
    }
    func trail(_ cg: CGContext, _ f: DemoFrame, _ t: Double) {
        let marks = balls.flatMap { $0.b }.filter { $0[0] <= t && t - $0[0] < 8 }.sorted { $0[0] < $1[0] }.suffix(5)
        for m in marks {
            let poly = (0..<32).compactMap { k -> CGPoint? in
                let a = Double(k) / 32 * 2 * Double.pi
                return ip(f, m[1] + 0.5 * cos(a), m[2] + 0.5 * sin(a))
            }
            guard poly.count == 32 else { continue }
            cg.addLines(between: poly); cg.closePath()
            cg.setFillColor(Draw.c(0xE4FF3A, 0.9)); cg.fillPath()
        }
        for b in balls {
            guard let t0 = b.t.first, let t1 = b.t.last, t >= t0, t - t1 < 0.25 else { continue }
            var pts: [CGPoint] = []
            for (i, ti) in b.t.enumerated() where ti <= t && t - ti <= 0.6 && 2 * i + 1 < b.xy.count {
                pts.append(CGPoint(x: Double(b.xy[2 * i]), y: Double(b.xy[2 * i + 1])).applying(imageMap))
            }
            if let j = b.t.firstIndex(where: { $0 > t }), j > 0, 2 * j + 1 < b.xy.count {
                let u = (t - b.t[j - 1]) / (b.t[j] - b.t[j - 1])
                let x = Double(b.xy[2 * j - 2]) + (Double(b.xy[2 * j]) - Double(b.xy[2 * j - 2])) * u
                let y = Double(b.xy[2 * j - 1]) + (Double(b.xy[2 * j + 1]) - Double(b.xy[2 * j - 1])) * u
                if u > 0.001 { pts.append(CGPoint(x: x, y: y).applying(imageMap)) }
            }
            guard pts.count >= 2 else { continue }
            let sm = Self.spline(pts, 6)
            let c: UInt32 = b.near ? 0xD8F23A : 0xFF8A2A
            cg.saveGState()
            cg.setLineCap(.round)
            for i in 1..<sm.count {
                let k = CGFloat(i) / CGFloat(sm.count - 1)
                cg.setStrokeColor(Draw.c(c, 0.05 + 0.9 * k)); cg.setLineWidth(1.5 + 9 * k)
                cg.move(to: sm[i - 1]); cg.addLine(to: sm[i]); cg.strokePath()
            }
            let h = sm[sm.count - 1]
            cg.setShadow(offset: .zero, blur: 14, color: Draw.c(c))
            cg.setFillColor(Draw.c(0xFFFFF0)); cg.fillEllipse(in: CGRect(x: h.x - 6, y: h.y - 6, width: 12, height: 12))
            cg.restoreGState()
        }
    }
    private var shown: [Int: (p: CGPoint, t: Double)] = [:], recent: [Int: [CGPoint]] = [:], lastRaw: [Int: CGPoint] = [:]
    func smooth(_ key: Int, _ target: CGPoint, _ t: Double) -> CGPoint {
        if let s = shown[key], t >= s.t, t - s.t < 0.5, hypot(target.x - s.p.x, target.y - s.p.y) < 4 {
            if lastRaw[key] != target { recent[key, default: []].append(target); if recent[key]!.count > 7 { recent[key]!.removeFirst() }; lastRaw[key] = target }
            let r = recent[key] ?? [target]
            let mx = r.map(\.x).sorted()[r.count / 2], my = r.map(\.y).sorted()[r.count / 2]
            let a = CGFloat(1 - exp(-(t - s.t) / 0.25))
            let p = CGPoint(x: s.p.x + (mx - s.p.x) * a, y: s.p.y + (my - s.p.y) * a)
            shown[key] = (p, t); return p
        }
        shown[key] = (target, t); recent[key] = [target]; lastRaw[key] = target
        return target
    }
    static let idCols = [Draw.c(0x34C759), Draw.c(0x0A84FF), Draw.c(0xFF9F0A), Draw.c(0xE040FB)]
    func draw(_ cg: CGContext, _ L: OverlayLayers, _ f: DemoFrame, tutor ts0: TutorState?) {
        let t = f.time
        var ts = ts0
        ts?.time = t
        let cols = [Draw.playerA, Draw.playerB]
        let si = f.scoreInfo
        let sc = score ?? OverlayTimeline.Score(sets: si.sets, games: si.games, points: si.points, server: si.server, aNear: si.aNear)
        func pid(_ near: Bool) -> Int { near == sc.aNear ? 0 : 1 }
        if L.contains(.courtLines), f.H != nil { courtLines(cg, f) }
        if L.contains(.trail), !balls.isEmpty { trail(cg, f, t) }
        if L.contains(.dots) {
            let Z = f.shots.compactMap { s -> (t: Double, p: [Double], near: Bool)? in guard let d = s.dot, let bt = s.bounceTime else { return nil }; return (bt + 0.35, d, s.nearHitter) }
            if let c = Z.last(where: { $0.t <= t }), t - c.t < 2.5, let p = ip(f, c.p[0], c.p[1]) {
                let a = min(1.0, (2.5 - (t - c.t)) / 0.4), age = t - c.t, rr = 10 + 40 * min(1, age / 0.6)
                if age < 0.6 { cg.setStrokeColor(Draw.ball.copy(alpha: CGFloat(1 - age / 0.6))!); cg.setLineWidth(4); cg.strokeEllipse(in: CGRect(x: p.x - rr, y: p.y - rr * 0.45, width: 2 * rr, height: 0.9 * rr)) }
                let e = CGRect(x: p.x - 11, y: p.y - 6, width: 22, height: 12)
                cg.setFillColor(Draw.ball.copy(alpha: CGFloat(a))!); cg.fillEllipse(in: e)
                cg.setStrokeColor(Draw.c(0xFFFFFF, CGFloat(a))); cg.setLineWidth(2); cg.strokeEllipse(in: e)
            }
        }
        if L.contains(.score) { LockedUI.scoreCard(cg, names: scoreNames ?? ["选手 A", "选手 B"], sets: sc.sets, games: sc.games, points: sc.points, server: sc.server) }
        var tagY: CGFloat = L.contains(.score) ? 112 : 30
        if L.contains(.rally) || L.contains(.shots) {
            let curR = f.shots.filter { $0.time - 0.3 <= t }.map { $0.rally }.max()
            if let r = curR, let last = f.shots.last(where: { $0.rally == r }), t - max(last.time, last.bounceTime ?? 0) < 4 {
                let n = f.shots.filter { $0.rally == r && $0.time - 0.3 <= t }.count
                var parts: [String] = []
                if L.contains(.rally) { parts.append("第 \(r) 回合") }
                if L.contains(.shots) { parts.append("\(n) 拍") }
                let s = parts.joined(separator: " · ")
                let w = Draw.width(s, Draw.font("PingFangSC-Semibold", 24))
                Draw.rr(cg, CGRect(x: 40, y: tagY, width: w + 36, height: 46), 16, Draw.c(0x14161C, 0.74))
                Draw.text(cg, s, 58, tagY + 32, 24, Draw.white)
                tagY += 56
            }
        }
        if L.contains(.court) {
            let rd = LockedUI.radar(cg)
            if L.contains(.dots) {
                let curR = f.shots.filter { $0.time - 0.3 <= t }.map { $0.rally }.max()
                let landed = f.shots.filter { $0.rally == curR && $0.dot != nil && ($0.bounceTime ?? 1e9) + 0.35 <= t }
                for (j, s) in landed.suffix(8).enumerated() {
                    let last = j == min(8, landed.count) - 1, p = rd.p(s.dot![0], s.dot![1]), r: CGFloat = last ? 6 : 4
                    cg.setFillColor(last ? Draw.ball : cols[pid(s.nearHitter)].copy(alpha: 0.75)!)
                    cg.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                }
            }
            if !doubles, L.contains(.path), let st = ts, let c = st.call, let y0 = st.you, t - c.at >= 0, t < (st.callEnd ?? c.at + 1.8) {
                let yp = smooth(10, CGPoint(x: y0.x, y: y0.y), t)
                let side: CGFloat = (c.fh == f.rightHanded) ? 1 : -1
                let you = rd.p(yp.x, min(11.0, max(-1, yp.y)))
                if let pth = st.path, let o0 = st.opp {
                    let o = smooth(11, CGPoint(x: o0.x, y: o0.y), t)
                    let op = rd.p(o.x, min(24.77, max(12.8, o.y))), b = rd.p(pth.to.x, 0.6)
                    cg.setStrokeColor(Draw.ball); cg.setLineWidth(3); cg.setLineDash(phase: 0, lengths: [9, 9])
                    cg.move(to: op); cg.addLine(to: CGPoint(x: b.x, y: you.y)); cg.strokePath(); cg.setLineDash(phase: 0, lengths: [])
                }
                cg.setFillColor(Draw.ball.copy(alpha: 0.28)!)
                cg.move(to: you); cg.addArc(center: you, radius: 30, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: side < 0); cg.closePath(); cg.fillPath()
            }
            if doubles {
                if let st = stepTime { tracker.step(st, f.boxes.compactMap { b in b.court.map { (b.id, Double($0.x), Double($0.y), b.side) } }) }
                if L.contains(.players) {
                    let fnt = Draw.font("PingFangSC-Semibold", 15)
                    let you = Set(f.boxes.filter { $0.isYou }.map(\.id))
                    for d in tracker.dots(at: t) where d.label >= 0 && d.label < 4 {
                        let q = rd.p(Double(d.p.x), min(24.77, max(-1, Double(d.p.y))))
                        cg.setAlpha(d.alpha)
                        LockedUI.playerDot(cg, q, Self.idCols[d.label])
                        Draw.text(cg, you.contains(d.label) ? "你" : "P\(d.label + 1)", q.x - 14, q.y + 6, fnt, Draw.c(0xFFFFFF, 0.9), align: 2)
                        cg.setAlpha(1)
                    }
                }
            } else if L.contains(.players), L.contains(.path), let st = ts {
                let fnt = Draw.font("PingFangSC-Semibold", 15)
                if let o0 = st.opp {
                    let o = smooth(11, CGPoint(x: o0.x, y: o0.y), t)
                    let op = rd.p(o.x, min(24.77, max(12.8, o.y)))
                    LockedUI.playerDot(cg, op, Draw.playerB)
                    Draw.text(cg, "对手", op.x - 14, op.y + 6, fnt, Draw.c(0xFFFFFF, 0.86), align: 2)
                }
                if let y0 = st.you {
                    let yp = smooth(10, CGPoint(x: y0.x, y: y0.y), t)
                    let you = rd.p(yp.x, min(11.0, max(-1, yp.y)))
                    LockedUI.playerDot(cg, you, Draw.playerA)
                    Draw.text(cg, "你", you.x - 14, you.y + 6, fnt, Draw.c(0xFFFFFF, 0.94), align: 2)
                }
            } else if L.contains(.players), !L.contains(.path) {
                for (pp, near) in [(f.near, true), (f.far, false)] { if let q = pp { Draw.dot(cg, rd.p(q.x, min(24.77, max(-1, q.y))), 7, cols[pid(near)]) } }
            }
            if L.contains(.speed), let s = f.shots.last(where: { $0.speed != nil && ($0.bounceTime ?? $0.time) + 0.35 <= t }), t - ((s.bounceTime ?? s.time) + 0.35) < 3.5, let v = s.speed {
                Self.speedBox(cg, at: CGPoint(x: 1256 - Self.speedBoxSize.width, y: 666 - Self.speedBoxSize.height), speed: v, bounceIn: s.bounceIn, unit: f.mph ? "mph" : "km/h")
            }
        } else if L.contains(.speed), let s = f.shots.last(where: { $0.speed != nil && ($0.bounceTime ?? $0.time) + 0.35 <= t }), t - ((s.bounceTime ?? s.time) + 0.35) < 3.5, let v = s.speed {
            Self.speedBox(cg, at: CGPoint(x: 1256 - Self.speedBoxSize.width, y: 666 - Self.speedBoxSize.height), speed: v, bounceIn: s.bounceIn, unit: f.mph ? "mph" : "km/h")
        }
        if let st = ts {
            if L.contains(.call), let c = st.call, t - c.at >= 0, t < (st.callEnd ?? c.at + 1.8) {
                LockedUI.cue(cg, word: "侧", sub: c.fh ? "侧身 · 球到正手" : "侧身 · 球到反手", side: c.fh == f.rightHanded ? 1 : -1, age: t - c.at)
            } else if L.contains(.cue), let s = st.splitAt, t - s >= 0, t - s < 0.8 {
                LockedUI.cue(cg, word: "垫", sub: "对手要击球了", side: 0, age: t - s)
            }
        }
        LockedUI.chrome(cg)
    }

    func courtLines(_ cg: CGContext, _ f: DemoFrame) {
        let segs: [((Double, Double), (Double, Double))] = [((-5.485, 0), (-5.485, 23.77)), ((5.485, 0), (5.485, 23.77)), ((-4.115, 0), (-4.115, 23.77)), ((4.115, 0), (4.115, 23.77)),
                    ((-5.485, 0), (5.485, 0)), ((-5.485, 23.77), (5.485, 23.77)), ((-4.115, 5.485), (4.115, 5.485)), ((-4.115, 18.285), (4.115, 18.285)), ((0, 5.485), (0, 18.285)), ((-6.4, 11.885), (6.4, 11.885))]
        cg.setStrokeColor(Draw.c(0xFFFFFF, 0.55)); cg.setLineWidth(2)
        for (a, b) in segs { if let p = ip(f, a.0, a.1), let q = ip(f, b.0, b.1) { cg.move(to: p); cg.addLine(to: q) } }
        cg.strokePath()
    }

    static let speedNum = Draw.font("DINAlternate-Bold", 80), speedUnit = Draw.font("DINAlternate-Bold", 21), speedTag = Draw.font("PingFangSC-Semibold", 17)
    static let speedNumW = Draw.width("188", speedNum)
    static let speedBoxSize = CGSize(width: (speedNumW + 104).rounded(), height: 92)
    static func speedBox(_ cg: CGContext, at o: CGPoint, speed v: Int, bounceIn: Bool?, unit: String) {
        let bx = CGRect(origin: o, size: speedBoxSize)
        Draw.rr(cg, bx, 10, Draw.c(0x262826, 0.88))
        let col = bx.minX + 10 + speedNumW + 14
        LockedUI.text(cg, "\(v)", col - 12, bx.minY + 76, speedNum, Draw.c(0xEEEEE8), align: 2, italic: true)
        if let b = bounceIn {
            let s = b ? "界内" : "出界", w = Draw.width(s, speedTag) + 16
            Draw.rr(cg, CGRect(x: col, y: bx.minY + 17, width: w, height: 26), 6, b ? Draw.c(0x7CC448) : Draw.c(0xE2483C))
            LockedUI.text(cg, s, col + 8, bx.minY + 36, speedTag, Draw.c(0x161E10))
        }
        LockedUI.text(cg, unit, col, bx.minY + 72, speedUnit, Draw.c(0xE1E1DC), italic: true)
    }
}
