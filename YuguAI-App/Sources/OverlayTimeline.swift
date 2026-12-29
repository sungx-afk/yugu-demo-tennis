import CoreGraphics
import CryptoKit
import Foundation
import YuguAIKit

struct OverlayTimeline: Codable {
    static let format = 2

    struct Box: Codable { var id: Int; var x: Float; var y: Float; var you: Bool; var side: Int }
    struct Score: Codable, Equatable { var sets: [Int]; var games: [Int]; var points: [String]; var server: Int?; var aNear: Bool }
    struct Tut: Codable {
        var split: Double?
        var callFh: Bool?, callAt: Double?, callEnd: Double?
        var you: [Double]?, opp: [Double]?
        var pathFrom: [Double]?, pathTo: [Double]?
    }
    struct Step: Codable {
        var t: Double
        var H: [Double]?
        var b: [Box]
        var near: [Double]?
        var far: [Double]?
        var sc: Int?
        var tu: Tut?
    }
    struct Cue: Codable { var kind: Int; var at: Double }
    struct Ball: Codable { var t: [Double]; var xy: [Float]; var near: Bool; var b: [[Double]] }

    var format = Self.format
    var engine: String
    var rightHanded: Bool
    var doubles: Bool
    var youSide: Int?
    var steps: [Step] = []
    var scores: [Score] = []
    var cues: [Cue] = []
    var balls: [Ball]?
    enum CodingKeys: String, CodingKey { case format, engine, rightHanded, doubles, youSide, steps, scores, cues, balls }


    final class Recorder {
        private(set) var tl: OverlayTimeline
        private var lastScore: Score?
        init(rightHanded: Bool, doubles: Bool) { tl = OverlayTimeline(engine: OverlayTimeline.engineStamp, rightHanded: rightHanded, doubles: doubles, youSide: doubles ? Library.youSideSetting : -1) }
        static func r(_ v: Double, _ k: Double = 100) -> Double { (v * k).rounded() / k }
        static func sig6(_ v: Double) -> Double { v == 0 || !v.isFinite ? v : Double(String(format: "%.6g", v)) ?? v }
        func setBalls(_ p: [BallPath]) {
            tl.balls = p.map { q in
                Ball(t: q.t.map { Self.r($0, 1000) }, xy: zip(q.x, q.y).flatMap { [Float(Self.r($0.0, 10)), Float(Self.r($0.1, 10))] }, near: q.near,
                     b: q.bounces.map { [Self.r($0.t, 1000), Self.r($0.courtX, 100), Self.r($0.courtY, 100)] })
            }
        }
        func add(_ f: DemoFrame, tutor ts: TutorState?, hints: [Tutor.Hint]) {
            let r = Self.r
            var s = Step(t: r(f.time, 1000), H: f.H?.map(Self.sig6), b: f.boxes.compactMap { b in b.court.map { Box(id: b.id, x: Float(r($0.x, 100)), y: Float(r($0.y, 100)), you: b.isYou, side: b.side) } })
            s.near = f.near.map { [r($0.x, 100), r($0.y, 100)] }; s.far = f.far.map { [r($0.x, 100), r($0.y, 100)] }
            let si = f.scoreInfo
            let sc = Score(sets: si.sets, games: si.games, points: si.points, server: si.server, aNear: si.aNear)
            if sc != lastScore { tl.scores.append(sc); s.sc = tl.scores.count - 1; lastScore = sc }
            if let st = ts {
                s.tu = Tut(split: st.splitAt.map { r($0, 1000) }, callFh: st.call?.fh, callAt: st.call.map { r($0.at, 1000) }, callEnd: st.callEnd.map { r($0, 1000) },
                           you: st.you.map { [r($0.x, 100), r($0.y, 100)] }, opp: st.opp.map { [r($0.x, 100), r($0.y, 100)] },
                           pathFrom: st.path.map { [r($0.from.x, 100), r($0.from.y, 100)] }, pathTo: st.path.map { [r($0.to.x, 100), r($0.to.y, 100)] })
            }
            tl.steps.append(s)
            for h in hints {
                switch h {
                case .split(let at): tl.cues.append(Cue(kind: 0, at: at))
                case .call(let fh, let at, _): tl.cues.append(Cue(kind: fh ? 1 : 2, at: at))
                @unknown default: break
                }
            }
        }
    }


    func index(at t: Double) -> Int? {
        guard let first = steps.first, t >= first.t else { return nil }
        var lo = 0, hi = steps.count - 1
        while lo < hi { let m = (lo + hi + 1) / 2; if steps[m].t <= t { lo = m } else { hi = m - 1 } }
        return lo
    }
    private var scoreSteps: [Int] = []
    mutating func buildIndex() { scoreSteps = steps.indices.filter { steps[$0].sc != nil } }
    func score(at i: Int) -> Score? {
        guard !scoreSteps.isEmpty, scoreSteps[0] <= i else { return nil }
        var lo = 0, hi = scoreSteps.count - 1
        while lo < hi { let m = (lo + hi + 1) / 2; if scoreSteps[m] <= i { lo = m } else { hi = m - 1 } }
        return steps[scoreSteps[lo]].sc.map { scores[$0] }
    }
    func frame(at t: Double, shots: [ShotRecord], rightHanded: Bool, mph: Bool) -> (frame: DemoFrame, tutor: TutorState?, score: Score?, stepTime: Double?) {
        var f = DemoFrame()
        f.time = t; f.shots = shots; f.rightHanded = rightHanded; f.mph = mph
        guard let i = index(at: t) else { return (f, nil, nil, nil) }
        let s = steps[i]
        f.H = s.H
        f.boxes = s.b.map { DemoBox(rect: .zero, side: $0.side, isYou: $0.you, isHitter: false, id: $0.id, court: CGPoint(x: Double($0.x), y: Double($0.y))) }
        f.near = s.near.map { CourtPoint(x: $0[0], y: $0[1]) }; f.far = s.far.map { CourtPoint(x: $0[0], y: $0[1]) }
        var ts: TutorState?
        if let u = s.tu {
            var st = TutorState()
            st.time = t; st.splitAt = u.split; st.callEnd = u.callEnd
            if let fh = u.callFh, let at = u.callAt { st.call = (fh, at) }
            st.you = u.you.map { CourtPoint(x: $0[0], y: $0[1]) }; st.opp = u.opp.map { CourtPoint(x: $0[0], y: $0[1]) }
            if let a = u.pathFrom, let b = u.pathTo { st.path = (CourtPoint(x: a[0], y: a[1]), CourtPoint(x: b[0], y: b[1])) }
            ts = st
        }
        return (f, ts, score(at: i), s.t)
    }

    func sides(at i: Int) -> (near: [Int], far: [Int]) {
        var cnt: [Int: (n: Int, f: Int)] = [:]
        for k in max(0, i - 150)...i { for b in steps[k].b { var c = cnt[b.id] ?? (0, 0); if b.side == 0 { c.n += 1 } else { c.f += 1 }; cnt[b.id] = c } }
        let seen = cnt.filter { $0.value.n + $0.value.f >= 10 }
        return (seen.filter { $0.value.n >= $0.value.f }.keys.sorted(), seen.filter { $0.value.n < $0.value.f }.keys.sorted())
    }
    static func cardName(_ ids: [Int], players: [PlayerInfo]) -> String? {
        guard !ids.isEmpty else { return nil }
        func name(_ id: Int) -> String { players.first { $0.id == id }?.name ?? "P\(id + 1)" }
        let custom = ids.contains { id in players.first(where: { $0.id == id }).map { !$0.name.hasPrefix("球员 ") } ?? false }
        if ids.count == 1 { return String(name(ids[0]).prefix(4)) }
        return ids.prefix(2).map { custom ? String(name($0).prefix(2)) : "P\($0 + 1)" }.joined(separator: "/")
    }


    static let engineStamp: String = {
        var h = SHA256()
        if let exe = Bundle(for: Engine.self).executableURL, let d = try? Data(contentsOf: exe, options: .alwaysMapped) {
            if let code = codeSections(d) { code.forEach { h.update(data: d[$0]) } } else { h.update(data: d) }
        }
        let fm = FileManager.default
        for dir in [EnginePaths.models, EnginePaths.tutor] {
            for n in ((try? fm.subpathsOfDirectory(atPath: dir)) ?? []).sorted() {
                let size = (try? fm.attributesOfItem(atPath: dir + "/" + n)[.size] as? Int) ?? 0
                h.update(data: Data("\(n):\(size);".utf8))
            }
        }
        return h.finalize().prefix(12).map { String(format: "%02x", $0) }.joined()
    }()

    static func codeSections(_ d: Data) -> [Range<Int>]? {
        func u32(_ o: Int) -> Int { d.count >= o + 4 ? Int(d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt32.self) }) : 0 }
        func u64(_ o: Int) -> Int { d.count >= o + 8 ? Int(d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt64.self) }) : 0 }
        guard u32(0) == 0xfeedfacf else { return nil }
        var o = 32, out: [Range<Int>] = []
        for _ in 0..<u32(16) {
            let cmd = u32(o), size = u32(o + 4)
            guard size > 0, o + size <= d.count else { return nil }
            if cmd == 0x19, d[(o + 8)..<(o + 24)].prefix(while: { $0 != 0 }).elementsEqual("__TEXT".utf8) {
                for k in 0..<u32(o + 64) {
                    let s = o + 72 + k * 80, sz = u64(s + 40), off = u32(s + 48)
                    if off > 0, off + sz <= d.count { out.append(off..<(off + sz)) }
                }
            }
            o += size
        }
        return out.isEmpty ? nil : out
    }

    static func fileName(_ id: UUID) -> String { "\(id.uuidString)_overlay.json" }

    static func meta(rightHanded: Bool, doubles: Bool) -> String { "\(format)|\(engineStamp)|\(rightHanded ? "R" : "L")|\(doubles ? "D\(Library.youSideSetting)" : "S")" }
    var meta: String { "\(format)|\(engine)|\(rightHanded ? "R" : "L")|\(doubles ? "D\(youSide ?? -1)" : "S")" }
    static func status(_ v: VideoItem, rightHanded: Bool) -> Bool? {
        guard v.analyzed, v.overlayFile != nil, let m = v.overlayMeta else { return nil }
        let a = m.split(separator: "|", omittingEmptySubsequences: false), b = meta(rightHanded: rightHanded, doubles: v.doubles).split(separator: "|", omittingEmptySubsequences: false)
        guard a.count == 4, b.count == 4 else { return false }
        return a[0] == b[0] && a[2] == b[2] && a[3] == b[3]
    }

    func write(_ id: UUID) -> String? {
        let n = Self.fileName(id)
        guard let d = try? JSONEncoder().encode(self), let z = try? (d as NSData).compressed(using: .lzfse) as Data,
              (try? z.write(to: Library.url(n))) != nil else { return nil }
        return n
    }

    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var cache: (key: String, tl: OverlayTimeline)?
    static func read(_ name: String) -> OverlayTimeline? {
        let u = Library.url(name)
        let mod = (try? FileManager.default.attributesOfItem(atPath: u.path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let key = "\(name)|\(mod)"
        cacheLock.lock(); let hit = cache?.key == key ? cache?.tl : nil; cacheLock.unlock()
        if let hit { return hit }
        guard let raw = try? Data(contentsOf: u) else { return nil }
        let d = raw.first == UInt8(ascii: "{") ? raw : ((try? (raw as NSData).decompressed(using: .lzfse) as Data) ?? raw)
        guard var tl = try? JSONDecoder().decode(OverlayTimeline.self, from: d) else { return nil }
        tl.buildIndex()
        cacheLock.lock(); cache = (key, tl); cacheLock.unlock()
        return tl
    }
    static func load(_ v: VideoItem, rightHanded: Bool) -> OverlayTimeline? {
        guard v.analyzed, let n = v.overlayFile, let tl = read(n) else { return nil }
        guard tl.format == format, tl.rightHanded == rightHanded, tl.doubles == v.doubles, !v.doubles || (tl.youSide ?? -1) == Library.youSideSetting, !tl.steps.isEmpty else { return nil }
        return tl
    }
}
