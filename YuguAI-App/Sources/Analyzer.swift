import AVFoundation
import CoreImage
import UIKit
import YuguAIKit

@MainActor final class Analyzer: ObservableObject {
    static var running: [UUID: Analyzer] = [:]
    static func job(_ id: UUID) -> Analyzer {
        if let j = running[id] { return j }
        let j = Analyzer(); running[id] = j; return j
    }
    static func start(_ id: UUID, lib: Library) {
        guard var v = lib.item(id), !v.file.isEmpty else { return }
        guard MadeJob.sceneActive else {
            let j = job(id)
            guard !j.active else { return }
            j.isPaused = true; j.status = "已暂停"
            if !paused.contains(id) { paused.append(id) }
            if v.pendingAnalysis != true { v.pendingAnalysis = true; lib.upsert(v) }
            return
        }
        job(id).run(v, lib: lib)
    }
    static func restart(_ id: UUID, lib: Library) {
        let j = job(id)
        if j.active { j.abort() }
        paused.removeAll { $0 == id }
        start(id, lib: lib)
    }
    static func discard(_ id: UUID) {
        running[id]?.abort()
        paused.removeAll { $0 == id }
        running[id] = nil
    }
    static var paused: [UUID] = []
    static func pauseAll() {
        for (id, j) in running where j.active && !j.finishing {
            j.clearMark(id)
            j.abort()
            j.isPaused = true
            j.status = "已暂停"
            if !paused.contains(id) { paused.append(id) }
        }
    }
    static func resumePaused(lib: Library) {
        let p = paused; paused = []
        for id in p { start(id, lib: lib) }
    }
    static func resumePending(lib: Library) {
        for v in lib.items where v.pendingAnalysis == true && !v.file.isEmpty && running[v.id]?.active != true {
            var x = v
            if v.runMark != nil { x.analysisTries = (v.analysisTries ?? 0) + 1; x.runMark = nil } else { x.analysisTries = nil }
            if (x.analysisTries ?? 0) >= 2 {
                x.pendingAnalysis = nil; x.analysisTries = nil; lib.upsert(x)
                job(v.id).failed = "上次没有分析完"
            } else {
                lib.upsert(x)
                start(v.id, lib: lib)
            }
        }
    }

    @Published var progress = 0.0
    @Published var status = "排队中…"
    @Published var active = false
    @Published var isPaused = false
    @Published var failed: String?
    private var task: Task<Void, Never>?
    private var runID = 0
    private(set) var finishing = false

    private var mark: String?
    func clearMark(_ id: UUID) {
        guard let m = mark, let lib = Library.shared, var v = lib.item(id), v.runMark == m else { mark = nil; return }
        v.runMark = nil; lib.upsert(v); mark = nil
    }
    func abort() {
        runID += 1
        task?.cancel()
        active = false
        finishing = false
    }

    func run(_ item: VideoItem, lib: Library) {
        guard !active else { return }
        runID += 1
        let me = runID
        active = true; isPaused = false; finishing = false; failed = nil; progress = 0; status = "排队中…"
        let id = item.id, rh = lib.rightHanded, mph = lib.mph
        Analyzer.paused.removeAll { $0 == id }
        if var v = lib.item(id), v.pendingAnalysis != true { v.pendingAnalysis = true; lib.upsert(v) }
        task = Task {
            do { try await HeavyGate.shared.acquire() } catch {
                if me == runID { active = false; failed = "已取消" }
                return
            }
            if me != runID || Task.isCancelled { await HeavyGate.shared.release(); return }
            Awake.hold()
            defer { Awake.release() }
            let token = UUID().uuidString
            mark = token
            if var m = lib.item(id) { m.runMark = token; lib.upsert(m) }
            do {
                var v = lib.item(id) ?? item
                let pre = v.needsPrep == true ? 0.1 : 0.0
                if v.needsPrep == true {
                    let url = Library.url(v.file)
                    status = "正在检查画面方向…"
                    await uprightCopy(url) { p in if me == self.runID { self.progress = 0.04 * p; self.status = "正在把画面转正…" } }
                    try Task.checkCancellation()
                    if me == runID { progress = 0.04; status = "正在检查画面黑边…" }
                    await cropBars(url) { p in if me == self.runID { self.progress = 0.04 + 0.06 * p; self.status = "正在裁掉画面黑边…" } }
                    try Task.checkCancellation()
                    guard me == runID else { throw CancellationError() }
                    if let d = try? await AVURLAsset(url: url).load(.duration) { v.duration = CMTimeGetSeconds(d) }
                    v.needsPrep = nil
                    if var cur = lib.item(id) { cur.needsPrep = nil; cur.duration = v.duration; lib.upsert(cur) }
                }
                if (v.playMode ?? 0) == 0 {
                    status = "AI 正在判断单打还是双打…"
                    let share = try await Self.doublesShare(Library.url(v.file)) { p in Task { @MainActor in if me == self.runID { self.progress = pre + 0.1 * p } } }
                    v.doublesShare = share
                    v.doubles = share >= 0.3
                } else { v.doubles = v.playMode == 2 }
                let base = pre + ((v.playMode ?? 0) == 0 ? 0.1 : 0.0)
                let out0 = try await Self.analyze(v, rightHanded: rh, mph: mph) { p, s in
                    Task { @MainActor in if me == self.runID { self.progress = base + (1 - base) * p; self.status = s } }
                }
                guard me == runID else { throw CancellationError() }
                finishing = true
                mark = nil
                var out = out0
                if let cur = lib.item(id) {
                    if cur.manualTitle == true { out.title = cur.title; out.manualTitle = true }
                    for f in ([cur.reelFile, cur.coachFile] + (cur.coachFiles ?? [:]).values.map { Optional($0) }).compactMap({ $0 }) { try? FileManager.default.removeItem(at: Library.url(f)) }
                    out.playMode = cur.playMode
                    if out.players.isEmpty, !cur.shots.isEmpty { out.shots = cur.shots; out.shotPlayer = cur.shotPlayer; out.checks = cur.checks; out.title = cur.title }
                }
                out.reelFile = nil; out.coachFile = nil; out.coachFiles = nil; out.shotsChecked = nil; out.pendingAnalysis = nil; out.analysisTries = nil; out.runMark = nil
                if let cur = lib.item(id) { lib.releaseRoster(cur); lib.carryRoster(from: cur, to: &out) }
                lib.assignRoster(&out)
                await HeavyGate.shared.release()
                guard me == runID else { return }
                MadeJob.discard(id)
                if lib.item(id) != nil {
                    lib.upsert(out)
                    if !out.players.isEmpty { MadeJob.autoStart(id, lib: lib) }
                }
                progress = 1; status = "完成"; active = false; finishing = false
            } catch {
                if var m = lib.item(id), m.runMark == token { m.runMark = nil; lib.upsert(m) }
                if mark == token { mark = nil }
                await HeavyGate.shared.release()
                guard me == runID else { return }
                active = false
                failed = Task.isCancelled ? "已取消" : error.localizedDescription
                if var v = lib.item(id) { v.pendingAnalysis = nil; v.analysisTries = nil; lib.upsert(v) }
            }
        }
    }
    func cancel() { abort() }

    nonisolated static func doublesShare(_ url: URL, seconds: Double = 30, report: @escaping (Double) -> Void = { _ in }) async throws -> Double {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { return 0 }
        let fps = Double(try await track.load(.nominalFrameRate))
        let duration = CMTimeGetSeconds(try await asset.load(.duration))
        let engine = try await Engine(modelsDir: EnginePaths.models)
        engine.singles = false
        var windows: [(Double, Double)] = []
        let lo = duration > 20 ? duration * 0.15 : 0
        let hi = duration > 20 ? duration * 0.9 : duration
        if hi - lo <= seconds { windows = [(lo, hi)] } else {
            let n = 6, len = seconds / Double(n)
            for k in 0..<n { let c = lo + (hi - lo) * (Double(k) + 0.5) / Double(n); windows.append((c - len / 2, c + len / 2)) }
        }
        let total = windows.reduce(0) { $0 + $1.1 - $1.0 }
        let stride = Engine.stride(fps: fps)
        var i = 0, samples = 0, four = 0, done = 0.0
        for (w0, w1) in windows {
            try Task.checkCancellation()
            let reader = try AVAssetReader(asset: asset)
            reader.timeRange = CMTimeRange(start: CMTime(seconds: w0, preferredTimescale: 600), end: CMTime(seconds: w1, preferredTimescale: 600))
            let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
            out.alwaysCopiesSampleData = false
            reader.add(out); reader.startReading()
            while !Task.isCancelled, let sb = out.copyNextSampleBuffer(), let pb = CMSampleBufferGetImageBuffer(sb) {
                defer { i += 1 }
                let t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb))
                if t < w0 - 0.05 { continue }
                engine.addFrame(copyPixelBuffer(pb), time: t)
                if i % 30 == 0 { report(min(1, (done + t - w0) / max(total, 0.001))) }
                guard i % stride == 0, let o = try? await engine.push(native: pb, index: i, time: t), let bx = o.boxes, !bx.isEmpty else { continue }
                guard engine.courtPoint(normalized: CGPoint(x: 0.5, y: 0.9)) != nil else { continue }
                samples += 1
                if Engine.nearPair(bx, { engine.courtPoint(normalized: $0) }) { four += 1 }
            }
            reader.cancelReading()
            done += w1 - w0
        }
        try Task.checkCancellation()
        return samples == 0 ? 0 : Double(four) / Double(samples)
    }

    struct Fail: LocalizedError { let errorDescription: String? }

    nonisolated static func analyze(_ item0: VideoItem, rightHanded: Bool, mph: Bool, report: @escaping (Double, String) -> Void) async throws -> VideoItem {
        var item = item0
        let url = Library.url(item.file)
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Fail(errorDescription: "视频里没有画面") }
        let fps = Double(try await track.load(.nominalFrameRate))
        let size = try await track.load(.naturalSize)
        let duration = CMTimeGetSeconds(try await asset.load(.duration))
        item.duration = duration
        report(0, "加载模型…")
        let engine = try await Engine(modelsDir: EnginePaths.models)
        engine.ballSync = true
        engine.keepBallPaths = true
        let np = item.doubles ? 4 : 2
        let tutor = TutorModels(path: EnginePaths.tutor + "/tutor.json").map { Tutor(models: $0, lefty: !rightHanded) }
        let processor = Processor(engine: engine, rightHanded: rightHanded, mph: mph, fps: fps, size: size, tutor: tutor, doubles: item.doubles, demoID: np == 4 ? "ids" : "distance")
        if let lr = try? AVAssetReader(asset: asset) {
            let lo = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
            lr.add(lo); lr.startReading()
            var lf: [CVPixelBuffer] = [], k = 0
            while lf.count < 6, let sb = lo.copyNextSampleBuffer(), let raw = CMSampleBufferGetImageBuffer(sb) {
                if k % 10 == 0 { lf.append(copyPixelBuffer(raw)) }
                k += 1
            }
            lr.cancelReading()
            await engine.lockCourt(frames: lf, time: 0)
        }
        let overlay = OverlayTimeline.Recorder(rightHanded: rightHanded, doubles: item.doubles)
        let reader = try AVAssetReader(asset: asset)
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        out.alwaysCopiesSampleData = false
        reader.add(out); reader.startReading()
        let stride = Engine.stride(fps: fps)
        var i = 0
        var lastLive = 0.0, isIdle = false, idleSteps = 0
        let idleSkip = true
        let poseOn = engine.wantPose
        var hitLog: [(t: Double, id: Int)] = []
        var last: [Int: (x: Double, y: Double, t: Double)] = [:]
        var smooth: [Int: (x: Double, y: Double)] = [:]
        var dist: [Int: Double] = [:]
        var seen: [Int: Int] = [:]
        var bestCrop: [Int: (q: Double, img: CGImage)] = [:]
        var seenHitter = Set<Double>()
        var hitCrops: [(t: Double, img: CGImage)] = []
        var distSec: [Int: [Int: Double]] = [:]
        var halfVotes: [Int: (near: Int, far: Int)] = [:]
        let reelTrack = ReelTrack()
        if !item.doubles { await processor.enableReplay() }
        report(0, "AI 正在看球、认人、数每一拍…")
        while !Task.isCancelled, let sb = out.copyNextSampleBuffer(), let pb = CMSampleBufferGetImageBuffer(sb) {
            defer { i += 1 }
            let t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb))
            if fps <= 60 || i % max(1, Int((fps / 60).rounded())) == 0 { await processor.addFrame(pb, time: t) }
            guard i % stride == 0 else { continue }
            let r = await processor.step(pb, index: i, time: t)
            if let o = r.1 { reelTrack.add(o); if o.video.eventPred > 0 { lastLive = t } }
            if idleSkip {
                let idle = t - lastLive > 4.0
                if idle != isIdle {
                    isIdle = idle
                    engine.wantPose = idle ? false : poseOn
                    engine.flights = !idle
                }
                if idle { idleSteps += 1 }
            }
            await processor.settle()
            let df = await processor.demoFrame()
            overlay.add(df, tutor: r.3, hints: r.2)
            let rows = df.reid ?? []
            for (k, b) in df.reidBoxes.enumerated() where b.id >= 0 && b.id < np {
                seen[b.id, default: 0] += 1
                guard let own = rows.first(where: { $0.box == k })?.own else { continue }
                let others = rows.filter { $0.box == k }.flatMap { $0.all }.compactMap { $0 }.sorted(by: >)
                let margin = own - (others.dropFirst().first ?? 0)
                let q = own + margin + min(1, Double(b.rect.height) / 0.12) * 0.5
                if q > (bestCrop[b.id]?.q ?? -1e9) {
                    let r = b.rect.insetBy(dx: -b.rect.width * 0.35, dy: -b.rect.height * 0.12).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                    if !r.isNull, r.width > 0.01, r.height > 0.01, let img = await processor.still(at: t, crop: r, maxWidth: 360) { bestCrop[b.id] = (q, img) }
                }
            }
            for h in df.hitters where !seenHitter.contains(h.t) {
                seenHitter.insert(h.t)
                func iou(_ a: CGRect, _ c: CGRect) -> Double { let i = a.intersection(c); return i.isNull ? 0 : Double(i.width * i.height) / Double(a.width * a.height + c.width * c.height - i.width * i.height) }
                let cand = df.reidBoxes.enumerated().filter { $0.element.id >= 0 && $0.element.id < np }
                if let m = cand.max(by: { iou($0.element.rect, h.rect) < iou($1.element.rect, h.rect) }), iou(m.element.rect, h.rect) > 0.3 {
                    var who = m.element.id
                    if let row = rows.first(where: { $0.box == m.offset }) {
                        let sc = row.all.prefix(np).enumerated().compactMap { k, v in v.map { (k, $0) } }
                        if let best = sc.max(by: { $0.1 < $1.1 }) { who = best.0 }
                    }
                    hitLog.append((h.t, who))
                    let hr = h.rect.insetBy(dx: -h.rect.width * 0.3, dy: -h.rect.height * 0.1).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                    if !hr.isNull, hr.width > 0.005, hr.height > 0.005, let img = await processor.still(at: h.t, crop: hr, maxWidth: 220) { hitCrops.append((h.t, img)) }
                }
            }
            for row in df.reid ?? [] where row.id >= 0 && row.id < np && abs(row.x) < 30 && abs(row.y) < 40 {
                var hv = halfVotes[row.id] ?? (0, 0); if row.y < 11.885 { hv.near += 1 } else { hv.far += 1 }; halfVotes[row.id] = hv
                let s0 = smooth[row.id] ?? (row.x, row.y)
                let s = (x: s0.x * 0.6 + row.x * 0.4, y: s0.y * 0.6 + row.y * 0.4)
                smooth[row.id] = s
                if let p = last[row.id], t - p.t < 0.6 {
                    let d = hypot(s.x - p.x, s.y - p.y)
                    if d < 2.5 { dist[row.id, default: 0] += d; distSec[Int(t), default: [:]][row.id, default: 0] += d }
                }
                last[row.id] = (s.x, s.y, t)
            }
            if i % (stride * 10) == 0, duration > 0 { report(min(0.97, t / duration), "AI 正在看球、认人、数每一拍…") }
        }
        engine.flights = true; engine.wantPose = poseOn
        engine.flushBallPaths(); overlay.setBalls(engine.ballPaths)
        if Task.isCancelled { throw Fail(errorDescription: "已取消") }
        if i == 0 { throw Fail(errorDescription: "这个视频的格式手机读不了（例如 AV1 编码），请用相机录的视频或先转成普通格式") }
        report(0.97, "整理结果…")
        let (_, shots) = await processor.finish()
        item.shots = shots
        let poseTrack = await processor.replayTrack
        let opp = shots.filter { !$0.nearHitter }.map(\.time)
        let wins = item.doubles ? [] : shots.filter { $0.nearHitter && ["serve", "forehand", "backhand"].contains($0.category) }.map { ($0.time - 0.9, $0.time + ($0.category == "serve" ? 1.6 : 0.7)) }
        if !wins.isEmpty, let rd = try? AVAssetReader(asset: asset) {
            report(0.97, "AI 正在看每一拍的动作…")
            let o2 = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
            o2.alwaysCopiesSampleData = false
            rd.add(o2); rd.startReading()
            var j = 0
            while !Task.isCancelled, let sb = o2.copyNextSampleBuffer(), let pb = CMSampleBufferGetImageBuffer(sb) {
                defer { j += 1 }
                let t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb))
                guard j % stride != 0, fps <= 31 || j % 2 == 0, wins.contains(where: { t >= $0.0 && t <= $0.1 }), let box = poseTrack.box(t, sig: 0.15) else { continue }
                if let p = await engine.poseOnly(native: pb, time: t, near: box) { poseTrack.addPose(t, p, box: box, H: poseTrack.lastH) }
            }
        }
        ReplayBuilder.lefty = !rightHanded
        item.coachUsable = item.doubles ? nil : Dictionary(uniqueKeysWithValues: ["serve", "forehand", "backhand"].map { c in
            (c, ReplayBuilder.pickShots(shots, track: poseTrack, count: 99, introSeconds: 0, category: c).count)
        })
        item.checks = shots.map { s in
            guard !item.doubles, s.nearHitter else { return nil }
            if s.category == "serve" { return Coach.serveChecks(poseTrack, hit: s.time) }
            guard s.category == "forehand" || s.category == "backhand" else { return nil }
            var c = Coach.checks(poseTrack, hit: s.time, oppHit: opp.last { $0 < s.time - 0.4 })
            if s.category == "backhand" { c.tuck = nil }
            return c
        }
        item.unit = mph ? "mph" : "km/h"

        var players: [PlayerInfo] = []
        for id in 0..<np where (seen[id] ?? 0) > 5 {
            var p = PlayerInfo(id: id, name: "球员 \(id + 1)")
            p.seenSteps = seen[id] ?? 0
            if let hv = halfVotes[id], hv.near + hv.far > 0 { p.near = hv.near >= hv.far }
            p.stats.distanceM = dist[id] ?? 0
            if let c = bestCrop[id]?.img, let d = UIImage(cgImage: c).jpegData(compressionQuality: 0.85) {
                let n = "\(item.id.uuidString)_p\(id).jpg"
                try? d.write(to: Library.url(n)); p.cropFile = n
            }
            players.append(p)
        }
        item.shotPlayer = []
        item.shotCrops = []
        for (si, s) in shots.enumerated() {
            if let c = hitCrops.min(by: { abs($0.t - s.time) < abs($1.t - s.time) }), abs(c.t - s.time) < 0.8, let d = UIImage(cgImage: c.img).jpegData(compressionQuality: 0.8) {
                let n = "\(item.id.uuidString)_s\(si).jpg"
                if (try? d.write(to: Library.url(n))) != nil { item.shotCrops?.append(n) } else { item.shotCrops?.append(nil) }
            } else { item.shotCrops?.append(nil) }
            guard let h = hitLog.min(by: { abs($0.t - s.time) < abs($1.t - s.time) }), abs(h.t - s.time) < 0.8,
                  players.contains(where: { $0.id == h.id }) else { item.shotPlayer.append(-1); continue }
            item.shotPlayer.append(h.id)
        }
        if np == 2, players.count == 2 {
            let ids = players.map { $0.id }
            var prevNear = ids[0]
            for r in Set(shots.map { $0.rally }).sorted() {
                let idx = shots.indices.filter { shots[$0].rally == r }
                func score(_ near: Int) -> Int {
                    idx.reduce(0) { acc, i in
                        let p = item.shotPlayer[i]
                        guard p >= 0 else { return acc }
                        return acc + ((shots[i].nearHitter ? p == near : p != near) ? 1 : 0)
                    }
                }
                let a = score(ids[0]), b = score(ids[1])
                guard a + b > 0 else { continue }
                let near = a > b ? ids[0] : b > a ? ids[1] : prevNear
                prevNear = near
                let far = near == ids[0] ? ids[1] : ids[0]
                for i in idx { item.shotPlayer[i] = shots[i].nearHitter ? near : far }
            }
        }
        let app = engine.playerAppearance
        for k in players.indices { if let a = app[players[k].id], a.steps >= 30 { players[k].appearance = a.vector } }
        item.distLog = distSec.keys.sorted().flatMap { s in distSec[s]!.keys.sorted().map { [Double(s), Double($0), distSec[s]![$0]!] } }
        item.players = players
        item.recomputeStats()

        var byRally: [Int: [ShotRecord]] = [:]
        for s in shots { byRally[s.rally, default: []].append(s) }
        var clips: [RallyClip] = []
        for (r, ss) in byRally.sorted(by: { $0.key < $1.key }) where ss.count >= 2 {
            let a = max(0, (ss.map { $0.time }.min() ?? 0) - 1.2)
            let b = min(duration, (ss.map { $0.bounceTime ?? $0.time }.max() ?? 0) + 1.5)
            if b - a > 1.5 { clips.append(RallyClip(id: r, start: a, end: b, shots: ss.count)) }
        }
        clips.sort { $0.start < $1.start }
        for k in clips.indices.dropLast() where clips[k].end > clips[k + 1].start {
            let firstNext = byRally[clips[k + 1].id]?.map { $0.time }.min() ?? clips[k + 1].start
            let lastHere = byRally[clips[k].id]?.map { $0.bounceTime ?? $0.time }.max() ?? clips[k].end
            let cut = max(clips[k].start + 1, min(firstNext - 0.3, (lastHere + firstNext) / 2))
            clips[k].end = cut
            clips[k + 1].start = max(clips[k + 1].start, cut)
        }
        item.rallies = clips
        let segs = clips.map { ($0.start, $0.end) }
        if item.keepValid, !segs.isEmpty {
            report(0.98, "合成有效部分…")
            let n = "\(item.id.uuidString)_kept.mp4"
            try? FileManager.default.removeItem(at: Library.url(n))
            if (try? await HighlightReel.build(from: url, segments: segs, out: Library.url(n))) != nil { item.keptFile = n }
        }
        if item.cutRallies {
            for k in clips.indices {
                report(0.98 + 0.02 * Double(k) / Double(max(1, clips.count)), "剪辑回合片段…")
                let n = "\(item.id.uuidString)_r\(clips[k].id).mp4"
                try? FileManager.default.removeItem(at: Library.url(n))
                if (try? await HighlightReel.build(from: url, segments: [(clips[k].start, clips[k].end)], out: Library.url(n))) != nil { item.rallies[k].file = n }
            }
        }
        item.overlayFile = overlay.tl.write(item.id); item.overlayMeta = overlay.tl.meta
        let tn = "\(item.id.uuidString)_track.json"
        if let d = try? JSONEncoder().encode(reelTrack), (try? d.write(to: Library.url(tn))) != nil { item.trackFile = tn }
        if item.manualTitle != true, !players.isEmpty { item.title = autoTitle(item.date, item.doubles ? "双打" : "单打") }
        item.analyzed = true
        return item
    }
}
