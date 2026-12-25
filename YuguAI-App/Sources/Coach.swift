import AVFoundation
import AVKit
import Photos
import SwiftUI
import YuguAIKit

enum MadeKind: String {
    case coach, reel, coachServe, coachFH, coachBH
    static let coachKinds: [MadeKind] = [.coachServe, .coachFH, .coachBH]
    var cat: String? { switch self { case .coachServe: return "serve"; case .coachFH: return "forehand"; case .coachBH: return "backhand"; default: return nil } }
    var isCoach: Bool { self != .reel }
    var label: String { switch self { case .coachServe: return "发球讲解"; case .coachFH: return "正手讲解"; case .coachBH: return "反手讲解"; case .coach: return "AI 教练讲解"; case .reel: return "高光时刻" } }
    var letter: String { switch self { case .coachServe: return "发"; case .coachFH: return "正"; case .coachBH: return "反"; default: return "" } }
}

@MainActor final class MadeJob: ObservableObject {
    static var running: [String: MadeJob] = [:]
    static func job(_ kind: MadeKind, _ id: UUID) -> MadeJob {
        let k = kind.rawValue + id.uuidString
        if let j = running[k] { return j }
        let j = MadeJob(kind); running[k] = j; return j
    }
    static func file(_ kind: MadeKind, _ v: VideoItem) -> URL? {
        guard let n = kind == .reel ? v.reelFile : kind == .coach ? v.coachFile : kind.cat.flatMap({ v.coachFiles?[$0] }) else { return nil }
        let u = Library.url(n)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
    static var paused: [(MadeKind, UUID)] = []
    static var claims = 0
    static var sceneActive = true
    static func foreground(except keep: MadeJob? = nil) {
        claims += 1
        Analyzer.pauseAll()
        for (k, j) in running where j.active && j !== keep {
            j.stop()
            if let id = UUID(uuidString: String(k.dropFirst(j.kind.rawValue.count))) { paused.append((j.kind, id)) }
        }
    }
    static func background(lib: Library) {
        claims = max(0, claims - 1)
        guard claims == 0, sceneActive else { return }
        resumePaused(lib: lib)
        Analyzer.resumePaused(lib: lib)
    }
    static func stopAll() {
        for (k, j) in running where j.active {
            j.stop()
            if let id = UUID(uuidString: String(k.dropFirst(j.kind.rawValue.count))) { paused.append((j.kind, id)) }
        }
    }
    static func resumePaused(lib: Library) {
        let p = paused; paused = []
        for (kind, id) in p { if let v = lib.item(id) { job(kind, id).retry(v, lib: lib) } }
    }
    static func discard(_ id: UUID) {
        for k in [MadeKind.reel, .coach] + MadeKind.coachKinds {
            let key = k.rawValue + id.uuidString
            running[key]?.stop()
            running[key] = nil
        }
    }
    static func autoStart(_ id: UUID, lib: Library) {
        guard let v = lib.item(id), !v.file.isEmpty, !v.players.isEmpty else { return }
        let kinds: [MadeKind] = v.doubles ? [.reel] : [.reel] + MadeKind.coachKinds.filter { k in
            if let u = k.cat.flatMap({ v.coachUsable?[$0] }) { return u > 0 }
            return v.shots.contains { $0.nearHitter && $0.category == k.cat }
        }
        for k in kinds where file(k, v) == nil { job(k, id).start(v, lib: lib) }
    }

    let kind: MadeKind
    @Published var progress = 0.0
    @Published var stage = "排队中：等上一个 AI 任务做完…"
    @Published var url: URL?
    @Published var failed: String?
    @Published var saved: String?
    @Published var started = false
    private var task: Task<Void, Never>?
    private var run = 0
    var claimed = false
    func claimForeground(_ lib: Library) {
        guard !claimed, url == nil else { return }
        claimed = true
        MadeJob.foreground(except: self)
    }
    init(_ kind: MadeKind) { self.kind = kind }
    var active: Bool { started && url == nil && failed == nil }

    func stop() {
        guard active else { return }
        task?.cancel()
        failed = "已停止"
    }

    func start(_ v: VideoItem, lib: Library) {
        guard !started else { return }
        if let u = Self.file(kind, v) { url = u; return }
        started = true
        run += 1
        let myRun = run, id = v.id, kind = kind, rh = lib.rightHanded, mph = lib.mph
        let name = "\(v.id.uuidString)_\(kind.rawValue)_\(UUID().uuidString.prefix(6)).mp4"
        stage = "排队中：等上一个 AI 任务做完…"
        task = Task {
            do { try await HeavyGate.shared.acquire() } catch {
                if myRun == run { failed = "已停止" }
                if claimed { claimed = false; MadeJob.background(lib: lib) }
                return
            }
            if myRun == run && !Task.isCancelled {
                Awake.hold()
                stage = kind.isCoach ? "AI 正在看你的动作…" : "AI 正在找精彩的球…"
                do {
                    let item = lib.item(id) ?? v
                    if kind.isCoach { try await Self.coach(item, rh: rh, mph: mph, category: kind.cat, out: Library.url(name), job: self) }
                    else { try await Self.reel(item, rh: rh, mph: mph, out: Library.url(name), job: self) }
                    guard myRun == run, !Task.isCancelled else { throw CancellationError() }
                    guard var it = lib.item(id) else { throw Fail(errorDescription: "视频已删除") }
                    let old: String?
                    if kind == .reel { old = it.reelFile; it.reelFile = name }
                    else if let cat = kind.cat { old = it.coachFiles?[cat]; var d = it.coachFiles ?? [:]; d[cat] = name; it.coachFiles = d }
                    else { old = it.coachFile; it.coachFile = name }
                    lib.upsert(it)
                    if let old, old != name { try? FileManager.default.removeItem(at: Library.url(old)) }
                    progress = 1; url = Library.url(name)
                } catch {
                    try? FileManager.default.removeItem(at: Library.url(name))
                    if myRun == run { failed = (error is CancellationError || Task.isCancelled) ? "已停止" : error.localizedDescription }
                }
                Awake.release()
            }
            await HeavyGate.shared.release()
            if claimed { claimed = false; MadeJob.background(lib: lib) }
        }
    }

    func retry(_ v: VideoItem, lib: Library) {
        task?.cancel()
        failed = nil; progress = 0; started = false; url = nil
        start(v, lib: lib)
    }

    struct Fail: LocalizedError { let errorDescription: String? }

    nonisolated static func pass(_ video: URL, rh: Bool, mph: Bool, replay: Bool, doubles: Bool = false, ranges: [(Double, Double)]? = nil, report: @escaping (Double) -> Void) async throws -> (Engine, Processor, ReelTrack) {
        let engine = try await Engine(modelsDir: EnginePaths.models)
        let asset = AVURLAsset(url: video)
        guard let tr = try await asset.loadTracks(withMediaType: .video).first else { throw Fail(errorDescription: "视频里没有画面") }
        let fps = Double(try await tr.load(.nominalFrameRate)), size = try await tr.load(.naturalSize)
        let dur = max(1, try await asset.load(.duration).seconds)
        let p = Processor(engine: engine, rightHanded: rh, mph: mph, fps: fps, size: size, tutor: nil, doubles: doubles, demoID: nil)
        if replay { await p.enableReplay() }
        let stride = Engine.stride(fps: fps), track = ReelTrack()
        let spans = ranges.map { Self.merge($0, total: dur) } ?? [(0, dur)]
        let work = max(0.001, spans.reduce(0) { $0 + $1.1 - $1.0 })
        var done = 0.0, seq = 0
        for (a, b) in spans {
            try Task.checkCancellation()
            let reader = try AVAssetReader(asset: asset)
            if ranges != nil { reader.timeRange = CMTimeRange(start: CMTime(seconds: a, preferredTimescale: 600), end: CMTime(seconds: b, preferredTimescale: 600)) }
            let ro = AVAssetReaderTrackOutput(track: tr, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
            ro.alwaysCopiesSampleData = false
            reader.add(ro); reader.startReading()
            while !Task.isCancelled, let sb = ro.copyNextSampleBuffer() {
                guard let pb = CMSampleBufferGetImageBuffer(sb) else { continue }
                let t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb))
                if t < a - 0.02 { continue }
                let i = ranges == nil ? seq : Int((t * fps).rounded())
                seq += 1
                await p.addFrame(pb, time: t)
                if i % stride == 0 {
                    let r = await p.step(pb, index: i, time: t)
                    if let o = r.1 { track.add(o) }
                    await p.settle()
                } else if replay { await p.poseOnly(pb, time: t) }
                if seq % 15 == 0 { report(min(1, (done + t - a) / work)) }
            }
            reader.cancelReading()
            done += b - a
        }
        try Task.checkCancellation()
        return (engine, p, track)
    }

    nonisolated static func merge(_ r: [(Double, Double)], total: Double) -> [(Double, Double)] {
        var out: [(Double, Double)] = []
        for (a0, b0) in r.sorted(by: { $0.0 < $1.0 }) {
            let a = max(0, a0), b = min(total, b0)
            guard b > a else { continue }
            if let l = out.last, a <= l.1 + 1.0 { out[out.count - 1].1 = max(l.1, b) } else { out.append((a, b)) }
        }
        return out
    }

    nonisolated static func shotRanges(_ v: VideoItem) -> [(Double, Double)]? {
        guard v.analyzed, !v.shots.isEmpty else { return nil }
        return v.shots.map { ($0.time - 3.0, ($0.bounceTime ?? $0.time) + 3.0) }
    }

    nonisolated static func coach(_ v: VideoItem, rh: Bool, mph: Bool, category: String?, out: URL, job: MadeJob) async throws {
        let video = Library.url(v.file)
        let (engine, p, _) = try await pass(video, rh: rh, mph: mph, replay: true, ranges: shotRanges(v)) { x in Task { @MainActor in job.progress = x * 0.5 } }
        let (track, shots) = await p.replayData()
        let rb = try ReplayBuilder(modelsDir: EnginePaths.models)
        ReplayBuilder.lefty = !rh
        ReplayBuilder.mph = mph
        rb.style = 2
        let vdir = Bundle.main.resourcePath! + "/voice/"
        let pack = VoicePack(dir: vdir + "pack_male")
        if let pack { rb.voice = VoiceBank(pack: pack) }
        let picks = ReplayBuilder.pickShots(shots, track: track, count: rb.maxShots, introSeconds: rb.introSeconds, category: category)
        rb.oppHits = shots.filter { !$0.nearHitter }.map(\.time)
        if let c = v.checks, c.count == v.shots.count { rb.knownChecks = zip(v.shots, c).compactMap { s, x in x.map { (s.time, $0) } } }
        guard !picks.isEmpty else { throw Fail(errorDescription: "没有找到近端球员完整的\(["serve": "发球", "forehand": "正手", "backhand": "反手"][category ?? ""] ?? "挥拍")画面，无法生成讲解。") }
        await MainActor.run { job.stage = "AI 正在生成慢动作讲解…" }
        rb.onProgress = { x in Task { @MainActor in job.progress = 0.5 + 0.45 * x } }
        let raw = FileManager.default.temporaryDirectory.appendingPathComponent("yuguai_coach_raw.mp4")
        try? FileManager.default.removeItem(at: raw); try? FileManager.default.removeItem(at: out)
        try await rb.render(video: video, track: track, shots: picks, out: raw, engine: engine)
        if let pack {
            let ls = rb.voice.timeline.compactMap { d -> ReplayAudio.Line? in
                guard let t = d["text"] as? String, let f = d["frame"] as? Int64 else { return nil }
                return ReplayAudio.Line(text: t, at: Double(f) / 30)
            }
            try await ReplayAudio.build(video: raw, lines: ls, pack: pack, music: URL(fileURLWithPath: vdir + "coach_music.m4a"), source: video, sourceRange: rb.introRange, out: out)
        } else { try FileManager.default.moveItem(at: raw, to: out) }
    }

    nonisolated static func reel(_ v: VideoItem, rh: Bool, mph: Bool, out: URL, job: MadeJob) async throws {
        let video = Library.url(v.file)
        var shots = v.shots
        var track: ReelTrack
        if let tf = v.trackFile, let d = try? Data(contentsOf: Library.url(tf)), let t = try? JSONDecoder().decode(ReelTrack.self, from: d) {
            track = t
        } else {
            let (_, p, t) = try await pass(video, rh: rh, mph: mph, replay: false, doubles: v.doubles) { x in Task { @MainActor in job.progress = x * 0.6 } }
            track = t
            shots = await p.finish().1
        }
        let ms = ReelPlanner.pick(shots, mph: mph)
        guard !ms.isEmpty else { throw Fail(errorDescription: "没有找到高光时刻") }
        await MainActor.run { job.stage = "正在剪辑高光时刻…" }
        let clips = ms.map { ReelClip(video: video, moment: $0, track: track, shots: shots) }
        try? FileManager.default.removeItem(at: out)
        let base = v.trackFile == nil ? 0.6 : 0.0
        try await ReelB.render(clips, out: out, music: Bundle.main.url(forResource: "reel_music", withExtension: "m4a")) { x in Task { @MainActor in job.progress = base + (1 - base) * 0.97 * x } }
    }

    func save() {
        guard let u = url else { return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { st in
            guard st == .authorized || st == .limited else { Task { @MainActor in self.saved = "请在设置里允许访问相册" }; return }
            PHPhotoLibrary.shared().performChanges({ PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: u) }) { ok, _ in
                Task { @MainActor in self.saved = ok ? "已保存到相册" : "保存失败" }
            }
        }
    }
}

struct MadeVideoView: View {
    @EnvironmentObject var lib: Library
    let id: UUID
    let kind: MadeKind
    @ObservedObject var job: MadeJob
    @Environment(\.dismiss) var dismiss
    @State var aspect: CGFloat = 9 / 16
    init(id: UUID, kind: MadeKind) { self.id = id; self.kind = kind; job = MadeJob.job(kind, id) }
    var title: String { kind.isCoach ? "AI 教练" : "高光时刻" }
    var heading: String { kind.cat != nil ? kind.label : kind == .coach ? "AI 慢动作讲解" : "高光时刻" }
    var desc: String { kind == .coachServe ? "近端发球 · 球速、落点、发球后回位、动力链" : kind.isCoach ? "近端最清楚的几拍 · 垫步、侧身、击球点、动力链、收拍跟上" : "AI 挑出精彩的球和回合，配上音乐" }
    var icon: String { kind.isCoach ? "figure.tennis" : "sparkles" }
    var body: some View {
        VStack(spacing: 18) {
            if let u = job.url ?? lib.item(id).flatMap({ MadeJob.file(kind, $0) }) {
                GeometryReader { g in
                    let w = min(g.size.width, g.size.height * aspect)
                    RoundedPlayer(url: u)
                        .frame(width: w, height: w / aspect)
                        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.black).shadow(color: .black.opacity(0.18), radius: 16, y: 8))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .appear(0)
                .task(id: u) {
                    if let t = try? await AVURLAsset(url: u).loadTracks(withMediaType: .video).first, let n = try? await t.load(.naturalSize), let tf = try? await t.load(.preferredTransform) {
                        let r = CGRect(origin: .zero, size: n).applying(tf)
                        if r.height > 0 { aspect = abs(r.width) / abs(r.height) }
                    }
                }
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Image(systemName: icon).font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.okGreen)
                            .frame(width: 44, height: 44).background(Circle().fill(Color.okGreen.opacity(0.14)))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(heading).font(.system(size: 19, weight: .bold))
                            Text(desc).font(.system(size: 15)).foregroundStyle(Color.sub)
                        }
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 12) {
                        ShareLink(item: u) {
                            Label("分享", systemImage: "square.and.arrow.up").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.primary)
                                .frame(maxWidth: .infinity).frame(height: 52).background(Capsule().fill(Color.card))
                        }
                        Button { if job.url == nil { job.url = u }; job.save() } label: {
                            Label(job.saved ?? "保存到相册", systemImage: job.saved == "已保存到相册" ? "checkmark" : "arrow.down.to.line").font(.system(size: 17, weight: .bold)).foregroundStyle(Color(.systemBackground))
                                .frame(maxWidth: .infinity).frame(height: 52).background(Capsule().fill(Color.primary))
                        }
                    }
                }
                .appear(0.12)
            } else {
                Spacer()
                if let f = job.failed {
                    VStack(spacing: 14) {
                        Image(systemName: f == "已停止" ? "stop.circle" : "exclamationmark.triangle").font(.system(size: 54, weight: .semibold)).foregroundStyle(f == "已停止" ? Color.sub : Color.orange)
                        Text(f == "已停止" ? "已停止" : "这段视频做不了\(kind.label)").font(.system(size: 22, weight: .bold))
                        if f != "已停止" { Text(f).font(.system(size: 16)).foregroundStyle(Color.sub).multilineTextAlignment(.center) }
                    }
                    .padding(.horizontal, 12)
                    .transition(.scale.combined(with: .opacity))
                } else {
                    ProgressRing(progress: job.progress, stage: job.stage, failed: false)
                }
                if job.failed == nil {
                    Text(kind.isCoach ? "AI 挑出近端球员最清楚的几拍，慢动作讲解哪里要改。" : "AI 挑出精彩的球和回合，剪成一段带音乐的视频。").font(.system(size: 15.5)).foregroundStyle(Color.sub).multilineTextAlignment(.center)
                    Text("可以离开这个页面，做好后会在视频详情里显示。").font(.system(size: 15)).foregroundStyle(Color.sub).multilineTextAlignment(.center)
                }
                Spacer()
                if job.failed != nil, let v = lib.item(id) {
                    HStack(spacing: 12) {
                        Button { dismiss() } label: {
                            Text("返回").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.primary).frame(maxWidth: .infinity).frame(height: 52).background(Capsule().fill(Color.card))
                        }
                        Button { job.retry(v, lib: lib) } label: {
                            Text("再试一次").font(.system(size: 17, weight: .bold)).foregroundStyle(Color(.systemBackground)).frame(maxWidth: .infinity).frame(height: 52).background(Capsule().fill(Color.primary))
                        }
                    }
                } else if job.active {
                    Button { job.stop() } label: {
                        Label("停止生成", systemImage: "stop.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.red).frame(maxWidth: .infinity).frame(height: 52).background(Capsule().fill(Color.card))
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(Color.group)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard let v = lib.item(id) else { return }
            if MadeJob.file(kind, v) == nil, job.failed == nil {
                if !job.started { job.start(v, lib: lib) }
                job.claimForeground(lib)
            }
        }
    }
}

struct RoundedPlayer: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let c = AVPlayerViewController()
        c.player = AVPlayer(url: url)
        c.view.backgroundColor = .black
        c.view.layer.cornerRadius = 22
        c.view.layer.cornerCurve = .continuous
        c.view.layer.masksToBounds = true
        c.player?.play()
        return c
    }
    func updateUIViewController(_ c: AVPlayerViewController, context: Context) {}
    static func dismantleUIViewController(_ c: AVPlayerViewController, coordinator: ()) { c.player?.pause(); c.player = nil }
}
